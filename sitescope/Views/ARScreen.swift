import PhotosUI
import RealityKit
import SwiftUI
import UniformTypeIdentifiers

enum ARMode: String, Identifiable {
    case mapping, editing, walkthrough
    var id: String { rawValue }
}
/// Hosts the ARView owned by ARViewModel, so the AR session is not recreated when SwiftUI re-renders.
struct CameraView: UIViewRepresentable {
    let controller: ARViewModel
    func makeUIView(context: Context) -> ARView { controller.view }
    func updateUIView(_ uiView: ARView, context: Context) {}
}
/// Keeps the phone awake while AR is open and confirms scan/recognition milestones with haptics.
private struct ARSessionFeedback: ViewModifier {
    @Bindable var ar: ARViewModel
    func body(content: Content) -> some View {
        content
            // Scans take minutes; auto-lock would pause AR mid-scan.
            .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
            .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
            .persistentSystemOverlays(.hidden)
            .sensoryFeedback(.selection, trigger: ar.scan.coverage.headings.count) { old, new in new > old }
            .sensoryFeedback(.selection, trigger: ar.scan.coverage.positions.count) { old, new in new > old }
            .sensoryFeedback(.success, trigger: ar.scan.canFinish) { _, ready in ready }
            .sensoryFeedback(.success, trigger: ar.localization.state) { old, new in new == .aligned && old != .aligned
            }
    }
}
/// Carries the crosshair's global screen position so placements use the point the user is aiming at.
struct CameraAimPreference: PreferenceKey {
    static let defaultValue: CGPoint? = nil
    static func reduce(value: inout CGPoint?, nextValue: () -> CGPoint?) { value = nextValue() ?? value }
}
/// Full-screen AR flow for one room: scanning a map, drawing and placing tasks, and walking saved tasks. Its parts
/// are extensions in `ARScreen+Scan`, `ARScreen+StatusBar` and `ARScreen+Toolbar`, so its state is internal
/// instead of private.
struct ARScreen: View {
    @Environment(AppViewModel.self) var appModel
    @Environment(\.dismiss) var dismiss
    @Environment(\.scenePhase) var phase
    @Environment(\.dynamicTypeSize) var typeSize
    @State var ar: ARViewModel
    let manager: Bool
    let startSession: Bool
    var room: Room { ar.room }
    var mode: ARMode { ar.mode }
    @State var replacing: Annotation?
    @State var distance: Double = 1
    @State var manualDistance = false
    @State var importing = false
    @State var closing = false
    @State var saving = false
    @State var pickingPhoto = false
    @State var photoSelection: PhotosPickerItem?
    @State var scanMore = false
    @State var showingScanOptions = false
    @State var showingPlacement = false
    @State var restartingScan = false
    @State var showingScanGuide = false
    @State var scanGuideImage: UIImage?
    init(room: Room, mode: ARMode, manager: Bool) {
        self.manager = manager
        startSession = true
        _ar = State(initialValue: ARViewModel(room: room, mode: mode))
    }
    // Tests inject deterministic states without starting a camera or inventing maps in real flows.
    init(controller: ARViewModel, manager: Bool) {
        self.manager = manager
        startSession = false
        _ar = State(initialValue: controller)
    }
    var statusTitle: String {
        if !ar.trackingNormal && ar.ready { return ar.trackingIssue.title }
        switch ar.localization.state {
        // Right after a scan the room was never "recognized"; it is the map that was just saved.
        case .aligned: return ar.scannedThisSession ? "Room map saved" : "Room recognized"
        case .failed: return "Room not recognized"
        case .lost: return "Tracking lost"
        default: return ar.scannedThisSession ? "Reconnecting to the room…" : "Recognizing room…"
        }
    }
    var body: some View {
        ZStack {
            CameraView(controller: ar).ignoresSafeArea()
            #if DEBUG
                ARDebugOverlay(ar: ar).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            #endif
            if let frame = ar.frozenFrame { FrozenDrawingView(ar: ar, frame: frame).ignoresSafeArea() }
            if mode == .mapping {
                scanOverlay
            } else {
                VStack(spacing: 8) {
                    topBar
                    if showsStatusCard { statusCard }
                    GeometryReader { proxy in
                        ZStack {
                            Color.clear
                            if mode == .editing {
                                Image(systemName: "plus").font(.system(size: 20, weight: .semibold)).foregroundStyle(
                                    .white
                                ).shadow(radius: 2).accessibilityHidden(true)
                            }
                        }.preference(
                            key: CameraAimPreference.self,
                            value: CGPoint(x: proxy.frame(in: .global).midX, y: proxy.frame(in: .global).midY))
                    }.frame(minHeight: 44).allowsHitTesting(false)
                    if scanMore { ScanOverview(progress: ar.scan) }
                    bottomControls
                }.padding(.horizontal, 12).padding(.bottom, 8)
            }
            if saving {
                Color.black.opacity(0.3).ignoresSafeArea()
                ProgressView("Saving room…").padding().background(
                    .regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
        }
        // The camera image is the background, so the whole cover is dark, including its alerts and sheets.
        // `preferredColorScheme` reaches the presentation; `.environment(\.colorScheme)` only reaches SwiftUI views.
        .preferredColorScheme(.dark)
        .onPreferenceChange(CameraAimPreference.self) { point in
            if let point { ar.aimPoint = ar.view.convert(point, from: nil) }
        }
        .task {
            guard startSession else { return }
            do {
                let repository = try appModel.requireRepository()
                await ar.prepare(repository: repository)
            } catch { ar.report(error) }
        }
        .task(id: room.scan_guide_jpeg) { scanGuideImage = room.scan_guide_jpeg.flatMap(ScanGuideImage.thumbnail) }
        .onDisappear { ar.stop() }
        .modifier(ARSessionFeedback(ar: ar))
        .sheet(isPresented: $showingPlacement) {
            DrawingPlacementSettings(measured: $manualDistance, distance: $distance)
        }
        .photosPicker(isPresented: $pickingPhoto, selection: $photoSelection, matching: .images)
        .onChange(of: photoSelection) { _, item in
            guard let item else { return }
            ar.placeImage {
                guard let data = try await item.loadTransferable(type: Data.self) else {
                    throw AppError.message("Could not load this image.")
                }
                return data
            }
        }
        // Only real backgrounding pauses AR. `.inactive` (Control Center, notification banners, system alerts) keeps the session running.
        .onChange(of: phase) { _, phase in
            if phase == .active { ar.resume() } else if phase == .background { ar.suspend() }
        }
        .alert(
            // HIG (Alerts): the title names the situation when AR cannot run at all.
            ar.isUnsupported ? "AR Not Available" : "AR guidance",
            isPresented: Binding(get: { ar.error != nil }, set: { if !$0 { ar.dismissError() } }),
            actions: { Button("OK") { ar.dismissError() } },
            message: { Text((ar.error ?? "").localized) }
        )
        .confirmationDialog(
            mode == .mapping
                ? "Leave this unsaved scan?"
                : "Discard unsaved drawing and close AR?",
            isPresented: $closing, titleVisibility: .visible
        ) {
            // Only shown while something unsaved would be lost (`requestClose`).
            Button(mode == .mapping ? "Discard Scan" : "Discard and Close", role: .destructive) { dismiss() }
            Button("Cancel", role: .cancel) {}
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.png, .jpeg]) { result in
            do { ar.placeImage(fromFile: try result.get()) } catch { ar.report(error) }
        }
        .sheet(isPresented: $showingScanGuide) {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if let scanGuideImage {
                            Image(uiImage: scanGuideImage).resizable().scaledToFit().accessibilityLabel(
                                "Photo saved during the original room scan")
                        }
                        Text(
                            "Find this view in the room, then look around the same details. The photo is a visual guide; ARKit still needs to recognize the room before drawings appear."
                        )
                        .font(.body)
                    }.padding()
                }.navigationTitle("Saved viewpoint").navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("Done") { showingScanGuide = false } }
                    }
            }
        }
        // Tapping a drawing offers what can be done with it; drawings have no text of their own.
        .confirmationDialog(
            drawingTitle, isPresented: Binding(get: { ar.selected != nil }, set: { if !$0 { ar.selected = nil } }),
            titleVisibility: .visible, presenting: ar.selected
        ) { item in
            if manager && mode == .editing {
                Button("Reposition") { reposition(item) }
            }
            if manager {
                Button("Delete Drawing", role: .destructive) {
                    Task {
                        do {
                            try await appModel.deleteDrawing(item)
                            await reload()
                        } catch { ar.report(error) }
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        }
    }
    /// Closes right away when nothing would be lost; asks first while a scan or a drawing is unsaved.
    func requestClose() {
        if mode != .mapping && ar.draft.isEmpty && replacing == nil { dismiss() } else { closing = true }
    }
    var drawingTitle: String {
        switch ar.selected?.kind {
        case .area: return "Shape"
        case .image: return "Photo"
        default: return "Drawing"
        }
    }
    /// Starts placing the drawing again; saving replaces it under the same id.
    func reposition(_ item: Annotation) {
        guard ar.draft.isEmpty else {
            ar.report("Save or clear your current drawing before repositioning another one.")
            return
        }
        replacing = item
        ar.clearDraft()
        ar.tool = item.kind
        if item.kind == .image {
            let request = ar.beginImageRequest(clearExisting: true)
            Task {
                defer { ar.finishImageRequest(request) }
                do {
                    try await ar.restoreImageDraft(item, repository: appModel.requireRepository(), request: request)
                } catch {
                    if ar.imageRequestIsCurrent(request) { ar.report(error) }
                }
            }
        }
    }
    func saveDrawing() {
        saving = true
        Task {
            defer { saving = false }
            do {
                var attachment: SpatialImage?
                if ar.tool == .image {
                    guard ar.imageData != nil else {
                        pickingPhoto = true
                        return
                    }
                    let path = StoragePaths.photo(room)
                    attachment = SpatialImage(path: path, width: ar.imageWidth, height: ar.imageHeight)
                }
                var item = try ar.makeAnnotation(kind: ar.tool, image: attachment)
                if let attachment, let data = ar.imageData {
                    try await appModel.uploadAsset(path: attachment.path, data: data, type: "image/png")
                }
                if let replacing { item.id = replacing.id }
                try await appModel.saveDrawing(item, room: room)
                replacing = nil
                ar.clearDraft()
                ar.resumeCamera()
                await reload()
            } catch { ar.report(error) }
        }
    }
    func saveRoom() {
        saving = true
        Task {
            defer { saving = false }
            do {
                let updated = try await ar.saveMap(repository: appModel.requireRepository())
                ar.beginEditing(updated)
            } catch MapSaveTransaction.Failure.savedSessionChanged {
                ar.report(MapSaveTransaction.Failure.savedSessionChanged)
            } catch {
                ar.report(
                    "Couldn't finish saving. Keep this session open to retry, or reopen the room to check its saved state. \(error.localizedDescription)"
                )
            }
        }
    }

    func reload() async {
        do {
            try await appModel.loadAnnotations(room)
            try await ar.reload(
                appModel.annotations.filter { $0.room_id == room.id }, repository: appModel.requireRepository())
        } catch { ar.report(error) }
    }
}

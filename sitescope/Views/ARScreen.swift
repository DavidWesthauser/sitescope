import PhotosUI
import RealityKit
import SwiftUI
import UniformTypeIdentifiers

enum ARMode { case mapping, editing, walkthrough }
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
    @Environment(\.dismiss) var dismiss
    @Environment(\.scenePhase) var phase
    @Bindable var ar: ARViewModel
    let manager: Bool
    let startSession: Bool
    var room: Room { ar.room }
    var mode: ARMode { ar.mode }
    @State var importing = false
    @State var closing = false
    @State var pickingPhoto = false
    @State var photoSelection: PhotosPickerItem?
    @State var scanMore = false
    @State var choosingColor = false
    @State var showingScanOptions = false
    @State var restartingScan = false
    @State var showingScanGuide = false
    @State var scanGuideImage: UIImage?
    /// Shown for a moment once the room is recognized or its scan saved.
    @State var recognized: LocalizedStringKey?
    /// Tests pass `startSession: false` to show a given state without starting a camera.
    init(viewModel: ARViewModel, manager: Bool, startSession: Bool = true) {
        self.manager = manager
        self.startSession = startSession
        ar = viewModel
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
            } else if ar.localization.state != .aligned {
                searchOverlay
            } else {
                VStack(spacing: 10) {
                    drawingBar
                    if showsStatusCard { statusCard }
                    // The middle of the free part of the screen is what freezing the view aims at.
                    GeometryReader { proxy in
                        Color.clear.preference(
                            key: CameraAimPreference.self,
                            value: CGPoint(x: proxy.frame(in: .global).midX, y: proxy.frame(in: .global).midY))
                    }.frame(minHeight: 44).allowsHitTesting(false)
                    if scanMore { ScanOverview(progress: ar.scan) }
                    bottomControls
                }.padding(.horizontal, 20).padding(.bottom, 8)
                    .animation(.easeInOut(duration: 0.2), value: ar.selected?.id)
            }
            if let recognized {
                CoachArrow(symbol: "checkmark.circle.fill", caption: recognized, color: .mint)
                    .transition(.opacity).allowsHitTesting(false)
            }
            if ar.saving {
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
            await ar.prepare()
        }
        .task(id: room.scan_guide_jpeg) { scanGuideImage = room.scan_guide_jpeg.flatMap(ScanGuideImage.thumbnail) }
        .onAppear { ar.canEdit = manager }
        .onDisappear { ar.stop() }
        .onChange(of: ar.localization.state) { old, new in
            guard new == .aligned, old != .aligned else { return }
            recognized = ar.scannedThisSession ? "Room map saved" : "Room recognized"
        }
        .task(id: recognized != nil) {
            guard recognized != nil else { return }
            // Cancelled only when the screen closes.
            try? await Task.sleep(for: .seconds(1.5))
            withAnimation { recognized = nil }
        }
        .modifier(ARSessionFeedback(ar: ar))
        .photosPicker(isPresented: $pickingPhoto, selection: $photoSelection, matching: .images)
        .onChange(of: photoSelection) { _, item in
            guard let item else { return }
            // So the same photo can be picked again.
            photoSelection = nil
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
            "Leave this unsaved scan?", isPresented: $closing, titleVisibility: .visible
        ) {
            Button("Discard Scan", role: .destructive) { dismiss() }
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
    }
    /// Asks first while a scan isn't saved; drawings save themselves.
    func requestClose() {
        if mode == .mapping { closing = true } else { dismiss() }
    }
    func saveRoom() { Task { await ar.saveRoom() } }
}

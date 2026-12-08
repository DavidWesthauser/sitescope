import PhotosUI
import RealityKit
import SwiftUI
import UniformTypeIdentifiers

enum ARMode: String, Identifiable {
    case mapping, editing, walkthrough
    var id: String { rawValue }
}
/// Hosts the ARView owned by ARController, so the AR session is not recreated when SwiftUI re-renders.
struct CameraView: UIViewRepresentable {
    let controller: ARController
    func makeUIView(context: Context) -> ARView { controller.view }
    func updateUIView(_ uiView: ARView, context: Context) {}
}
/// Keeps the phone awake while AR is open and confirms scan/recognition milestones with haptics.
private struct ARSessionFeedback: ViewModifier {
    @ObservedObject var ar: ARController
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
private struct CameraAimPreference: PreferenceKey {
    static let defaultValue: CGPoint? = nil
    static func reduce(value: inout CGPoint?, nextValue: () -> CGPoint?) { value = nextValue() ?? value }
}
/// Full-screen AR flow for one room: scanning a map, drawing and placing tasks, and walking saved tasks.
struct ARScreen: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var typeSize
    @StateObject private var ar: ARController
    let manager: Bool
    private let startSession: Bool
    private var room: Room { ar.room }
    private var mode: ARMode { ar.mode }
    @State private var replacing: Annotation?
    @State private var distance: Double = 1
    @State private var manualDistance = false
    @State private var importing = false
    @State private var closing = false
    @State private var saving = false
    @State private var pickingPhoto = false
    @State private var photoSelection: PhotosPickerItem?
    @State private var scanMore = false
    @State private var showingScanOptions = false
    @State private var showingPlacement = false
    @State private var restartingScan = false
    @State private var showingScanGuide = false
    @State private var scanGuideImage: UIImage?
    init(room: Room, mode: ARMode, manager: Bool) {
        self.manager = manager
        startSession = true
        _ar = StateObject(wrappedValue: ARController(room: room, mode: mode))
    }
    // Tests inject deterministic states without starting a camera or inventing maps in real flows.
    init(controller: ARController, manager: Bool) {
        self.manager = manager
        startSession = false
        _ar = StateObject(wrappedValue: controller)
    }
    private var statusTitle: String {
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
                let repository = try store.requireRepository()
                await ar.prepare(repository: repository)
            } catch { ar.error = error.localizedDescription }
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
            let request = ar.beginImageRequest()
            Task {
                defer { ar.finishImageRequest(request) }
                do {
                    guard let data = try await item.loadTransferable(type: Data.self) else {
                        throw AppError.message("Could not load this image.")
                    }
                    try await ar.setImage(data, request: request)
                } catch { if ar.imageRequestIsCurrent(request) { ar.error = error.localizedDescription } }
            }
        }
        // Only real backgrounding pauses AR. `.inactive` (Control Center, notification banners, system alerts) keeps the session running.
        .onChange(of: phase) { _, phase in
            if phase == .active { ar.resume() } else if phase == .background { ar.suspend() }
        }
        .alert(
            // HIG (Alerts): the title names the situation when AR cannot run at all.
            ar.isUnsupported ? "AR Not Available" : "AR guidance",
            isPresented: Binding(get: { ar.error != nil }, set: { if !$0 { ar.error = nil } }),
            actions: { Button("OK") { ar.error = nil } },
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
            do {
                let url = try result.get()
                guard url.startAccessingSecurityScopedResource() else {
                    throw AppError.message("Cannot read selected file.")
                }
                defer { url.stopAccessingSecurityScopedResource() }
                let data = try Data(contentsOf: url, options: .mappedIfSafe)
                let request = ar.beginImageRequest()
                Task {
                    defer { ar.finishImageRequest(request) }
                    do { try await ar.setImage(data, request: request) } catch {
                        if ar.imageRequestIsCurrent(request) { ar.error = error.localizedDescription }
                    }
                }
            } catch { ar.error = error.localizedDescription }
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
                            try await store.deleteDrawing(item)
                            await reload()
                        } catch { ar.error = error.localizedDescription }
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        }
    }
    /// Closes right away when nothing would be lost; asks first while a scan or a drawing is unsaved.
    private func requestClose() {
        if mode != .mapping && ar.draft.isEmpty && replacing == nil { dismiss() } else { closing = true }
    }
    private var drawingTitle: String {
        switch ar.selected?.kind {
        case .area: return "Marked Area"
        case .image: return "Photo"
        default: return "Drawing"
        }
    }
    /// Starts placing the drawing again; saving replaces it under the same id.
    private func reposition(_ item: Annotation) {
        guard ar.draft.isEmpty else {
            ar.error = "Save or clear your current drawing before repositioning another one."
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
                    try await ar.restoreImageDraft(item, repository: store.requireRepository(), request: request)
                } catch {
                    if ar.imageRequestIsCurrent(request) { ar.error = error.localizedDescription }
                }
            }
        }
    }
    /// Always exactly one instruction while scanning: a tracking problem first, then the next missing step.
    private var scanInstruction: LocalizedStringKey {
        if ar.trackingIssue == .unavailable { return "AR unavailable" }
        if !ar.ready { return "Starting camera" }
        if ar.trackingIssue != .none { return LocalizedStringKey(ar.trackingIssue.title) }
        switch ar.scan.nextStep {
        case .startMoving: return "Move the iPhone slowly to begin"
        case .findDetail: return "Point at a textured corner or a door frame"
        case .floor: return "Point down at the floor and sweep across it slowly"
        case .walls(let found):
            return "Sweep along a wall from floor to ceiling · \(found) of \(ScanChecklist.requiredWalls) walls"
        case .positions(let visited): return "Walk at least half a metre to another spot · \(visited) of 3 spots"
        case .directions: return "Turn to the orange marker and hold still"
        case .mapping: return "Look back at a corner you already scanned"
        case .holdStill: return "Hold still for a moment"
        case .ready: return "All done – tap Finish"
        }
    }
    private var scanInstructionSymbol: String {
        if ar.trackingIssue == .excessiveMotion { return "hand.raised" }
        switch ar.scan.nextStep {
        case .floor: return "arrow.down.to.line"
        case .walls: return "rectangle.portrait"
        case .positions: return "figure.walk"
        case .directions: return "arrow.triangle.turn.up.right.circle"
        case .ready: return "checkmark.circle.fill"
        default: return "viewfinder"
        }
    }
    /// What a finished scan needs, each ticked off as it is found.
    private var scanChecklist: some View {
        let scan = ar.scan
        return HStack(spacing: 6) {
            checkChip("Floor", done: scan.checklist.floor)
            checkChip(
                "Walls \(min(scan.checklist.walls, ScanChecklist.requiredWalls))/\(ScanChecklist.requiredWalls)",
                done: scan.checklist.walls >= ScanChecklist.requiredWalls)
            checkChip("Spots \(min(scan.coverage.positions.count, 3))/3", done: scan.coverage.positions.count >= 3)
            checkChip("Views \(scan.coverage.headings.count)/4", done: scan.coverage.headings.count >= 4)
            checkChip("Map", done: scan.mapComplete)
        }
        .font(.caption2.weight(.semibold))
        .lineLimit(1).minimumScaleFactor(0.8)
        .accessibilityElement(children: .combine)
    }
    private func checkChip(_ title: LocalizedStringKey, done: Bool) -> some View {
        HStack(spacing: 3) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle").foregroundStyle(done ? Color.mint : .white)
            Text(title)
        }
        .padding(.horizontal, 7).padding(.vertical, 5)
        .background(.ultraThinMaterial, in: Capsule())
    }
    private var scanOverlay: some View {
        ZStack {
            VStack(spacing: 0) {
                LinearGradient(colors: [.black.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom).frame(
                    height: 180)
                Spacer()
                LinearGradient(colors: [.clear, .black.opacity(0.18)], startPoint: .top, endPoint: .bottom).frame(
                    height: 180)
            }.ignoresSafeArea().allowsHitTesting(false)
            VStack(spacing: 12) {
                HStack {
                    Button {
                        requestClose()
                    } label: {
                        Text("Cancel").padding(.horizontal, 14).frame(minHeight: 36)
                            .background(.ultraThinMaterial, in: Capsule())
                            .frame(minHeight: 44)
                    }
                    .accessibilityHint("Leaves the scan without saving it.")
                    .accessibilityIdentifier("scan.cancel")
                    Spacer()
                    Button {
                        saveRoom()
                    } label: {
                        Text("Finish").fontWeight(.semibold).frame(minWidth: 64, minHeight: 44)
                    }.disabled(!ar.scan.canFinish || saving).opacity(ar.scan.canFinish && !saving ? 1 : 0.35)
                        .accessibilityIdentifier("scan.finish")
                        .animation(.easeInOut(duration: 0.25), value: ar.scan.canFinish)
                }.font(.body).buttonStyle(.plain).shadow(color: .black.opacity(0.5), radius: 3, y: 1)
                Label(scanInstruction, systemImage: scanInstructionSymbol)
                    .font(.subheadline.weight(.semibold)).multilineTextAlignment(.center).lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: Capsule()).frame(maxWidth: 340)
                    .animation(.easeInOut(duration: 0.2), value: ar.scan.nextStep)
                    .accessibilityIdentifier("scan.instruction")
                if ar.ready && ar.trackingIssue == .none && ar.scan.nextStep == .directions {
                    ScanDirectionCompass(coverage: ar.scan.coverage, yaw: ar.scan.cameraYaw)
                }
                scanChecklist
                GeometryReader { proxy in
                    Color.clear.preference(
                        key: CameraAimPreference.self,
                        value: CGPoint(x: proxy.frame(in: .global).midX, y: proxy.frame(in: .global).midY))
                }.frame(minHeight: 44).allowsHitTesting(false)
                ScanOverview(progress: ar.scan)
                HStack {
                    Button {
                        showingScanOptions = true
                    } label: {
                        Image(systemName: "slider.horizontal.3").font(.body.weight(.medium)).frame(
                            minWidth: 44, minHeight: 44
                        )
                        .background(.black.opacity(0.16), in: Circle())
                    }.buttonStyle(.plain).accessibilityLabel("Scan options and progress")
                    Spacer()
                }
            }.padding(.horizontal, 20).padding(.bottom, 8)
        }.foregroundStyle(.white)
            .sheet(isPresented: $showingScanOptions) {
                NavigationStack {
                    Form {
                        Section("Scan progress") {
                            LabeledContent("Floor", value: (ar.scan.checklist.floor ? "Found" : "Missing").localized)
                            LabeledContent(
                                "Walls",
                                value: String(
                                    format: "%lld of %lld".localized, ar.scan.checklist.walls,
                                    ScanChecklist.requiredWalls))
                            LabeledContent("Room map", value: (ar.scan.mapComplete ? "Ready" : "Building").localized)
                            LabeledContent(
                                "Directions",
                                value: String(format: "%lld of 4".localized, ar.scan.coverage.headings.count))
                            LabeledContent(
                                "Positions",
                                value: String(format: "%lld of 3".localized, min(ar.scan.coverage.positions.count, 3)))
                            LabeledContent(
                                "Visible detail",
                                value: ar.scan.hasUsefulFeatures ? "Enough for this view" : "Find more texture")
                            LabeledContent(
                                "Surface outlines",
                                value: String(format: "%lld nearby".localized, ar.scan.surfaces.count))
                            Text(
                                "Pause for about a second at each textured view. Each bar records a viewing direction, not a completed wall. Visit three positions at least 0.5 m apart. The miniature shows detected patches, not proof of complete room coverage."
                            ).font(.footnote).foregroundStyle(.secondary)
                        }
                        Section("Tracking") {
                            if ar.renderingReduced {
                                Text(
                                    "Scan detail was reduced to limit rendering work. Finish this room before scanning another. Your map and drawings are retained."
                                ).font(.footnote)
                            }
                            Text(
                                (ar.trackingIssue == .none
                                    ? "Tracking is stable. Continue scanning from overlapping viewpoints."
                                    : ar.trackingIssue.instruction).localized)
                            Button("Restart scan", role: .destructive) { restartingScan = true }
                        }
                        Section("Room recognition") {
                            Toggle("Save a viewpoint photo", isOn: $ar.saveScanGuide).disabled(!ar.canChangeScanGuide)
                            Text(
                                ar.canChangeScanGuide
                                    ? "A small photo helps a technician find a familiar view. It is included when the project is exported."
                                    : "This save attempt already captured its map and photo. Restart the scan to change the photo choice."
                            )
                            .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    .confirmationDialog(
                        "Restart and discard this unsaved scan?", isPresented: $restartingScan,
                        titleVisibility: .visible
                    ) {
                        // Stays destructive: restarting discards the unsaved scan progress.
                        Button("Restart scan", role: .destructive) {
                            showingScanOptions = false
                            ar.startMapping()
                        }
                        Button("Cancel", role: .cancel) {}
                    }
                    .navigationTitle("Scan options").navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("Done") { showingScanOptions = false } }
                    }
                }
            }
    }
    // MARK: Drawing and walkthrough controls

    /// Done (back to the room), the room name and a menu with everything that is rarely needed, like Markup.
    private var topBar: some View {
        HStack(spacing: 8) {
            Button {
                requestClose()
            } label: {
                Text("Done").font(.body.weight(.semibold)).padding(.horizontal, 14).frame(minHeight: 36)
                    .background(.tint.opacity(0.25), in: Capsule())
                    .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Closes AR and goes back to the room.")
            .accessibilityIdentifier("ar.done")
            Text(room.name).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
            Menu {
                moreMenu
            } label: {
                Image(systemName: "ellipsis.circle").font(.title3).frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel("More")
            .accessibilityIdentifier("drawing.more")
        }
        .padding(.horizontal, 8).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    @ViewBuilder private var moreMenu: some View {
        if ar.localization.state == .aligned {
            if mode == .editing {
                Button(scanMore ? "Stop Scanning" : "Scan More Surfaces", systemImage: "viewfinder") {
                    ar.resumeCamera()
                    scanMore.toggle()
                    ar.showSurfaceGuides = scanMore
                }
                if ar.tool != .line {
                    Button(ar.tool == .area ? "Add Corner at Crosshair" : "Place at Crosshair", systemImage: "scope") {
                        ar.capture(distance: manualDistance ? Float(distance) : nil)
                    }
                    .disabled(
                        !ar.trackingNormal
                            || (manualDistance && (!distance.isFinite || distance < 0.1 || distance > 10)))
                    Button("Placement Settings", systemImage: "ruler") { showingPlacement = true }
                }
                if ar.tool == .image {
                    Button("Choose Photo from Files", systemImage: "folder") { importing = true }
                }
            } else {
                Toggle("Show Surface Outlines", systemImage: "square.dashed", isOn: $ar.showSurfaceGuides)
            }
        }
        Button("Restart Recognition", systemImage: "arrow.clockwise") { ar.startMap() }.disabled(!ar.ready)
    }

    /// Recognition state, the saved viewpoint and image loading. Hidden while drawing works normally.
    private var showsStatusCard: Bool {
        ar.localization.state != .aligned || (ar.ready && !ar.trackingNormal) || ar.loadingSavedImages
            || ar.hiddenImageCount > 0
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 5) {
            Label(
                statusTitle.localized,
                systemImage: ar.localization.state == .aligned ? "checkmark.circle.fill" : "viewfinder"
            )
            .font(.subheadline.weight(.semibold))
            if ar.localization.state != .aligned {
                Text(ar.guidance.localized).font(.caption).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                if ar.mapAvailable { DetailSignal(level: ar.scan.detailLevel) }
            }
            // Like Apple's relocalization sample, show the saved view right away instead of behind a button.
            if ar.localization.state != .aligned, room.scan_guide_jpeg != nil {
                Button {
                    if scanGuideImage != nil {
                        showingScanGuide = true
                    } else {
                        ar.error =
                            "The saved viewpoint photo could not be opened. Continue looking for familiar room details."
                    }
                } label: {
                    HStack(spacing: 10) {
                        if let scanGuideImage {
                            Image(uiImage: scanGuideImage).resizable().scaledToFill().frame(width: 44, height: 58)
                                .clipShape(RoundedRectangle(cornerRadius: 6)).accessibilityHidden(true)
                        } else {
                            Image(systemName: "photo").frame(width: 44)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Match this saved view").font(.caption.weight(.semibold))
                            Text("Tap to enlarge").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }.buttonStyle(.plain).frame(minHeight: 44, alignment: .leading).accessibilityIdentifier(
                    "room.scanGuide")
            }
            if ar.loadingSavedImages {
                Text("Loading image instructions…").font(.caption).foregroundStyle(.secondary)
            }
            if ar.hiddenImageCount > 0 {
                Text(
                    "\(ar.hiddenImageCount) image instructions shown as outlines to save memory. Their tasks stay in the list."
                ).font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    @ViewBuilder private var bottomControls: some View {
        if ar.localization.state == .aligned {
            if mode == .editing {
                if scanMore {
                    VStack(spacing: 10) {
                        Text("Move around missed walls and corners.").font(.caption)
                        Button("Done Scanning") {
                            scanMore = false
                            ar.showSurfaceGuides = false
                        }.buttonStyle(.borderedProminent).prominentLabelContrast()
                    }.padding(12).frame(maxWidth: .infinity).background(
                        .regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                } else {
                    VStack(spacing: 8) {
                        if let replacing {
                            HStack {
                                Text("Moving \(DrawingListView.name(of: replacing.kind))").font(
                                    .subheadline.weight(.semibold))
                                Spacer()
                                Button("Cancel") {
                                    self.replacing = nil
                                    ar.cancelImageRequest()
                                    ar.clearDraft()
                                    ar.resumeCamera()
                                }
                            }.padding(.horizontal, 14).frame(minHeight: 44).background(.regularMaterial, in: Capsule())
                        }
                        if ar.tool == .image, ar.draftImage != nil { imageWidthRow }
                        hint
                        drawingToolbar
                    }
                }
            }
        } else {
            HStack(spacing: 10) {
                if ar.mapAvailable {
                    if ar.localization.state == .failed {
                        Button("Keep Searching") { ar.continueSearching() }.buttonStyle(.borderedProminent)
                            .prominentLabelContrast()
                    }
                    Button("Restart Recognition") { ar.startMap() }.buttonStyle(.bordered).disabled(!ar.ready)
                } else if ar.ready {
                    Text("This room has no scan yet. Ask the person responsible to scan it.").font(.caption)
                } else {
                    ProgressView().accessibilityLabel("Starting camera")
                }
            }
            .padding(12).frame(maxWidth: .infinity)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        }
    }

    /// One line that says what to do with the chosen tool.
    private var hint: some View {
        Label(hintText.localized, systemImage: ar.drawingPlane == nil ? "hand.point.up.left" : "lock.fill")
            .font(.caption.weight(.medium)).lineLimit(2).multilineTextAlignment(.center)
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(.regularMaterial, in: Capsule())
    }
    private var hintText: String {
        if ar.imageLoading { return "Loading photo…" }
        if !ar.trackingNormal { return ar.surfaceTarget }
        switch ar.tool {
        case .area: return ar.draft.isEmpty ? "Tap the corners of the area" : "Tap the next corner, then save"
        case .image:
            return ar.draftImage == nil ? "Choose a photo" : "Tap a surface to place the photo"
        default:
            return ar.draft.isEmpty ? "Drag on a surface to draw" : "Keep drawing, or save"
        }
    }

    private var imageWidthRow: some View {
        HStack(spacing: 10) {
            if let image = ar.draftImage {
                Image(uiImage: image).resizable().scaledToFit().frame(width: 36, height: 32).accessibilityHidden(true)
                Text("\(ar.imageWidth, format: .number.precision(.fractionLength(2))) m")
                    .font(.subheadline.monospacedDigit())
                Spacer(minLength: 4)
                let maximum = min(Float(3), 3 / Float(image.size.height / image.size.width))
                Stepper("Photo width", value: $ar.imageWidth, in: min(0.05, maximum)...maximum, step: 0.05)
                    .labelsHidden().fixedSize()
                Button {
                    ar.imageQuarterTurns += 1
                } label: {
                    Image(systemName: "rotate.left").frame(width: 44, height: 44)
                }
                .accessibilityLabel("Rotate Photo")
                .accessibilityIdentifier("drawing.rotate")
            }
        }
        .padding(.horizontal, 14).frame(minHeight: 44).background(.regularMaterial, in: Capsule())
    }

    /// Tools on the left, then freeze, undo and save, as in Markup.
    private var drawingToolbar: some View {
        HStack(spacing: 4) {
            toolButton(.line, title: "Draw", symbol: "scribble")
            toolButton(.area, title: "Area", symbol: "square.dashed")
            toolButton(.image, title: "Photo", symbol: "photo")
            Divider().frame(height: 28).padding(.horizontal, 4)
            Button {
                ar.freezeView()
            } label: {
                Image(systemName: ar.frozenFrame == nil ? "pause.circle" : "play.circle")
                    .frame(width: 44, height: 44)
            }
            .disabled(ar.lockingView || !ar.trackingNormal || (ar.frozenFrame == nil && !ar.targetReady))
            .accessibilityLabel(ar.frozenFrame == nil ? "Freeze View" : "Live Camera")
            .accessibilityHint("A frozen view lets you draw without holding the iPhone still.")
            .accessibilityIdentifier("drawing.lock")
            Button {
                if ar.draft.isEmpty && ar.drawingPlane != nil { ar.clearDraft() } else { ar.undoPoint() }
            } label: {
                Image(systemName: "arrow.uturn.backward").frame(width: 44, height: 44)
            }
            .disabled(ar.draft.isEmpty && ar.drawingPlane == nil)
            .accessibilityLabel("Undo")
            .contextMenu {
                Button("Clear Drawing", systemImage: "trash", role: .destructive) { ar.clearDraft() }
            }
            Spacer(minLength: 4)
            Button {
                saveDrawing()
            } label: {
                Image(systemName: "checkmark").font(.headline).frame(width: 44, height: 44)
            }
            .buttonStyle(.borderedProminent).buttonBorderShape(.circle).prominentLabelContrast()
            .disabled(ar.draft.isEmpty || saving || ar.imageLoading || (ar.tool == .image && ar.imageData == nil))
            .accessibilityLabel("Save Drawing")
            .accessibilityIdentifier("drawing.save")
        }
        .font(.title3)
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(.regularMaterial, in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("drawing.tools")
    }

    private func toolButton(_ kind: AnnotationKind, title: LocalizedStringKey, symbol: String) -> some View {
        let selected = ar.tool == kind
        return Button {
            if selected && kind == .image { pickingPhoto = true } else { selectTool(kind) }
        } label: {
            Image(systemName: symbol)
                .symbolVariant(selected ? .fill : .none)
                .frame(width: 44, height: 44)
                .background(selected ? AnyShapeStyle(.tint.opacity(0.25)) : AnyShapeStyle(.clear), in: Circle())
        }
        .accessibilityLabel(Text(title))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(kind == .image ? "drawing.image" : "drawing.tool.\(kind.rawValue)")
    }
    private func selectTool(_ kind: AnnotationKind) {
        guard kind == ar.tool || ar.draft.isEmpty else {
            ar.error = "Save or clear the current drawing first."
            return
        }
        if kind != .image && ar.tool == .image { ar.cancelImageRequest() }
        ar.tool = kind
        if kind == .image && ar.draftImage == nil { pickingPhoto = true }
    }
    private func saveDrawing() {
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
                    try await store.uploadAsset(path: attachment.path, data: data, type: "image/png")
                }
                if let replacing { item.id = replacing.id }
                try await store.saveDrawing(item, room: room)
                replacing = nil
                ar.clearDraft()
                ar.resumeCamera()
                await reload()
            } catch { ar.error = error.localizedDescription }
        }
    }
    private func saveRoom() {
        saving = true
        Task {
            defer { saving = false }
            do {
                let updated = try await ar.saveMap(repository: store.requireRepository())
                ar.beginEditing(updated)
            } catch MapSaveTransaction.Failure.savedSessionChanged {
                ar.error = MapSaveTransaction.Failure.savedSessionChanged.localizedDescription
            } catch {
                ar.error =
                    "Couldn't finish saving. Keep this session open to retry, or reopen the room to check its saved state. \(error.localizedDescription)"
            }
        }
    }

    private func reload() async {
        do {
            try await store.loadAnnotations(room)
            try await ar.reload(
                store.annotations.filter { $0.room_id == room.id }, repository: store.requireRepository())
        } catch { ar.error = error.localizedDescription }
    }
}

/// How much trackable detail the camera sees, as signal bars. Recognition needs the details the scan saved, so
/// more bars mean a better chance; the yellow feature points on screen are the same details.
private struct DetailSignal: View {
    let level: Int
    var body: some View {
        HStack(spacing: 8) {
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(0..<4, id: \.self) { bar in
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(bar < level ? AnyShapeStyle(color) : AnyShapeStyle(.white.opacity(0.25)))
                        .frame(width: 5, height: CGFloat(6 + bar * 4))
                }
            }
            .animation(.easeOut(duration: 0.2), value: level)
            Text(
                level >= 3
                    ? "Good detail – hold still"
                    : level >= 1 ? "Some detail – look at textured spots" : "Too little detail"
            )
            .font(.caption.weight(.medium))
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("Visible detail: \(level) of 4"))
    }
    private var color: Color { level >= 3 ? .mint : level >= 1 ? .yellow : .orange }
}

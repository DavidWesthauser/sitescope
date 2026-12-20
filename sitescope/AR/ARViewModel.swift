import ARKit
import AVFoundation
import Combine
import RealityKit
import SwiftUI
import simd

struct FrozenDrawingFrame {
    let image: UIImage
    let viewProjection: simd_float4x4
    let viewport: CGSize
    let sessionFromRoom: Pose
    /// The drawings already in the picture.
    let shown: Set<UUID>
}

/// All session callbacks are delivered on the main queue. Views never invent spatial positions.
@MainActor @Observable final class ARViewModel: NSObject, Identifiable, @preconcurrency ARSessionDelegate {
    /// Feature points also show while searching for the room, so a change of state updates the scan visuals.
    var localization = Localization() {
        didSet {
            guard oldValue.state != localization.state else { return }
            if oldValue.state == .aligned { search = RoomSearch() }
            applySceneOptions()
        }
    }
    /// The search for a scanned room, while it isn't recognized.
    var search = RoomSearch()
    var trackingNormal = false
    private(set) var trackingIssue: TrackingIssue = .initializing
    var targetReady = false
    var viewCapture = ViewCaptureRequest()
    var lockingView: Bool { viewCapture.isPending }
    var mapped = false
    var draft: [Point3] = []
    var lineDraft = FreehandDraft()
    var draftImage: UIImage?
    var imageWidth: Float = 0.4 { didSet { renderDraft() } }
    @ObservationIgnored var imageData: Data?
    @ObservationIgnored var draftImageTexture: TextureResource?
    @ObservationIgnored var imageTextures: [String: TextureResource] = [:]
    @ObservationIgnored var imageLoadGeneration = UUID()
    @ObservationIgnored var draftImageRequest = ViewCaptureRequest()
    var loadingSavedImages = false
    /// Saved image instructions shown as outlines because the texture budget is full.
    var hiddenImageCount = 0
    /// Textures are at most 1024 px per side (~5 MB with mipmaps), so this bounds image memory to roughly 170 MB.
    static let maximumImageTextures = 32
    var imageLoading = false
    var saveScanGuide = true
    @ObservationIgnored var lastDraftRender: CFTimeInterval = 0
    @ObservationIgnored var aimPoint: CGPoint?
    var imageHeight: Float { imageWidth * Float((draftImage?.size.height ?? 1) / (draftImage?.size.width ?? 1)) }
    var frozenFrame: FrozenDrawingFrame?
    var drawingPlane: Pose?  // roomFromDrawingPlane; immutable for this stroke.
    var selected: Drawing? { didSet { if oldValue != selected { updateSelectionFrame() } } }
    @ObservationIgnored var selectionFrame: Entity?
    /// The message shown in the AR screen's alert; set through `report`, cleared through `dismissError`.
    private(set) var error: String?
    var ready = false
    /// Session is configured by hand in `reset`/`resume`, so each run explicitly chooses fresh or saved-map tracking.
    let view = ARView(frame: .zero, cameraMode: .ar, automaticallyConfigureSession: false)
    @ObservationIgnored var room: Room { didSet { if oldValue.surfaces != room.surfaces { readScannedSurfaces() } } }
    /// The scan's surfaces, and the whole walls the 3D view makes of them.
    @ObservationIgnored private(set) var scannedSurfaces: [SurfacePatch] = []
    /// A short note in place of the drawing hint, such as why nothing was drawn. An alert would interrupt drawing.
    private(set) var hint: String?
    @ObservationIgnored private var hintTask: Task<Void, Never>?
    /// The phone's storage; nil when nobody is signed in.
    @ObservationIgnored private let repository: DataRepository?
    /// The scan is being saved.
    var saving = false
    /// What was done to drawings since the screen opened, for `undo`.
    var edits: [Edit] = []
    /// The last of the saves under way; each waits for the one before.
    @ObservationIgnored var storing: Task<Void, Never>?
    /// The colour to draw in, kept for next time.
    var color = DrawingColor(rawValue: UserDefaults.standard.string(forKey: "drawing.color") ?? "") ?? .cyan {
        didSet {
            UserDefaults.standard.set(color.rawValue, forKey: "drawing.color")
            renderDraft()
        }
    }
    /// The select tool: touching a drawing selects or moves it instead of drawing.
    var selecting = false {
        didSet {
            guard selecting else { return }
            clearDraft()
            resumeCamera()
        }
    }
    /// Whether this person may change drawings.
    var canEdit = true
    @ObservationIgnored var moving: Move?
    /// ARKit lost its place in the recognized room and is finding it again. Its origin stays the same, so nothing has
    /// to be recognized anew; until then drawings are hidden and can't be changed.
    @ObservationIgnored private(set) var waitingForRoom = false {
        didSet { content?.isEnabled = !waitingForRoom }
    }
    /// Feature points and the mesh are scan visuals, so they change with the mode.
    var mode: ARMode { didSet { applySceneOptions() } }
    /// True after Finish turns a fresh scan into drawing: alignment comes from this scan, not from recognizing a saved one.
    var scannedThisSession = false
    var scan = ScanProgress()
    var targetedSurface: UUID? { didSet { if oldValue != targetedSurface { refreshSurfaceColors() } } }
    var tool: DrawingKind = .line { didSet { renderDraft() } }
    /// The shape the area tool draws; changing it reshapes the drawn one.
    var shape: DrawingShape = .rectangle { didSet { reshape() } }
    /// The drag of the shape being drawn, on the drawing plane (plane-local x, y); `shapeDragging` while a finger
    /// is down, so a tap places a small shape instead.
    @ObservationIgnored var shapeDrag: (start: SIMD2<Float>, end: SIMD2<Float>)?
    @ObservationIgnored var shapeDragging = false
    var showSurfaceGuides = true { didSet { refreshSurfaceVisuals() } }
    @ObservationIgnored var detectedSurfaces: [UUID: SurfacePatch] = [:]
    /// The scan step the user is on; they move on themselves (`ScanStage`).
    var scanStage: ScanStage = .level { didSet { renderScanGuides() } }
    /// Floor and walls found so far, recomputed about once a second from all detected surfaces.
    @ObservationIgnored var checklist = ScanChecklist()
    @ObservationIgnored var lastChecklistUpdate: TimeInterval = 0
    /// Where the scan started (camera position at the first normal tracking), the centre of the direction markers.
    @ObservationIgnored var scanOrigin: SIMD3<Float>?
    @ObservationIgnored var scanGuides: AnchorEntity?
    @ObservationIgnored var scanGuideKey: [Int]?
    @ObservationIgnored var surfaceEntities: [UUID: AnchorEntity] = [:]
    @ObservationIgnored var surfaceStability: [UUID: SurfaceStability] = [:]
    @ObservationIgnored var placementStability: [UUID: SurfaceStability] = [:]
    @ObservationIgnored var placementTimes: [UUID: TimeInterval] = [:]
    @ObservationIgnored var renderedPatches: [UUID: SurfacePatch] = [:]
    @ObservationIgnored var outlineFade: AnimationResource?
    /// Written once in init and read only in deinit, so the nonisolated deinit cannot race with it.
    @ObservationIgnored nonisolated(unsafe) private var memoryObserver: NSObjectProtocol?
    private(set) var renderingReduced = false
    @ObservationIgnored var lastProgressUpdate: TimeInterval = 0
    @ObservationIgnored var lastMiniatureUpdate: TimeInterval = 0
    @ObservationIgnored var coverage = ScanCoverage()
    var annotations: [Drawing] = []
    @ObservationIgnored var savedMap: ARWorldMap?
    @ObservationIgnored var normalSince: TimeInterval?
    @ObservationIgnored var startedAt = Date()
    @ObservationIgnored var content: AnchorEntity?
    @ObservationIgnored var preview: AnchorEntity?
    struct RenderedContent {
        struct Key: Equatable {
            let annotations: [Drawing]
            let textures: Set<String>
            let alignment: Pose
        }
        let key: Key
        let anchor: AnchorEntity
    }
    @ObservationIgnored var renderedContent: RenderedContent?
    @ObservationIgnored var stopped = false
    @ObservationIgnored var running = false
    @ObservationIgnored var restoredSentinel = false
    @ObservationIgnored var interrupted = false
    @ObservationIgnored private var tapRecognizer: UITapGestureRecognizer?
    @ObservationIgnored var mapSave = MapSaveTransaction()
    #if DEBUG
        let debug = ARDebugMonitor()
        private var debugObserver: AnyCancellable?
    #endif

    init(room: Room, mode: ARMode, repository: DataRepository? = nil) {
        self.room = room
        self.repository = repository
        self.mode = mode
        super.init()
        readScannedSurfaces()
        showSurfaceGuides = mode == .mapping
        // Overlays are flat unlit guides; skip camera post-processing and scene understanding the app never uses.
        view.renderOptions = [
            .disableMotionBlur, .disableDepthOfField, .disableCameraGrain, .disableHDR, .disableFaceMesh,
            .disablePersonOcclusion, .disableGroundingShadows,
        ]
        view.environment.sceneUnderstanding.options = []
        view.session.delegate = self
        view.session.delegateQueue = .main
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
        view.addGestureRecognizer(tap)
        tapRecognizer = tap
        view.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(dragged(_:))))
        applySceneOptions()
        #if DEBUG
            debugObserver = ARDebugSettings.shared.changed.sink { [weak self] in self?.applySceneOptions() }
        #endif
        memoryObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.reduceScanLoad() }
        }
    }
    deinit { if let memoryObserver { NotificationCenter.default.removeObserver(memoryObserver) } }
    func reduceScanLoad() {
        guard !renderingReduced else { return }
        renderingReduced = true
        releaseSurfaceRendering()
    }
    /// True when the device cannot run world tracking at all (for example the simulator). Drives the alert title
    /// instead of comparing message text; it never changes back because such a device never starts AR.
    private(set) var isUnsupported = false
    /// Loads annotations and the saved map before AR starts. Failures set `error`
    /// instead of blocking the screen.
    func prepare() async {
        do {
            let repository = try requireRepository()
            guard ARWorldTrackingConfiguration.isSupported else {
                isUnsupported = true
                throw AppError.message(
                    "This iPhone can’t scan or show rooms in AR. Use an iPhone with a camera that supports AR.")
            }
            let granted = await AVCaptureDevice.requestAccess(for: .video)
            guard granted else {
                throw AppError.message(
                    "Camera access is denied. Enable sitescope in Settings → Privacy & Security → Camera. The 3D view works without the camera."
                )
            }
            try room.validate()
            if mode != .mapping {
                annotations = try await repository.loadAnnotations(of: room).filter { $0.room_id == room.id }
                for annotation in annotations { try annotation.validate(room: room) }
                if let path = room.map_path {
                    do {
                        let data = try await repository.downloadAsset(path: path)
                        guard let map = try NSKeyedUnarchiver.unarchivedObject(ofClass: ARWorldMap.self, from: data),
                            map.anchors.contains(where: { $0.name == sentinelName })
                        else { throw AppError.message("Map is corrupt or belongs to another coordinate system.") }
                        savedMap = map
                    } catch {
                        self.report(
                            String(
                                format: "Map unavailable: %@. Ask the person responsible to check the room.".localized,
                                error.localizedDescription)
                        )
                    }
                }
            }
            guard !stopped else { return }
            ready = true
            if mode == .mapping {
                startMapping()
            } else if savedMap != nil {
                startMap()
            } else {
                localization.fail()
            }
            if mode != .mapping {
                await loadImageTextures()
                if !stopped { render() }
            }
        } catch {
            updateTracking(.unavailable)
            report(error)
        }
    }
    var mapAvailable: Bool { savedMap != nil }
    var canChangeScanGuide: Bool { mapSave.data == nil }
    var sentinelName: String { "sitescope.room.\(room.coordinate_id.uuidString)" }
    private func configuration(map: ARWorldMap? = nil) -> ARWorldTrackingConfiguration {
        let config = ARWorldTrackingConfiguration()
        config.planeDetection = [.horizontal, .vertical]
        config.isAutoFocusEnabled = true
        config.initialWorldMap = map
        // No depth stream or environment probes: nothing reads them, and both cost GPU time every frame.
        config.environmentTexturing = .none
        return config
    }
    /// Starts a session from scratch: tracking and anchors are dropped so the new origin is never mixed with the old one.
    private func reset(_ config: ARWorldTrackingConfiguration) {
        mapSave.reset()
        #if DEBUG
            debug.resetFrameRate()
        #endif
        if mode == .mapping { savedMap = nil }
        cancelViewCapture()
        frozenFrame = nil
        clearVisuals()
        localization.searching()
        search = RoomSearch()
        normalSince = nil
        restoredSentinel = false
        waitingForRoom = false
        moving = nil
        selected = nil
        scannedThisSession = false
        clearSurfaces()
        scan = ScanProgress()
        coverage = ScanCoverage()
        checklist = ScanChecklist()
        scanStage = .level
        lastChecklistUpdate = 0
        scanOrigin = nil
        removeScanGuides()
        lastProgressUpdate = 0
        lastMiniatureUpdate = 0
        renderingReduced = false
        trackingNormal = false
        trackingIssue = .initializing
        targetReady = false
        mapped = false
        startedAt = Date()
        running = true
        interrupted = false
        view.session.run(config, options: [.resetTracking, .removeExistingAnchors])
        applySceneOptions()
    }
    /// The sentinel anchor marks this room's origin; a saved map is only accepted if it still contains it.
    func startMapping() {
        guard ready else { return }
        reset(configuration())
        view.session.add(anchor: ARAnchor(name: sentinelName, transform: matrix_identity_float4x4))
    }
    func startMap() {
        guard ready, let savedMap else {
            report("The room’s scan can’t be used. Ask the person responsible to scan the room again.")
            return
        }
        reset(configuration(map: savedMap))
    }
    func requireRepository() throws -> DataRepository {
        guard let repository else { throw AppError.message("Please sign in.") }
        return repository
    }
    private func readScannedSurfaces() {
        let surfaces = room.surfaces ?? []
        scannedSurfaces = surfaces + RoomShell.clean(surfaces)
    }
    /// Shows a note for a moment.
    func flashHint(_ text: String) {
        hint = text
        hintTask?.cancel()
        hintTask = Task { [weak self] in
            // Cancelled by the next note, which then clears itself.
            guard (try? await Task.sleep(for: .seconds(3))) != nil else { return }
            self?.hint = nil
        }
    }
    /// Shows an error in the AR screen's alert.
    func report(_ error: Error) { self.error = error.localizedDescription }
    /// Shows a message (English, translated when shown) in the AR screen's alert.
    func report(_ message: String) { error = message }
    func dismissError() { error = nil }
    func stop() {
        mapSave.reset()
        imageLoadGeneration = UUID()
        loadingSavedImages = false
        cancelImageRequest()
        cancelViewCapture()
        stopped = true
        running = false
        view.session.pause()
        clearVisuals()
        clearSurfaces()
        imageTextures.removeAll()
        renderedContent = nil
    }
    /// Called when the app goes to background (`ARScreen` ignores `.inactive`). Pausing keeps ARKit's in-memory
    /// world map so `resume()` can relocalize instead of starting over.
    func suspend() {
        mapSave.reset()
        updateTracking(.unavailable)
        guard running else { return }
        interrupted = true
        if !waitingForRoom { localization.lose() }
        trackingNormal = false
        leaveFrozenView()
        hideSurfaces()
        view.session.pause()
    }
    /// Re-run without reset: ARKit keeps its in-memory map and anchors and relocalizes against them
    /// (see `sessionShouldAttemptRelocalization`). A full reset would throw away the scan in progress.
    func resume() {
        guard interrupted, ready, running, !stopped else { return }
        interrupted = false
        #if DEBUG
            debug.resetFrameRate()
        #endif
        view.session.run(configuration())
        normalSince = nil
        startedAt = Date()
        if mode != .mapping, localization.state != .aligned { localization.searching() }
    }
    /// Tracking is worse but the room stays where it is.
    func keepsDrawing(_ issue: TrackingIssue) -> Bool {
        [.none, .excessiveMotion, .insufficientFeatures].contains(issue)
    }
    func updateTracking(_ issue: TrackingIssue) {
        if trackingIssue != issue { trackingIssue = issue }
        let normal = issue == .none
        if trackingNormal != normal {
            trackingNormal = normal
            if normal { refreshSurfaceVisuals() } else { hideSurfaces() }
        }
        if normal {
            waitingForRoom = false
        } else if mode != .mapping, localization.state == .aligned, !keepsDrawing(issue) {
            waitingForRoom = true
        }
        if !normal {
            normalSince = nil
            coverage.interrupt()
            if scan.normalTracking {
                scan.normalTracking = false
                scan.stableSeconds = 0
                scan.coverage = coverage
            }
            surfaceStability.removeAll(keepingCapacity: true)
            placementStability.removeAll(keepingCapacity: true)
            placementTimes.removeAll(keepingCapacity: true)
            targetedSurface = nil
            cancelViewCapture()
            if targetReady { targetReady = false }
            // Moving fast or seeing little for a moment keeps the room where it is, so drawing goes on.
            if frozenFrame == nil, lineDraft.isDrawing, !keepsDrawing(issue) { endStroke() }
        }
    }
}

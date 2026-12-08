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
}

/// All session callbacks are delivered on the main queue. Views never invent spatial positions.
@MainActor final class ARController: NSObject, ObservableObject, @preconcurrency ARSessionDelegate {
    /// Feature points also show while searching for the room, so a change of state updates the scan visuals.
    @Published var localization = Localization() {
        didSet { if oldValue.state != localization.state { applySceneOptions() } }
    }
    @Published var guidance = "Preparing camera…"
    @Published var trackingNormal = false
    @Published private(set) var trackingIssue: TrackingIssue = .initializing
    @Published var targetReady = false
    @Published var viewCapture = ViewCaptureRequest()
    var lockingView: Bool { viewCapture.isPending }
    @Published var mapped = false
    @Published var draft: [Point3] = []
    @Published var lineDraft = FreehandDraft()
    @Published var draftImage: UIImage?
    @Published var imageWidth: Float = 0.4 { didSet { renderDraft() } }
    /// Quarter turns of the photo being placed, counter-clockwise on its surface; saved as part of its pose.
    @Published var imageQuarterTurns = 0 { didSet { renderDraft() } }
    /// The draft photo's turn about its surface normal (the plane's z axis).
    var imageRotation: simd_float4x4 {
        simd_float4x4(simd_quatf(angle: Float(imageQuarterTurns % 4) * .pi / 2, axis: SIMD3(0, 0, 1)))
    }
    var imageData: Data?
    var draftImageTexture: TextureResource?
    var imageTextures: [String: TextureResource] = [:]
    var cachedImageTextureCount: Int { imageTextures.count }
    var imageLoadGeneration = UUID()
    var draftImageRequest = ViewCaptureRequest()
    @Published var loadingSavedImages = false
    /// Saved image instructions shown as outlines because the texture budget is full.
    @Published var hiddenImageCount = 0
    /// Textures are at most 1024 px per side (~5 MB with mipmaps), so this bounds image memory to roughly 170 MB.
    static let maximumImageTextures = 32
    @Published var imageLoading = false
    @Published var saveScanGuide = true
    var lastDraftRender: CFTimeInterval = 0
    var aimPoint: CGPoint?
    var imageHeight: Float { imageWidth * Float((draftImage?.size.height ?? 1) / (draftImage?.size.width ?? 1)) }
    @Published private(set) var draftText = "" { didSet { renderDraft() } }
    @Published var frozenFrame: FrozenDrawingFrame?
    @Published var drawingPlane: Pose?  // roomFromDrawingPlane; immutable for this stroke.
    @Published var selected: Annotation?
    /// The message shown in the AR screen's alert; set through `report`, cleared through `dismissError`.
    @Published private(set) var error: String?
    @Published var ready = false
    /// Session is configured by hand in `reset`/`resume`, so each run explicitly chooses fresh or saved-map tracking.
    let view = ARView(frame: .zero, cameraMode: .ar, automaticallyConfigureSession: false)
    var room: Room
    /// Feature points and the mesh are scan visuals, so they change with the mode.
    @Published var mode: ARMode { didSet { applySceneOptions() } }
    /// True after Finish turns a fresh scan into drawing: alignment comes from this scan, not from recognizing a saved one.
    @Published var scannedThisSession = false
    @Published var scan = ScanProgress()
    @Published var surfaceTarget = "Find a surface"
    var targetedSurface: UUID? { didSet { if oldValue != targetedSurface { refreshSurfaceColors() } } }
    @Published var tool: AnnotationKind = .line { didSet { renderDraft() } }
    /// The shape the area tool draws; changing it reshapes the drawn one.
    @Published var shape: DrawingShape = .rectangle { didSet { reshape() } }
    /// The drag of the shape being drawn, on the drawing plane (plane-local x, y); `shapeDragging` while a finger
    /// is down, so a tap places a small shape instead.
    var shapeDrag: (start: SIMD2<Float>, end: SIMD2<Float>)?
    var shapeDragging = false
    @Published var showSurfaceGuides = true { didSet { refreshSurfaceVisuals() } }
    var detectedSurfaces: [UUID: SurfacePatch] = [:]
    /// The scan step the user is on; they move on themselves (`ScanStage`).
    @Published var scanStage: ScanStage = .level { didSet { renderScanGuides() } }
    /// Floor and walls found so far, recomputed about once a second from all detected surfaces.
    var checklist = ScanChecklist()
    var lastChecklistUpdate: TimeInterval = 0
    /// Where the scan started (camera position at the first normal tracking), the centre of the direction markers.
    var scanOrigin: SIMD3<Float>?
    var scanGuides: AnchorEntity?
    var scanGuideKey: [Int]?
    var surfaceEntities: [UUID: AnchorEntity] = [:]
    var surfaceStability: [UUID: SurfaceStability] = [:]
    var placementStability: [UUID: SurfaceStability] = [:]
    var placementTimes: [UUID: TimeInterval] = [:]
    var renderedPatches: [UUID: SurfacePatch] = [:]
    var outlineFade: AnimationResource?
    /// Written once in init and read only in deinit, so the nonisolated deinit cannot race with it.
    nonisolated(unsafe) private var memoryObserver: NSObjectProtocol?
    @Published private(set) var renderingReduced = false
    var cachedSurfaceCount: Int { detectedSurfaces.count }
    private var lastProgressUpdate: TimeInterval = 0
    private var lastMiniatureUpdate: TimeInterval = 0
    private var coverage = ScanCoverage()
    var annotations: [Annotation] = []
    var savedMap: ARWorldMap?
    var normalSince: TimeInterval?
    var startedAt = Date()
    var content: AnchorEntity?
    var preview: AnchorEntity?
    struct RenderedContent {
        struct Key: Equatable {
            let annotations: [Annotation]
            let textures: Set<String>
            let alignment: Pose
        }
        let key: Key
        let anchor: AnchorEntity
    }
    var renderedContent: RenderedContent?
    var stopped = false
    var running = false
    private var restoredSentinel = false
    var interrupted = false
    private var tapRecognizer: UITapGestureRecognizer?
    var mapSave = MapSaveTransaction()
    #if DEBUG
        let debug = ARDebugMonitor()
        private var debugObserver: AnyCancellable?
    #endif

    init(room: Room, mode: ARMode) {
        self.room = room
        self.mode = mode
        super.init()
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
    @Published private(set) var isUnsupported = false
    /// Loads annotations and the saved map before AR starts. Failures set `error` and keep the task list usable
    /// instead of blocking the screen, because tasks do not need AR.
    func prepare(repository: DataRepository) async {
        do {
            guard ARWorldTrackingConfiguration.isSupported else {
                isUnsupported = true
                throw AppError.message(
                    "This iPhone can’t scan or show rooms in AR. Use an iPhone with a camera that supports AR.")
            }
            let granted = await AVCaptureDevice.requestAccess(for: .video)
            guard granted else {
                throw AppError.message(
                    "Camera access is denied. Enable sitescope in Settings → Privacy & Security → Camera. Tasks remain available without AR."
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
                            "Map unavailable: \(error.localizedDescription). Ask the manager to restore the saved room map; tasks remain available."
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
                guidance = "This room has no scan. Ask the person responsible to scan it again."
            }
            if mode != .mapping {
                await loadImageTextures(repository: repository)
                if !stopped { render() }
            }
        } catch {
            updateTracking(.unavailable)
            report(error)
            guidance = "AR isn’t available on this device"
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
        if ARScenePreferences.lidarMesh { config.sceneReconstruction = .mesh }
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
        normalSince = nil
        restoredSentinel = false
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
        guidance = "Move slowly around the room. Look at textured walls, floor and furniture."
    }
    func startMap() {
        guard ready, let savedMap else {
            report("The room’s scan can’t be used. Ask the person responsible to scan the room again.")
            return
        }
        reset(configuration(map: savedMap))
        guidance = "Searching for the room. Look at captured details from overlapping viewpoints."
    }
    func continueSearching() {
        guard running, savedMap != nil, localization.state == .failed else { return }
        localization.searching()
        normalSince = nil
        startedAt = Date()
        guidance = "Search continues. Move to a scanned area and look at familiar details."
    }
    /// Called after the user confirms the room is the one they expect. Drawings render only once localization is `.aligned`.
    func confirm() {
        localization.confirm(normalTracking: trackingNormal)
        if localization.state == .aligned {
            render()
            renderDraft()
            refreshSurfaceVisuals()
            guidance = "Room recognized. Saved drawings are visible."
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
        localization.lose()
        trackingNormal = false
        leaveFrozenView()
        clearVisuals()
        hideSurfaces()
        view.session.pause()
        guidance =
            mode == .mapping
            ? "Scan paused. Return to continue scanning."
            : "Session paused. Return to the same spot to recover alignment."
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
        if mode != .mapping { localization.searching() }
        guidance =
            mode == .mapping
            ? "Scan resumed. Point at an area you already scanned so tracking can reconnect."
            : TrackingIssue.relocalizing.instruction
    }
    /// Runs every frame. UI state is throttled (about 4 Hz, 2 Hz when rendering is reduced) and only written when it
    /// changes, so SwiftUI does not re-render on each camera frame.
    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        guard running, !stopped, !interrupted else { return }
        #if DEBUG
            if ARDebugSettings.shared.readout { debug.observe(frame, planes: detectedSurfaces.count) }
        #endif
        let issue: TrackingIssue
        switch frame.camera.trackingState {
        case .normal: issue = .none
        case .notAvailable: issue = .unavailable
        case .limited(let reason):
            switch reason {
            case .initializing: issue = .initializing
            case .excessiveMotion: issue = .excessiveMotion
            case .insufficientFeatures: issue = .insufficientFeatures
            case .relocalizing: issue = .relocalizing
            @unknown default: issue = .unavailable
            }
        }
        updateTracking(issue)
        let normal = issue == .none
        // Apple's guidance: a map is worth saving once status is .mapped or .extending, never .limited/.notAvailable.
        let mapIsReady = frame.worldMappingStatus == .mapped || frame.worldMappingStatus == .extending
        if mapped != mapIsReady { mapped = mapIsReady }
        if frame.timestamp - lastProgressUpdate > (renderingReduced ? 0.5 : 0.25) {
            if ProcessInfo.processInfo.thermalState == .serious || ProcessInfo.processInfo.thermalState == .critical {
                reduceScanLoad()
            }
            lastProgressUpdate = frame.timestamp
            var progress = ScanProgress()
            progress.normalTracking = normal
            progress.mapReady = mapped
            // Only threshold crossings matter to the UI. Quantizing keeps `scan` equal between ticks so SwiftUI stays idle.
            let stable = normal ? Double(frame.timestamp - (normalSince ?? frame.timestamp)) : 0
            progress.stableSeconds = min(2, (stable * 2).rounded(.down) / 2)
            let features = frame.rawFeaturePoints?.points.count ?? 0
            progress.featureCount = min(features, ScanProgress.minimumFeatureCount)
            progress.detailLevel = ScanProgress.detailLevel(featureCount: features)
            progress.mapComplete = frame.worldMappingStatus == .mapped
            let cameraPosition = frame.camera.transform.columns.3.xyz
            if mode == .mapping, normal, scanOrigin == nil { scanOrigin = cameraPosition }
            if mode == .mapping && frame.timestamp - lastChecklistUpdate >= 1 {
                checklist = ScanChecklist(
                    surfaces: Array(detectedSurfaces.values), center: scanOrigin ?? cameraPosition)
                lastChecklistUpdate = frame.timestamp
            }
            progress.checklist = checklist
            if let target = checklist.target {
                // Rounded to 5° so the arrow doesn't republish the screen for every small wobble.
                let want = atan2(target.point.x - cameraPosition.x, target.point.z - cameraPosition.z)
                let have = atan2(-frame.camera.transform.columns.2.x, -frame.camera.transform.columns.2.z)
                var turn = (want - have).truncatingRemainder(dividingBy: 2 * .pi)
                if turn > .pi { turn -= 2 * .pi } else if turn < -.pi { turn += 2 * .pi }
                progress.targetTurn = (turn / (.pi / 36)).rounded() * (.pi / 36)
            }
            let visible = ScanRenderingBudget.visiblePatches(
                Array(detectedSurfaces.values), camera: frame.camera.transform.columns.3.xyz,
                maximum: renderingReduced ? 12 : 24)
            // The miniature consolidates geometry on the main thread; refresh it once a second unless the set of patches changes.
            if frame.timestamp - lastMiniatureUpdate >= 1 || visible.map(\.id) != scan.surfaces.map(\.id) {
                progress.surfaces = visible
                lastMiniatureUpdate = frame.timestamp
            } else {
                progress.surfaces = scan.surfaces
            }
            progress.observedSurfaceCount = detectedSurfaces.count
            progress.renderingReduced = renderingReduced
            if mode == .mapping {
                coverage.observe(
                    position: frame.camera.transform.columns.3.xyz, forward: -frame.camera.transform.columns.2.xyz,
                    reliable: normal && progress.hasUsefulFeatures
                        && (frame.worldMappingStatus == .mapped || frame.worldMappingStatus == .extending),
                    at: frame.timestamp)
            }
            let yaw = atan2(-frame.camera.transform.columns.2.x, -frame.camera.transform.columns.2.z)
            progress.cameraYaw =
                abs(ScanVisualization.shortAngle(from: scan.cameraYaw, to: yaw) - scan.cameraYaw) < 0.035
                ? scan.cameraYaw : yaw
            progress.coverage = coverage
            if scan != progress { scan = progress }
            renderScanGuides()
            updateTarget()
            renderScanSurfaces(visible: visible)
        }
        if normal { if normalSince == nil { normalSince = frame.timestamp } } else { normalSince = nil }
        if mode == .mapping {
            if !normal {
                setGuidance(issue.instruction)
            } else if !scan.hasUsefulFeatures {
                setGuidance(
                    "Look at a textured corner or door frame and pause briefly. More visible detail is needed for this view."
                )
            } else if !coverage.ready {
                setGuidance(coverage.instruction)
            } else if !mapped {
                setGuidance("Slowly revisit captured details so ARKit can connect the room map.")
            } else {
                setGuidance(
                    scan.canFinish
                        ? "Room map ready. Finish scanning to start drawing."
                        : "Keep moving gently until surfaces are detected and tracking is stable.")
            }
            return
        }
        if !normal { setGuidance(issue.instruction) }
        // A locked view carries its own camera and alignment, so a tracking hiccup must not take it away mid-drawing.
        // Only relocalizing (after an interruption) or no tracking at all makes the alignment uncertain. Fast moves,
        // too little detail (pointing at a table while choosing a photo) keep ARKit's origin, so the room stays
        // recognized and only placing waits for normal tracking.
        if !normal && frozenFrame == nil && localization.state == .aligned
            && (issue == .relocalizing || issue == .unavailable)
        {
            localization.searching()
            normalSince = nil
            clearVisuals()
            hideSurfaces()
            startedAt = Date()
            setGuidance(issue.instruction)
            return
        }
        if localization.recoverMap(
            restoredRoomAnchor: restoredSentinel, normalTracking: normal,
            stableSeconds: Double(frame.timestamp - (normalSince ?? frame.timestamp)),
            mapAvailable: frame.worldMappingStatus == .mapped || frame.worldMappingStatus == .extending)
        {
            render()
            renderDraft()
            refreshSurfaceVisuals()
            guidance =
                scannedThisSession
                ? "Tracking restored. Your drawings are back in place."
                : "Room recognized. Saved drawings are restored."
        }
        if localization.state == .relocalizing && Date().timeIntervalSince(startedAt) > 40 {
            localization.timedOut()
            clearVisuals()
            guidance =
                "Room not recognized yet. Look at captured corners and textured surfaces. Continue searching without a restart; drawings stay hidden."
        }
    }
    private func setGuidance(_ text: String) { if guidance != text { guidance = text } }
    func updateTracking(_ issue: TrackingIssue) {
        if trackingIssue != issue { trackingIssue = issue }
        let normal = issue == .none
        if trackingNormal != normal {
            trackingNormal = normal
            if normal { refreshSurfaceVisuals() } else { hideSurfaces() }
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
            if frozenFrame == nil, lineDraft.isDrawing { endStroke() }
        }
    }
    func session(_ session: ARSession, didAdd anchors: [ARAnchor]) { process(anchors) }
    func session(_ session: ARSession, didUpdate anchors: [ARAnchor]) { process(anchors) }
    private func process(_ anchors: [ARAnchor]) {
        guard running, !interrupted, !stopped else { return }
        for anchor in anchors {
            if let plane = anchor as? ARPlaneAnchor { updateSurface(plane) }
            if anchor.name == sentinelName { restoredSentinel = true }
        }
    }
    func session(_ session: ARSession, didRemove anchors: [ARAnchor]) {
        for anchor in anchors {
            removeSurface(id: anchor.identifier)
            if anchor.name == sentinelName {
                restoredSentinel = false
                if mode != .mapping {
                    localization.searching()
                    normalSince = nil
                    startedAt = Date()
                    clearVisuals()
                    hideSurfaces()
                    setGuidance(
                        "The saved room anchor was lost. Look at previously scanned details to recover alignment.")
                }
            }
        }
    }
    /// Keeps the current origin during transient tracking loss, so drawings stay put; recovery or restart stays an explicit user action.
    func sessionShouldAttemptRelocalization(_ session: ARSession) -> Bool { running && !stopped }
    func sessionWasInterrupted(_ session: ARSession) {
        mapSave.reset()
        updateTracking(.relocalizing)
        interrupted = true
        localization.lose()
        trackingNormal = false
        leaveFrozenView()
        clearVisuals()
        hideSurfaces()
        guidance = "AR interrupted. Recover alignment after returning."
    }
    func sessionInterruptionEnded(_ session: ARSession) { resume() }
    /// ARKit cannot recover the session in place after a fatal error, so the user has to close and reopen the room.
    func session(_ session: ARSession, didFailWithError error: Error) {
        mapSave.reset()
        updateTracking(.unavailable)
        localization.fail()
        leaveFrozenView()
        clearVisuals()
        hideSurfaces()
        report("AR session failed: \(error.localizedDescription). Close AR and reopen the room.")
    }
}

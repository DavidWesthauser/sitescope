import ARKit
import AVFoundation
import RealityKit
import simd

/// `ARSessionDelegate`: frames, anchors, tracking changes and interruptions.
extension ARController {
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
    func setGuidance(_ text: String) { if guidance != text { guidance = text } }
    func session(_ session: ARSession, didAdd anchors: [ARAnchor]) { process(anchors) }
    func session(_ session: ARSession, didUpdate anchors: [ARAnchor]) { process(anchors) }
    func process(_ anchors: [ARAnchor]) {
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

import ARKit
import RealityKit
import UIKit
import simd

/// The locked view: a snapshot of the screen to draw on while the phone moves freely.
extension ARController {
    /// Locks the view: snapshots the screen and fixes the drawing plane. The snapshot completes asynchronously,
    /// so the result is re-checked on the main actor and discarded if tracking was lost or the phone was moving.
    func freezeView() {
        if frozenFrame != nil {
            resumeCamera()
            return
        }
        guard mode == .editing, !lockingView, trackingNormal, let alignment = localization.roomToSession,
            let frame = view.session.currentFrame
        else { return }
        guard draft.isEmpty else {
            report("Save or clear this drawing before locking a new view.")
            return
        }
        let viewport = view.bounds.size
        guard let hit = hit(aimPoint ?? CGPoint(x: viewport.width / 2, y: viewport.height / 2)) else {
            report(
                "Aim at a detected wall or floor and hold steady briefly while it refines. Use measured-distance placement if no surface is detected."
            )
            return
        }
        guard let request = viewCapture.begin() else { return }
        lockPlane(point: hit.columns.3.xyz, normal: hit.columns.1.xyz, camera: frame.camera)
        let vp =
            frame.camera.projectionMatrix(for: .portrait, viewportSize: viewport, zNear: 0.01, zFar: 100)
            * frame.camera.viewMatrix(for: .portrait)
        view.snapshot(saveToHDR: false) { [weak self] image in
            Task { @MainActor in
                guard let self, self.viewCapture.accepts(request) else { return }
                defer { self.viewCapture.finish(request) }
                guard let image, self.trackingNormal, self.localization.state == .aligned, !self.stopped else {
                    if self.draft.isEmpty { self.drawingPlane = nil }
                    return
                }
                guard self.draft.isEmpty else { return }
                // A camera pose that is not valid counts as not steady: the user is asked to hold still and lock again.
                guard let current = self.view.session.currentFrame,
                    let before = try? Pose(frame.camera.transform), let after = try? Pose(current.camera.transform),
                    CameraCaptureQuality.isSteady(from: before, to: after)
                else {
                    self.drawingPlane = nil
                    self.report("Hold the phone steady for a moment, then lock the view again.")
                    return
                }
                self.frozenFrame = FrozenDrawingFrame(
                    image: image, viewProjection: vp, viewport: viewport, sessionFromRoom: alignment)
                self.guidance = "View locked. Draw or type on this fixed surface, then resume the camera."
            }
        }
    }
    func cancelViewCapture() {
        if viewCapture.isPending {
            viewCapture.cancel()
            if draft.isEmpty { drawingPlane = nil }
        }
    }
    func resumeCamera() {
        cancelViewCapture()
        frozenFrame = nil
        if draft.isEmpty { drawingPlane = nil }
        // Tracking may have dropped while the view was locked; apply the deferred de-alignment now.
        if !trackingNormal, localization.state == .aligned {
            localization.searching()
            normalSince = nil
            startedAt = Date()
            clearVisuals()
            hideSurfaces()
            guidance = trackingIssue.instruction
        }
    }
    /// Session-level loss (background, interruption, failure) still ends a locked view.
    func leaveFrozenView() {
        if lineDraft.isDrawing { endStroke() }
        cancelViewCapture()
        frozenFrame = nil
        if draft.isEmpty { drawingPlane = nil }
    }
}

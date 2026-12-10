import ARKit
import RealityKit
import UIKit
import simd

/// Placement targeting and touch drawing.
extension ARViewModel {
    /// Raycast hit that is safe to place on: the plane must be settled and the hit within the 0.15–5 m range.
    func hit(_ point: CGPoint) -> simd_float4x4? {
        // A plane ARKit reports with an invalid transform is not safe to place on, so it counts as no hit.
        guard trackingNormal else { return nil }
        guard let query = view.makeRaycastQuery(from: point, allowing: .existingPlaneGeometry, alignment: .any),
            let result = view.session.raycast(query).first,
            let frame = view.session.currentFrame,
            let plane = result.anchor as? ARPlaneAnchor, let pose = try? Pose(plane.transform),
            placementSurfaceIsReady(id: plane.identifier, pose: pose, at: frame.timestamp)
        else { return nil }
        let distance = simd_distance(frame.camera.transform.columns.3.xyz, result.worldTransform.columns.3.xyz)
        guard distance >= 0.15, distance <= 5 else { return nil }
        return result.worldTransform
    }
    func updateTarget() {
        guard trackingNormal, let point = aimPoint,
            let query = view.makeRaycastQuery(from: point, allowing: .existingPlaneGeometry, alignment: .any),
            let result = view.session.raycast(query).first,
            let plane = result.anchor as? ARPlaneAnchor,
            let camera = view.session.currentFrame?.camera
        else {
            targetedSurface = nil
            let known = mode == .editing && aimPoint.flatMap(liveSurface) != nil
            setTarget(ready: known, text: "Aim at a detected surface")
            return
        }
        let distance = simd_distance(camera.transform.columns.3.xyz, result.worldTransform.columns.3.xyz)
        let settled =
            // An invalid plane transform means the plane is not settled yet.
            (try? Pose(plane.transform)).map {
                placementSurfaceIsReady(id: plane.identifier, pose: $0, at: view.session.currentFrame?.timestamp ?? 0)
            } ?? false
        // ARKit stops reporting a plane that no longer changes, which then never counts as settled.
        let ready = (settled || mode == .editing) && distance >= 0.15 && distance <= 5
        targetedSurface = ready ? plane.identifier : nil
        // A 5 cm readout avoids republishing the whole screen for millimetre jitter.
        setTarget(
            ready: ready,
            text: distance > 5
                ? "Move closer to the surface"
                : (distance < 0.15
                    ? "Move slightly away from the surface"
                    : (!settled
                        ? "Surface refining — hold steady briefly"
                        : String(
                            format: "%@ · %.2f m",
                            plane.alignment == .vertical ? "Vertical surface" : "Horizontal surface",
                            (distance * 20).rounded() / 20))))
    }
    private func setTarget(ready: Bool, text: String) {
        if targetReady != ready { targetReady = ready }
        if surfaceTarget != text { surfaceTarget = text }
    }
    /// Placement tracking is independent of the display cache, including large/offscreen planes.
    func placementSurfaceIsReady(id: UUID, pose: Pose, at time: TimeInterval) -> Bool {
        if placementStability[id] == nil, placementStability.count >= 4,
            let oldest = placementTimes.min(by: { $0.value < $1.value })?.key
        {
            placementStability.removeValue(forKey: oldest)
            placementTimes.removeValue(forKey: oldest)
        }
        var quality = placementStability[id] ?? surfaceStability[id] ?? SurfaceStability()
        quality.observe(pose, at: time)
        placementStability[id] = quality
        placementTimes[id] = time
        return quality.isReady(at: time)
    }
    @objc func tapped(_ recognizer: UITapGestureRecognizer) {
        let point = recognizer.location(in: view)
        if mode != .mapping, localization.state == .aligned {
            var entity = view.entity(at: point)
            while let current = entity {
                if let id = UUID(uuidString: current.name), let item = annotations.first(where: { $0.id == id }) {
                    selected = item
                    return
                }
                entity = current.parent
            }
            if mode == .editing && tool != .line {
                startOver()
                captureScreenPoint(point)
            }
        }
    }
    @objc func dragged(_ recognizer: UIPanGestureRecognizer) {
        guard mode == .editing, [.line, .arrow, .area].contains(tool) else { return }
        switch recognizer.state {
        case .began:
            beginStroke()
            if tool == .area { beginShapeDrag() }
            captureScreenPoint(recognizer.location(in: view), reportMiss: false)
        case .changed: captureScreenPoint(recognizer.location(in: view), reportMiss: false)
        case .ended:
            captureScreenPoint(recognizer.location(in: view), reportMiss: false)
            endStroke()
            endShapeDrag()
        case .cancelled, .failed:
            endStroke()
            endShapeDrag()
        default: break
        }
    }
    /// A new drag draws a new shape (replacing the one drawn before).
    func beginShapeDrag() {
        shapeDragging = true
        shapeDrag = nil
        startOver()
    }
    func endShapeDrag() {
        guard shapeDragging else { return }
        shapeDragging = false
        if draft.isEmpty { flashHint(Self.noSurface) }
        releaseUnusedPlane()
        // The throttled drag may have skipped the last position.
        renderDraft()
    }
    /// Draws the shape for a point on the drawing plane: while dragging, from where the drag started; for a tap,
    /// a small shape around the point.
    private func shapePoint(_ point: Point3) {
        guard let plane = drawingPlane else { return }
        let local = simd_inverse(plane.matrix) * SIMD4(point.vector, 1)
        let flat = SIMD2(local.x, local.y)
        if shapeDragging {
            shapeDrag = (shapeDrag?.start ?? flat, flat)
        } else {
            let half = SIMD2<Float>(repeating: 0.15)
            shapeDrag = shape == .circle ? (flat, flat + SIMD2(0.15, 0)) : (flat - half, flat + half)
        }
        reshape()
    }
    /// The draft outline from the current drag and shape, in room coordinates on the drawing plane.
    func reshape() {
        guard tool == .area, let plane = drawingPlane, let drag = shapeDrag else { return }
        guard let outline = shape.outline(from: drag.start, to: drag.end) else { return }
        draft = outline.map { Point3((plane.matrix * SIMD4($0.x, $0.y, 0, 1)).xyz) }
        renderDraft(throttled: shapeDragging)
    }
    func beginStroke() { if !lockingView && tool == .line && !lineDraft.isDrawing { lineDraft.begin() } }
    func endStroke() {
        if tool == .line {
            // Drags don't report single misses; say once per stroke why it left nothing behind.
            if lineDraft.isDrawing, (lineDraft.strokes.last?.count ?? 0) < 2, drawingPlane == nil {
                flashHint(Self.noSurface)
            }
            lineDraft.end()
            draft = lineDraft.points
            releaseUnusedPlane()
            renderDraft()
        }
    }
    /// Unprojects a screen point onto the room-fixed drawing plane. A locked view uses the snapshot's own
    /// view-projection, so drawing stays correct after the camera moves. Transform order: the plane in session
    /// space is sessionFromRoom × roomFromPlane; the hit is mapped back with inverse(sessionFromRoom).
    func captureScreenPoint(_ point: CGPoint, reportMiss: Bool = true) {
        // On a locked view the snapshot's own projection and alignment are authoritative; live tracking is not needed.
        guard mode == .editing, !lockingView, trackingNormal || frozenFrame != nil,
            let alignment = frozenFrame?.sessionFromRoom ?? localization.roomToSession
        else { return }
        guard let camera = view.session.currentFrame?.camera else { return }
        let viewport = frozenFrame?.viewport ?? view.bounds.size
        guard viewport.width > 0, viewport.height > 0 else { return }
        let vp =
            frozenFrame?.viewProjection ?? camera.projectionMatrix(
                for: .portrait, viewportSize: viewport, zNear: 0.01, zFar: 100) * camera.viewMatrix(for: .portrait)
        let inverse = simd_inverse(vp)
        let rayAt = { (p: CGPoint) in
            DrawingGeometry.ray(
                screen: SIMD2(Float(p.x / viewport.width), Float(p.y / viewport.height)), inverseViewProjection: inverse
            )
        }
        guard let ray = rayAt(point) else { return }
        if drawingPlane == nil {
            guard let surface = surface(at: point, ray: ray, alignment: alignment) else {
                if reportMiss { flashHint(Self.noSurface) }
                return
            }
            lockPlane(point: surface.point, normal: surface.normal, camera: camera)
        }
        guard let drawingPlane else { return }
        // A plane that no longer makes a valid pose after re-alignment gets no point; the next touch tries again.
        guard let sessionPlane = try? Pose(alignment.matrix * drawingPlane.matrix),
            let position = DrawingGeometry.intersection(ray, plane: sessionPlane)
        else { return }
        let roomPoint = (simd_inverse(alignment.matrix) * SIMD4(position, 1)).xyz
        // The plane is endless; only points on the detected wall or floor it came from count.
        guard DrawingGeometry.isOnSurface(roomPoint, plane: drawingPlane, surfaces: knownSurfaces(alignment)) else {
            if reportMiss && tool != .line {
                flashHint("That’s off the surface. Place it on the detected wall or floor.")
            }
            return
        }
        appendPoint(Point3(roomPoint))
    }
    static let noSurface = "No surface here yet. Point at it for a moment, then try again."

    /// The surface under a touch, in session coordinates: what ARKit sees there right now, else what the scan or this
    /// session has found. Without the second, a wall that was scanned can't be drawn on until ARKit sees it anew.
    func surface(at point: CGPoint, ray: SpatialRay, alignment: Pose) -> (point: SIMD3<Float>, normal: SIMD3<Float>)? {
        // A locked view shows the past, so the live camera says nothing about it.
        if frozenFrame == nil, let hit = hit(point) { return (hit.columns.3.xyz, hit.columns.1.xyz) }
        let roomFromSession = simd_inverse(alignment.matrix)
        let inRoom = SpatialRay(
            origin: (roomFromSession * SIMD4(ray.origin, 1)).xyz,
            direction: (roomFromSession * SIMD4(ray.direction, 0)).xyz)
        guard let found = DrawingGeometry.nearestHit(inRoom, surfaces: knownSurfaces(alignment)) else { return nil }
        return ((alignment.matrix * SIMD4(found.point, 1)).xyz, (alignment.matrix * SIMD4(found.normal, 0)).xyz)
    }
    /// The ray through a point of the live camera image, in session coordinates.
    private func liveRay(_ point: CGPoint, camera: ARCamera) -> SpatialRay? {
        let viewport = view.bounds.size
        guard viewport.width > 0, viewport.height > 0 else { return nil }
        let projection =
            camera.projectionMatrix(for: .portrait, viewportSize: viewport, zNear: 0.01, zFar: 100)
            * camera.viewMatrix(for: .portrait)
        return DrawingGeometry.ray(
            screen: SIMD2(Float(point.x / viewport.width), Float(point.y / viewport.height)),
            inverseViewProjection: simd_inverse(projection))
    }
    /// The surface at a point of the live camera image.
    func liveSurface(at point: CGPoint) -> (point: SIMD3<Float>, normal: SIMD3<Float>)? {
        guard trackingNormal, let alignment = localization.roomToSession,
            let camera = view.session.currentFrame?.camera, let ray = liveRay(point, camera: camera)
        else { return nil }
        return surface(at: point, ray: ray, alignment: alignment)
    }
    /// The surfaces of the saved scan, also as whole walls from floor to ceiling, plus the ones detected in this
    /// session, in room coordinates.
    private func knownSurfaces(_ alignment: Pose) -> [SurfacePatch] {
        let roomFromSession = simd_inverse(alignment.matrix)
        let live = detectedSurfaces.values.compactMap { patch -> SurfacePatch? in
            // A surface without a valid pose in room coordinates is left out of the check.
            guard let pose = try? Pose(roomFromSession * patch.pose.matrix) else { return nil }
            var moved = patch
            moved.pose = pose
            return moved
        }
        return scannedSurfaces + live
    }
    /// Lets go of the wall that was touched when nothing was drawn on it, so the next touch can pick another one.
    private func releaseUnusedPlane() {
        if draft.isEmpty && frozenFrame == nil { drawingPlane = nil }
    }
    /// A new shape or photo replaces the one drawn before, so it may go onto another wall.
    private func startOver() {
        if frozenFrame == nil { drawingPlane = nil }
    }
    /// Stores the drawing plane in room coordinates (inverse(sessionFromRoom) × session plane), so it stays fixed
    /// to the room when ARKit re-aligns the session.
    func lockPlane(point: SIMD3<Float>, normal: SIMD3<Float>, camera: ARCamera) {
        guard let alignment = localization.roomToSession else { return }
        let right = simd_inverse(camera.viewMatrix(for: .portrait)).columns.0.xyz
        // No plane fits a degenerate hit (e.g. the camera looks along the surface): nothing is locked, the user draws again.
        guard
            let plane = try? DrawingGeometry.plane(
                at: point, normal: normal, camera: camera.transform.columns.3.xyz, preferredRight: right)
        else { return }
        // An invalid pose leaves no locked plane, so the point is not placed rather than placed wrongly.
        drawingPlane = try? Pose(simd_inverse(alignment.matrix) * plane.matrix)
    }
    func appendPoint(_ point: Point3) {
        switch tool {
        case .text, .marker, .image: draft = [point]
        case .arrow:
            if draft.isEmpty {
                draft = [point]
            } else if simd_distance(draft[0].vector, point.vector) > 0.02 {
                if draft.count == 1 { draft.append(point) } else { draft = [draft[0], point] }
            }
        case .line:
            lineDraft.append(point)
            draft = lineDraft.points
        case .area:
            shapePoint(point)
            return
        }
        renderDraft(throttled: tool == .line && lineDraft.isDrawing)
    }
    /// Capture at the centre crosshair; manual distance is an explicit adjustment, never a silent fallback.
    func capture(distance: Float? = nil) {
        guard !lockingView else { return }
        guard trackingNormal, let frame = view.session.currentFrame else {
            report("Wait for normal tracking.")
            return
        }
        let point = aimPoint ?? CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        if mode == .editing, distance == nil || drawingPlane != nil {
            captureScreenPoint(point)
            return
        }
        var matrix: simd_float4x4
        if let distance {
            let viewport = view.bounds.size
            guard viewport.width > 0, viewport.height > 0 else { return }
            let vp =
                frame.camera.projectionMatrix(for: .portrait, viewportSize: viewport, zNear: 0.01, zFar: 100)
                * frame.camera.viewMatrix(for: .portrait)
            guard
                let ray = DrawingGeometry.ray(
                    screen: SIMD2(Float(point.x / viewport.width), Float(point.y / viewport.height)),
                    inverseViewProjection: simd_inverse(vp)),
                let position = DrawingGeometry.measuredPoint(
                    camera: frame.camera.transform.columns.3.xyz, direction: ray.direction, distance: distance)
            else { return }
            matrix = frame.camera.transform
            matrix.columns.3 = SIMD4(position, 1)
        } else {
            guard let hit = hit(point) else {
                flashHint(Self.noSurface)
                return
            }
            matrix = hit
        }
        let position = Point3(matrix.columns.3.xyz)
        if mode == .mapping { return }
        guard mode == .editing, let alignment = localization.roomToSession else {
            report("Confirm room alignment before placing instructions.")
            return
        }
        if drawingPlane == nil {
            lockPlane(point: position.vector, normal: frame.camera.transform.columns.2.xyz, camera: frame.camera)
        }
        let roomPoint = (simd_inverse(alignment.matrix) * SIMD4(position.vector, 1)).xyz
        appendPoint(Point3(roomPoint))
    }
    func undoPoint() {
        guard !draft.isEmpty else { return }
        if tool == .line {
            lineDraft.undo()
            draft = lineDraft.points
        } else if tool == .area {
            // A shape is one piece: undo removes it.
            draft = []
            shapeDrag = nil
        } else {
            draft.removeLast()
        }
        if draft.isEmpty && frozenFrame == nil { drawingPlane = nil }
        renderDraft()
    }
    func clearDraft() {
        lineDraft.clear()
        draft = []
        shapeDrag = nil
        if frozenFrame == nil { drawingPlane = nil }
        if let preview { view.scene.removeAnchor(preview) }
        preview = nil
        imageQuarterTurns = 0
    }
    /// Stores points relative to the first draft point in the drawing plane's frame, so the annotation moves with
    /// its surface rather than with the session origin. Throws unless the room is aligned and the shape validates.
    func makeAnnotation(kind: DrawingKind, image: SpatialImage? = nil) throws -> Drawing {
        guard localization.roomToSession != nil, let first = draft.first else {
            throw AppError.message("Capture a point after aligning the room.")
        }
        var matrix = drawingPlane?.matrix ?? matrix_identity_float4x4
        matrix.columns.3 = SIMD4(first.vector, 1)
        // A photo keeps its turn in the pose; its points are just the centre, so they don't change.
        if kind == .image { matrix = matrix * imageRotation }
        let inverse = simd_inverse(matrix)
        let paths =
            kind == .line
            ? lineDraft.strokes.filter { $0.count >= 2 }.map { $0.map { Point3((inverse * SIMD4($0.vector, 1)).xyz) } }
            : []
        let points =
            kind == .line
            ? Array((paths.first ?? []).prefix(128)) : draft.map { Point3((inverse * SIMD4($0.vector, 1)).xyz) }
        var result = Drawing(room: room, kind: kind, pose: try Pose(matrix), points: points)
        result.image = image
        if kind == .line { result.strokes = paths }
        do { try result.validate(room: room) } catch {
            throw AppError.message(
                kind == .area
                    ? "Drag on a detected surface to draw the shape."
                    : (kind == .image
                        ? "Check the image, its size and position on the surface."
                        : "Draw at least one stroke, then lift your finger."))
        }
        return result
    }
}

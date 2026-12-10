import ARKit
import RealityKit
import simd

/// Moving a drawing with the finger: along its wall, or over to another one.
extension ARViewModel {
    struct Move {
        let item: Drawing
        /// Where on the drawing the finger took hold, in its own plane.
        let grab: SIMD2<Float>
        var pose: Pose
    }

    /// Takes hold of the drawing under the finger: any with the select tool, otherwise only the selected one.
    func startMove(at point: CGPoint) -> Bool {
        guard canEdit, mode != .mapping, !waitingForRoom, frozenFrame == nil, let item = drawing(at: point),
            selecting || item.id == selected?.id, let aim = roomAim(at: point),
            let hit = DrawingGeometry.intersection(aim.ray, plane: item.pose)
        else { return false }
        let local = simd_inverse(item.pose.matrix) * SIMD4(hit, 1)
        selected = item
        moving = Move(item: item, grab: SIMD2(local.x, local.y), pose: item.pose)
        return true
    }
    func move(to point: CGPoint) {
        guard var move = moving, !waitingForRoom, let aim = roomAim(at: point) else { return }
        var matrix = move.pose.matrix
        if let surface = aim.surface {
            let normal = matrix.columns.2.xyz
            let sameWall =
                abs(simd_dot(simd_normalize(surface.normal), normal)) > 0.9
                && abs(simd_dot(surface.point - matrix.columns.3.xyz, normal)) < 0.1
            // A surface no plane fits leaves the drawing on the one it is on.
            if !sameWall,
                let old = try? DrawingGeometry.plane(
                    at: matrix.columns.3.xyz, normal: normal, camera: matrix.columns.3.xyz + normal,
                    preferredRight: aim.right),
                let new = try? DrawingGeometry.plane(
                    at: surface.point, normal: surface.normal, camera: aim.ray.origin, preferredRight: aim.right)
            {
                // Keeps how far the drawing is turned on its wall.
                matrix = new.matrix * simd_inverse(old.matrix) * matrix
            }
        }
        // A pose that isn't valid is skipped; the next movement of the finger gives another.
        guard let plane = try? Pose(matrix), let hit = DrawingGeometry.intersection(aim.ray, plane: plane),
            simd_distance(hit, aim.ray.origin) <= 5
        else { return }
        matrix.columns.3 = SIMD4(hit - (matrix * SIMD4(move.grab.x, move.grab.y, 0, 0)).xyz, 1)
        guard let pose = try? Pose(matrix) else { return }
        move.pose = pose
        moving = move
        content?.findEntity(named: move.item.id.uuidString)?.transform = Transform(matrix: matrix)
    }
    func endMove() {
        guard let move = moving else { return }
        moving = nil
        change(move.item) { $0.pose = move.pose }
    }

    private struct Aim {
        let ray: SpatialRay
        let surface: (point: SIMD3<Float>, normal: SIMD3<Float>)?
        /// To the right as the camera sees it.
        let right: SIMD3<Float>
    }
    /// What the finger points at, in room coordinates.
    private func roomAim(at point: CGPoint) -> Aim? {
        guard let alignment = localization.roomToSession, let camera = view.session.currentFrame?.camera,
            let ray = liveRay(point, camera: camera)
        else { return nil }
        let roomFromSession = simd_inverse(alignment.matrix)
        func place(_ p: SIMD3<Float>) -> SIMD3<Float> { (roomFromSession * SIMD4(p, 1)).xyz }
        func direction(_ d: SIMD3<Float>) -> SIMD3<Float> { (roomFromSession * SIMD4(d, 0)).xyz }
        let found = surface(at: point, ray: ray, alignment: alignment, guessing: false)
        return Aim(
            ray: SpatialRay(origin: place(ray.origin), direction: direction(ray.direction)),
            surface: found.map { (place($0.point), direction($0.normal)) },
            right: direction(simd_inverse(camera.viewMatrix(for: .portrait)).columns.0.xyz))
    }
}

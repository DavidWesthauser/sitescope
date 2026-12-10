import ARKit
import RealityKit
import simd

/// Scan visuals and mesh drawing. With the LiDAR mesh on (`ARScenePreferences`), freehand points land on the scene
/// mesh; the locked plane still supplies the annotation's pose and tube orientation, so the saved format is unchanged.
extension ARViewModel {
    /// Feature points show while scanning and recognizing, the mesh while scanning. The mesh gets collision shapes
    /// only for drawing, whose raycast needs them: building them for a growing mesh is expensive.
    func applySceneOptions() {
        var options: ARView.DebugOptions = []
        // Feature points while scanning and while searching for the room: recognition matches the same points.
        if ARScenePreferences.featurePoints && (mode == .mapping || localization.state != .aligned) {
            options.insert(.showFeaturePoints)
        }
        if mode == .mapping && sessionHasMesh { options.insert(.showSceneUnderstanding) }
        #if DEBUG
            options.formUnion(ARDebugSettings.shared.debugOptions)
        #endif
        view.debugOptions = options
        view.environment.sceneUnderstanding.options = sessionHasMesh && mode == .editing ? [.collision] : []
    }
    /// The setting alone is not enough: the mesh only exists once a session was started with it.
    var sessionHasMesh: Bool {
        (view.session.configuration as? ARWorldTrackingConfiguration)?.sceneReconstruction.contains(.mesh) == true
    }
    var drawsOnMesh: Bool { sessionHasMesh }
    private func meshSurface(_ ray: SpatialRay) -> (point: SIMD3<Float>, normal: SIMD3<Float>)? {
        guard
            let hit = view.scene.raycast(
                origin: ray.origin, direction: ray.direction, length: 5, query: .nearest, mask: .sceneUnderstanding
            ).first
        else { return nil }
        return DrawingGeometry.surfacePoint(hit: hit.position, normal: hit.normal, viewer: ray.origin)
    }
    /// Points over a mesh hole are skipped instead of falling back to the plane, which would make the stroke
    /// jump. The first point fixes the plane only where the mesh normal agrees with four neighbours 8 pt away.
    func captureMeshPoint(
        _ point: CGPoint, rayAt: (CGPoint) -> SpatialRay?, camera: ARCamera, alignment: Pose
    ) {
        guard let surface = rayAt(point).flatMap(meshSurface) else { return }
        if drawingPlane == nil {
            let neighbours = [CGPoint(x: -8, y: 0), CGPoint(x: 8, y: 0), CGPoint(x: 0, y: -8), CGPoint(x: 0, y: 8)]
                .compactMap { rayAt(CGPoint(x: point.x + $0.x, y: point.y + $0.y)).flatMap(meshSurface)?.normal }
            guard let normal = DrawingGeometry.consistentNormal([surface.normal] + neighbours, minimumCount: 4)
            else { return }
            lockPlane(point: surface.point, normal: normal, camera: camera)
            guard drawingPlane != nil else { return }
        }
        appendPoint(Point3((simd_inverse(alignment.matrix) * SIMD4(surface.point, 1)).xyz))
    }
}

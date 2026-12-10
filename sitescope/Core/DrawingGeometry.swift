import Foundation
import simd

public struct SpatialRay: Sendable {
    public var origin: SIMD3<Float>
    public var direction: SIMD3<Float>
    public init(origin: SIMD3<Float>, direction: SIMD3<Float>) {
        self.origin = origin
        self.direction = direction
    }
}
public struct ArrowGeometry: Sendable {
    public let tail: SIMD3<Float>
    public let tip: SIMD3<Float>
    public let left: SIMD3<Float>
    public let right: SIMD3<Float>
}
public enum DrawingGeometry {
    /// Construct an XY drawing plane with Z facing the observer. Orientation is fixed at placement.
    public static func plane(
        at point: SIMD3<Float>, normal: SIMD3<Float>, camera: SIMD3<Float>, preferredRight: SIMD3<Float>
    ) throws -> Pose {
        guard simd_length(normal) > 0.001 else { throw SpatialError.invalidGeometry }
        var z = simd_normalize(normal)
        if simd_dot(z, camera - point) < 0 { z = -z }
        var x: SIMD3<Float>
        // Near-vertical normals (floor, ceiling) make cross(up, z) degenerate; use the preferred right instead.
        if abs(z.y) < 0.9 {
            x = simd_normalize(simd_cross(SIMD3(0, 1, 0), z))
        } else {
            let projected = preferredRight - z * simd_dot(preferredRight, z)
            guard simd_length(projected) > 0.001 else { throw SpatialError.invalidGeometry }
            x = simd_normalize(projected)
        }
        let y = simd_normalize(simd_cross(z, x))
        return try Pose(simd_float4x4(columns: (SIMD4(x, 0), SIMD4(y, 0), SIMD4(z, 0), SIMD4(point, 1))))
    }
    /// A drawing point on a reconstructed surface: the normal is turned toward the viewer and the point is lifted
    /// along it, so a stroke sits on top of a noisy mesh instead of inside it. Nil outside the 0.15–5 m placement
    /// range or for degenerate input.
    public static func surfacePoint(
        hit: SIMD3<Float>, normal: SIMD3<Float>, viewer: SIMD3<Float>, lift: Float = 0.003
    ) -> (point: SIMD3<Float>, normal: SIMD3<Float>)? {
        guard [hit, normal, viewer].allSatisfy({ [$0.x, $0.y, $0.z].allSatisfy(\.isFinite) }),
            simd_length(normal) > 0.001, (0.15...5).contains(simd_distance(hit, viewer))
        else { return nil }
        var facing = simd_normalize(normal)
        if simd_dot(facing, viewer - hit) < 0 { facing = -facing }
        return (hit + facing * lift, facing)
    }
    /// Mean of surface normals sampled around one touch, or nil when there are too few or one deviates by more
    /// than `maximumAngle` from the mean. A single mesh triangle is too noisy to fix a drawing plane on.
    public static func consistentNormal(
        _ normals: [SIMD3<Float>], minimumCount: Int = 4, maximumAngle: Float = .pi / 9
    ) -> SIMD3<Float>? {
        let units = normals.filter { simd_length($0) > 0.001 }.map(simd_normalize)
        guard units.count >= max(1, minimumCount) else { return nil }
        let sum = units.reduce(SIMD3<Float>.zero, +)
        guard simd_length(sum) > 0.001 else { return nil }
        let mean = simd_normalize(sum)
        let limit = cos(maximumAngle)
        return units.allSatisfy({ simd_dot($0, mean) >= limit }) ? mean : nil
    }
    /// A measured distance follows the selected screen ray, including off-centre crosshairs.
    public static func measuredPoint(camera: SIMD3<Float>, direction: SIMD3<Float>, distance: Float) -> SIMD3<Float>? {
        guard distance.isFinite, (0.1...10).contains(distance),
            [camera.x, camera.y, camera.z, direction.x, direction.y, direction.z].allSatisfy(\.isFinite),
            simd_length(direction) > 0.001
        else { return nil }
        return camera + simd_normalize(direction) * distance
    }
    /// Screen coordinates are normalized top-left 0...1, using the captured camera's exact projection.
    /// The ray is built from the near (z = 0) and far (z = 1) NDC depths; the unprojected points are divided by w.
    public static func ray(screen: SIMD2<Float>, inverseViewProjection: simd_float4x4) -> SpatialRay? {
        let ndc = SIMD2(2 * screen.x - 1, 1 - 2 * screen.y)
        let a = inverseViewProjection * SIMD4(ndc.x, ndc.y, 0, 1)
        let b = inverseViewProjection * SIMD4(ndc.x, ndc.y, 1, 1)
        guard abs(a.w) > 0.000001, abs(b.w) > 0.000001 else { return nil }
        let origin = a.xyz / a.w
        let delta = b.xyz / b.w - origin
        guard [origin.x, origin.y, origin.z, delta.x, delta.y, delta.z].allSatisfy(\.isFinite),
            simd_length(delta) > 0.0001
        else { return nil }
        return SpatialRay(origin: origin, direction: simd_normalize(delta))
    }
    /// Ray-plane hit within 0...20 m in front of the origin. Near-parallel rays are rejected because
    /// the division would place the hit far outside any useful drawing range.
    public static func intersection(_ ray: SpatialRay, plane: Pose) -> SIMD3<Float>? {
        let normal = plane.matrix.columns.2.xyz
        let denominator = simd_dot(normal, ray.direction)
        guard abs(denominator) > 0.001 else { return nil }
        let distance = simd_dot(plane.matrix.columns.3.xyz - ray.origin, normal) / denominator
        guard distance > 0, distance < 20 else { return nil }
        let point = ray.origin + ray.direction * distance
        return [point.x, point.y, point.z].allSatisfy(\.isFinite) ? point : nil
    }
    /// Whether `point` lies on one of `surfaces` that shares the drawing plane: same orientation (within about
    /// 20 degrees), at most `planeTolerance` in front of or behind it, and inside its outline or at most `margin`
    /// outside. Placing on the endless mathematical plane beyond a detected wall or floor is what this prevents.
    /// True when no surface shares the plane (a plane from measured-distance placement has nothing to check).
    public static func isOnSurface(
        _ point: SIMD3<Float>, plane: Pose, surfaces: [SurfacePatch], margin: Float = 0.08,
        planeTolerance: Float = 0.08
    ) -> Bool {
        let normal = plane.matrix.columns.2.xyz
        let origin = plane.matrix.columns.3.xyz
        let sharing = surfaces.filter { patch in
            let patchNormal = patch.pose.matrix.columns.1.xyz
            return abs(simd_dot(patchNormal, normal)) > 0.94
                && abs(simd_dot(patch.pose.matrix.columns.3.xyz - origin, normal)) < planeTolerance * 2
        }
        guard !sharing.isEmpty else { return true }
        return sharing.contains { patch in
            let local = simd_inverse(patch.pose.matrix) * SIMD4(point, 1)
            guard abs(local.y) < planeTolerance else { return false }
            let polygon = patch.vertices.map { SIMD2($0.x, $0.z) }
            let flat = SIMD2(local.x, local.z)
            return contains(polygon, flat) || distance(from: flat, to: polygon) <= margin
        }
    }
    static func contains(_ polygon: [SIMD2<Float>], _ p: SIMD2<Float>) -> Bool {
        guard polygon.count >= 3 else { return false }
        var inside = false
        var j = polygon.count - 1
        for i in polygon.indices {
            let a = polygon[i]
            let b = polygon[j]
            if (a.y > p.y) != (b.y > p.y), p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x { inside.toggle() }
            j = i
        }
        return inside
    }
    static func distance(from p: SIMD2<Float>, to polygon: [SIMD2<Float>]) -> Float {
        guard let last = polygon.last else { return .infinity }
        var best = Float.infinity
        var previous = last
        for current in polygon {
            let edge = current - previous
            let length = simd_length_squared(edge)
            let t = length > 0 ? max(0, min(1, simd_dot(p - previous, edge) / length)) : 0
            best = min(best, simd_distance(p, previous + edge * t))
            previous = current
        }
        return best
    }
    /// Inverse of `ray`: returns normalized top-left screen coordinates, or nil for points behind the camera
    /// (w is not positive) or with non-finite projections.
    public static func project(_ point: SIMD3<Float>, viewProjection: simd_float4x4) -> SIMD2<Float>? {
        let clip = viewProjection * SIMD4(point, 1)
        guard clip.w > 0.001 else { return nil }
        let p = clip.xyz / clip.w
        guard p.x.isFinite, p.y.isFinite else { return nil }
        return SIMD2((p.x + 1) / 2, (1 - p.y) / 2)
    }
    /// Straight shaft and a triangular head in the drawing plane, independent of camera rotation.
    public static func arrow(tail: SIMD3<Float>, tip: SIMD3<Float>, normal: SIMD3<Float>) -> ArrowGeometry? {
        let delta = tip - tail
        let length = simd_length(delta)
        guard length > 0.01, length.isFinite, simd_length(normal) > 0.001 else { return nil }
        let forward = delta / length
        let side = simd_cross(simd_normalize(normal), forward)
        guard simd_length(side) > 0.001 else { return nil }
        let headLength = min(length * 0.35, 0.22)
        let halfWidth = headLength * 0.55
        let base = tip - forward * headLength
        let width = simd_normalize(side) * halfWidth
        return ArrowGeometry(tail: tail, tip: tip, left: base + width, right: base - width)
    }
    /// Remove collinear boundary samples; do not turn detected patches into filled room faces.
    /// Tolerance is the maximum distance in metres a point may sit from the line through its neighbours.
    public static func outline(_ points: [Point3], tolerance: Float = 0.025) -> [Point3] {
        var result = points
        var changed = true
        while result.count > 4 && changed {
            changed = false
            for i in result.indices {
                let a = result[(i + result.count - 1) % result.count].vector
                let b = result[i].vector
                let c = result[(i + 1) % result.count].vector
                let edge = c - a
                let length = simd_length(edge)
                if length > 0.001 && simd_length(simd_cross(b - a, edge)) / length < tolerance {
                    result.remove(at: i)
                    changed = true
                    break
                }
            }
        }
        return result
    }
}

import Foundation
import simd

/// A scanned room as 3D geometry, without the camera (T-009): the saved surfaces as filled polygons and the
/// drawings as tubes, all in room coordinates, exactly where AR shows them. Camera-only iPhones have no mesh, so the
/// surfaces are the model.
public struct RoomGeometry: Equatable, Sendable {
    /// Walls and other vertical surfaces.
    public var walls = TriangleMesh()
    /// Floors, tables and other horizontal surfaces.
    public var floors = TriangleMesh()
    /// Ceilings, drawn faint so the room stays visible from above.
    public var ceilings = TriangleMesh()
    /// The outline of every surface, so overlapping surfaces stay readable.
    public var edges = TriangleMesh()
    /// Lines, areas and the frames of images, by colour.
    public var drawings: [DrawingColor: TriangleMesh] = [:]
    /// Photos pinned in the room: where they are and how big.
    public var images: [PlacedImage] = []
    public var bounds: Bounds?

    public struct PlacedImage: Equatable, Sendable {
        public var path: String
        /// Room coordinates of the image centre and orientation; the image faces +z.
        public var pose: Pose
        public var width: Float
        public var height: Float
    }

    public struct Bounds: Equatable, Sendable {
        public var lower: SIMD3<Float>
        public var upper: SIMD3<Float>
        public var center: SIMD3<Float> { (lower + upper) / 2 }
        /// Half the diagonal, at least 0.5 m so a single small drawing is not shown huge.
        public var radius: Float { max(simd_distance(lower, upper) / 2, 0.5) }
        mutating func include(_ point: SIMD3<Float>) {
            lower = simd_min(lower, point)
            upper = simd_max(upper, point)
        }
    }

    public var isEmpty: Bool { bounds == nil }

    static let edgeRadius: Float = 0.006
    static let drawingRadius: Float = 0.008

    public init(surfaces: [SurfacePatch], drawings: [Drawing]) {
        for patch in surfaces {
            guard let fill = Self.fill(patch) else { continue }
            if patch.vertical {
                walls.append(fill)
            } else if patch.isCeiling {
                ceilings.append(fill)
            } else {
                floors.append(fill)
            }
            let normal = patch.pose.matrix.columns.1.xyz
            if let outline = TubeMesh.path(Self.closed(patch.worldVertices), normal: normal, radius: Self.edgeRadius) {
                edges.append(outline)
            }
            for point in patch.worldVertices { include(point) }
        }
        for item in drawings {
            for path in Self.paths(of: item) {
                if let tube = TubeMesh.path(path, normal: item.pose.matrix.columns.2.xyz, radius: Self.drawingRadius) {
                    self.drawings[item.tint, default: TriangleMesh()].append(tube)
                }
                for point in path { include(point) }
            }
            if item.kind == .image, let image = item.image {
                images.append(PlacedImage(path: image.path, pose: item.pose, width: image.width, height: image.height))
            }
        }
    }

    private mutating func include(_ point: SIMD3<Float>) {
        if bounds == nil { bounds = Bounds(lower: point, upper: point) } else { bounds?.include(point) }
    }

    /// The surface polygon as triangles, both sides, so it shows from inside and outside the room. ARKit gives the
    /// boundary in the plane's x/z coordinates; it may be concave.
    static func fill(_ patch: SurfacePatch) -> TriangleMesh? {
        let triangles = triangulate(patch.vertices.map { SIMD2($0.x, $0.z) })
        guard !triangles.isEmpty else { return nil }
        var back: [UInt32] = []
        for i in stride(from: 0, to: triangles.count, by: 3) {
            back += [triangles[i], triangles[i + 2], triangles[i + 1]]
        }
        return TriangleMesh(positions: patch.worldVertices, indices: triangles + back)
    }

    /// Where a drawing runs, in room coordinates. Lines are smoothed like in AR; areas and image frames are
    /// closed. Old `marker` and `text` drawings have no path (T-027).
    static func paths(of item: Drawing) -> [[SIMD3<Float>]] {
        let pose = item.pose.matrix
        func room(_ local: [SIMD3<Float>]) -> [SIMD3<Float>] { local.map { (pose * SIMD4($0, 1)).xyz } }
        switch item.kind {
        case .line:
            return (item.strokes ?? [item.points]).map { room(DrawingGeometry.smoothStroke($0).map(\.vector)) }
                .filter { $0.count >= 2 }
        case .area:
            return item.points.count >= 3 ? [room(closed(item.points.map(\.vector)))] : []
        case .arrow:
            guard let first = item.points.first, let last = item.points.last, item.points.count >= 2 else { return [] }
            return [room([first.vector, last.vector])]
        case .image:
            guard let image = item.image else { return [] }
            let w = image.width / 2
            let h = image.height / 2
            return [room(closed([SIMD3(-w, -h, 0.002), SIMD3(w, -h, 0.002), SIMD3(w, h, 0.002), SIMD3(-w, h, 0.002)]))]
        case .marker, .text:
            return []
        }
    }

    private static func closed(_ points: [SIMD3<Float>]) -> [SIMD3<Float>] {
        guard let first = points.first, points.count >= 3 else { return points }
        return points + [first]
    }

    /// Ear clipping: triangle indices into `polygon`, counter-clockwise. Works for concave polygons; a
    /// self-intersecting or degenerate one returns what could be clipped (possibly nothing).
    public static func triangulate(_ polygon: [SIMD2<Float>]) -> [UInt32] {
        var p = polygon
        if p.count > 3, let first = p.first, let last = p.last, simd_distance(first, last) < 0.0001 { p.removeLast() }
        guard p.count >= 3 else { return [] }
        func cross(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float { a.x * b.y - a.y * b.x }
        let signedArea = p.indices.reduce(Float(0)) { $0 + cross(p[$1], p[($1 + 1) % p.count]) } / 2
        guard abs(signedArea) > 0.000001 else { return [] }
        var remaining = Array(p.indices)
        if signedArea < 0 { remaining.reverse() }
        func inside(_ q: SIMD2<Float>, _ a: SIMD2<Float>, _ b: SIMD2<Float>, _ c: SIMD2<Float>) -> Bool {
            cross(b - a, q - a) >= 0 && cross(c - b, q - b) >= 0 && cross(a - c, q - c) >= 0
        }
        var result: [UInt32] = []
        while remaining.count > 3 {
            let n = remaining.count
            var clipped = false
            for i in 0..<n {
                let a = remaining[(i + n - 1) % n]
                let b = remaining[i]
                let c = remaining[(i + 1) % n]
                guard cross(p[b] - p[a], p[c] - p[b]) > 0.0000001 else { continue }
                let blocked = remaining.contains { v in
                    v != a && v != b && v != c && inside(p[v], p[a], p[b], p[c])
                }
                guard !blocked else { continue }
                result += [UInt32(a), UInt32(b), UInt32(c)]
                remaining.remove(at: i)
                clipped = true
                break
            }
            if !clipped { return result }
        }
        let a = remaining[0]
        let b = remaining[1]
        let c = remaining[2]
        if cross(p[b] - p[a], p[c] - p[b]) > 0.0000001 { result += [UInt32(a), UInt32(b), UInt32(c)] }
        return result
    }
}

/// A camera circling a point: one finger turns, two fingers move, pinching zooms. Pure math, tested without UI.
public struct OrbitCamera: Equatable, Sendable {
    public var target: SIMD3<Float>
    /// Radians around the vertical axis.
    public var yaw: Float
    /// Radians above the horizon, kept short of straight up or down so the view never flips.
    public var pitch: Float
    public var distance: Float
    public let minimumDistance: Float
    public let maximumDistance: Float

    static let pitchLimit: Float = 1.45

    /// Looks at the whole room from above one corner.
    public init(framing bounds: RoomGeometry.Bounds) {
        target = bounds.center
        yaw = .pi / 4
        pitch = 0.6
        distance = bounds.radius * 2.2
        minimumDistance = 0.2
        maximumDistance = max(bounds.radius * 8, 5)
    }

    public var position: SIMD3<Float> {
        target + distance * SIMD3(cos(pitch) * sin(yaw), sin(pitch), cos(pitch) * cos(yaw))
    }

    /// `dx` and `dy` in radians; dragging right turns the room right, dragging down tilts it toward you.
    public mutating func rotate(dx: Float, dy: Float) {
        yaw -= dx
        pitch = min(max(pitch + dy, -Self.pitchLimit), Self.pitchLimit)
    }

    /// `scale` > 1 moves closer, as when spreading two fingers.
    public mutating func zoom(by scale: Float) {
        guard scale.isFinite, scale > 0 else { return }
        distance = min(max(distance / scale, minimumDistance), maximumDistance)
    }

    /// Moves the target in the view plane; `dx` and `dy` are fractions of the view, so the room follows the fingers
    /// at any zoom.
    public mutating func pan(dx: Float, dy: Float) {
        let forward = simd_normalize(target - position)
        let right = simd_normalize(simd_cross(forward, SIMD3(0, 1, 0)))
        let up = simd_cross(right, forward)
        target += distance * (-dx * right + dy * up)
    }
}

import Foundation
import simd

/// A cleaner room for the 3D view and the export, built from the scanned surfaces. Without LiDAR, ARKit finds
/// planes piece by piece and extends their edges by guesswork: walls reach below the floor, one wall is several
/// fragments, the floor is patches at slightly different heights. Here the floor is the lowest large horizontal
/// surface, fragments of one wall become one panel from the floor to the ceiling height, and the floor becomes one
/// surface under the walls. Raised horizontal surfaces (tables, shelves) stay as scanned. The saved scan is not
/// changed; this only shapes what is drawn.
public enum RoomShell {
    /// Horizontal surfaces smaller than this don't decide the floor height (m²).
    static let minimumFloorArea: Float = 0.2
    /// Wall fragments narrower than this are noise (m).
    static let minimumWallWidth: Float = 0.25
    static let ceilingRange: ClosedRange<Float> = 2.2...3.2

    private struct Wall {
        var normal: SIMD3<Float>
        var offset: Float
        var lower: Float
        var upper: Float
        var top: Float
        var bottom: Float
        var width: Float { upper - lower }
        var height: Float { top - bottom }
        var along: SIMD3<Float> { SIMD3(-normal.z, 0, normal.x) }
    }

    /// The cleaned surfaces, or the input unchanged when no floor was found (nothing to stand the walls on).
    public static func clean(_ surfaces: [SurfacePatch]) -> [SurfacePatch] {
        let horizontal = surfaces.filter { !$0.vertical && !$0.isCeiling }
        // The ceiling: a scanned ceiling surface, else where swept walls end together (the wall-ceiling edge).
        let measuredCeiling = ceilingHeight(surfaces) ?? edgeHeight(surfaces, top: true)
        // Without a floor (a bed in the way): where the walls start together, else 2.5 m below the ceiling.
        guard
            let floorY = floorHeight(horizontal) ?? edgeHeight(surfaces, top: false)
                ?? measuredCeiling.map({ $0 - 2.5 })
        else { return surfaces }
        var walls = mergeWalls(surfaces.filter(\.vertical).compactMap(wall))
        walls.removeAll { $0.width < minimumWallWidth }
        let tops = walls.map(\.top).sorted()
        // A measured ceiling is used as is; a guessed one stays within normal room heights.
        let ceiling: Float
        if let measuredCeiling, measuredCeiling - floorY >= 1.5 {
            ceiling = measuredCeiling
        } else {
            let observedTop = tops.isEmpty ? floorY + 2.5 : tops[min(tops.count - 1, tops.count * 9 / 10)]
            ceiling = floorY + min(max(observedTop - floorY, ceilingRange.lowerBound), ceilingRange.upperBound)
        }

        var result: [SurfacePatch] = []
        var footprint: [SIMD2<Float>] = []
        for patch in horizontal where abs(level(of: patch) - floorY) < 0.15 {
            footprint += patch.worldVertices.map { SIMD2($0.x, $0.z) }
        }
        for wall in walls {
            let base = wall.normal * wall.offset
            let start = base + wall.along * wall.lower
            let end = base + wall.along * wall.upper
            footprint += [SIMD2(start.x, start.z), SIMD2(end.x, end.z)]
            let corners = [
                SIMD3(start.x, floorY, start.z), SIMD3(end.x, floorY, end.z), SIMD3(end.x, ceiling, end.z),
                SIMD3(start.x, ceiling, start.z),
            ]
            let rotation = simd_float4x4(
                columns: (
                    SIMD4(wall.along, 0), SIMD4(wall.normal, 0), SIMD4(simd_cross(wall.along, wall.normal), 0),
                    SIMD4(corners[0], 1)
                ))
            if let patch = patch(corners, pose: rotation, vertical: true) { result.append(patch) }
        }
        let hull = convexHull(footprint)
        if hull.count >= 3 {
            var pose = matrix_identity_float4x4
            pose.columns.3 = SIMD4(0, floorY, 0, 1)
            if let floor = patch(hull.map { SIMD3($0.x, floorY, $0.y) }, pose: pose, vertical: false) {
                result.insert(floor, at: 0)
            }
            // The ceiling over the same outline, when its height is known.
            if measuredCeiling != nil {
                pose.columns.3 = SIMD4(0, ceiling, 0, 1)
                if var top = patch(hull.map { SIMD3($0.x, ceiling, $0.y) }, pose: pose, vertical: false) {
                    top.ceiling = true
                    result.append(top)
                }
            }
        }
        // Tables, beds and shelves: raised, below the ceiling.
        result += horizontal.filter {
            let y = level(of: $0)
            return y > floorY + 0.15 && y < ceiling - 0.1
        }
        return result
    }

    /// A wall on the floor plan, fragments merged: its ends (x, z), and how low and high it has been seen.
    public struct WallSegment: Equatable, Sendable {
        public var start: SIMD2<Float>
        public var end: SIMD2<Float>
        public var bottom: Float
        public var top: Float
        public var width: Float { simd_distance(start, end) }
        public var height: Float { top - bottom }
        public var middle: SIMD3<Float> { SIMD3((start.x + end.x) / 2, (bottom + top) / 2, (start.y + end.y) / 2) }
    }
    public static func wallSegments(_ surfaces: [SurfacePatch]) -> [WallSegment] {
        mergeWalls(surfaces.filter(\.vertical).compactMap(wall)).map { wall in
            let base = wall.normal * wall.offset
            let a = base + wall.along * wall.lower
            let b = base + wall.along * wall.upper
            return WallSegment(start: SIMD2(a.x, a.z), end: SIMD2(b.x, b.z), bottom: wall.bottom, top: wall.top)
        }
    }
    /// Where swept walls end together: their tops (`top`) or bottoms, when at least two walls seen 1.2 m high or
    /// more agree within 15 cm. One wall alone isn't trusted: without LiDAR, ARKit can overshoot a plane's edge.
    public static func edgeHeight(_ surfaces: [SurfacePatch], top: Bool) -> Float? {
        let edges = wallSegments(surfaces).filter { $0.height >= 1.2 && $0.width >= 0.4 }
            .map { top ? $0.top : $0.bottom }.sorted()
        guard edges.count >= 2 else { return nil }
        let median = edges[edges.count / 2]
        let agreeing = edges.filter { abs($0 - median) <= 0.15 }
        guard agreeing.count >= 2 else { return nil }
        return agreeing.reduce(0, +) / Float(agreeing.count)
    }
    /// The height of the ceiling: the largest ceiling surface's level, nil when none was seen.
    public static func ceilingHeight(_ surfaces: [SurfacePatch]) -> Float? {
        surfaces.filter(\.isCeiling).max { area($0) < area($1) }.map(level(of:))
    }
    /// The area of ceiling surfaces, in m².
    public static func ceilingArea(_ surfaces: [SurfacePatch]) -> Float {
        surfaces.filter(\.isCeiling).map(area).reduce(0, +)
    }
    /// The area of horizontal surfaces at floor height (within 15 cm of `floorHeight`), in m².
    public static func floorArea(_ surfaces: [SurfacePatch]) -> Float {
        let horizontal = surfaces.filter { !$0.vertical && !$0.isCeiling }
        guard let floorY = floorHeight(horizontal) else { return 0 }
        return horizontal.filter { abs(level(of: $0) - floorY) < 0.15 }.map(area).reduce(0, +)
    }

    /// The lowest horizontal surface with enough area; the lowest of all when none is large enough.
    static func floorHeight(_ horizontal: [SurfacePatch]) -> Float? {
        let large = horizontal.filter { area($0) >= minimumFloorArea }
        return (large.isEmpty ? horizontal : large).map(level(of:)).min()
    }

    static func level(of patch: SurfacePatch) -> Float {
        let points = patch.worldVertices
        return points.map(\.y).reduce(0, +) / Float(max(points.count, 1))
    }

    static func area(_ patch: SurfacePatch) -> Float {
        let p = patch.vertices
        guard p.count >= 3 else { return 0 }
        var sum: Float = 0
        for i in p.indices {
            let a = p[i]
            let b = p[(i + 1) % p.count]
            sum += a.x * b.z - b.x * a.z
        }
        return abs(sum) / 2
    }

    /// A vertical surface as a line on the floor plan: its horizontal normal (one canonical sign per wall line),
    /// its distance from the origin along it, and its extent along the wall.
    private static func wall(_ patch: SurfacePatch) -> Wall? {
        var normal = patch.pose.matrix.columns.1.xyz
        normal.y = 0
        guard simd_length(normal) > 0.5 else { return nil }
        normal = simd_normalize(normal)
        if normal.x < -0.0001 || (abs(normal.x) <= 0.0001 && normal.z < 0) { normal = -normal }
        let along = SIMD3(-normal.z, 0, normal.x)
        let points = patch.worldVertices
        guard let first = points.first else { return nil }
        var lower = simd_dot(first, along)
        var upper = lower
        var offset: Float = 0
        var top = first.y
        var bottom = first.y
        for point in points {
            let t = simd_dot(point, along)
            lower = min(lower, t)
            upper = max(upper, t)
            offset += simd_dot(point, normal)
            top = max(top, point.y)
            bottom = min(bottom, point.y)
        }
        return Wall(
            normal: normal, offset: offset / Float(points.count), lower: lower, upper: upper, top: top, bottom: bottom)
    }

    /// Joins fragments of one wall: about the same direction (within 12°) and plane (within 15 cm), touching or
    /// at most 30 cm apart along the wall.
    private static func mergeWalls(_ input: [Wall]) -> [Wall] {
        var walls = Array(input.prefix(64))
        var merged = true
        while merged {
            merged = false
            search: for i in walls.indices {
                for j in walls.indices where j > i {
                    let a = walls[i]
                    let b = walls[j]
                    guard simd_dot(a.normal, b.normal) > cos(Float.pi / 15), abs(a.offset - b.offset) < 0.15
                    else { continue }
                    // Positions along `a`'s direction, so both intervals are on the same axis.
                    let bLower = min(simd_dot(b.along * b.lower, a.along), simd_dot(b.along * b.upper, a.along))
                    let bUpper = max(simd_dot(b.along * b.lower, a.along), simd_dot(b.along * b.upper, a.along))
                    guard bLower <= a.upper + 0.3, a.lower <= bUpper + 0.3 else { continue }
                    let total = max(a.width + b.width, 0.0001)
                    walls[i] = Wall(
                        normal: a.normal, offset: (a.offset * a.width + b.offset * b.width) / total,
                        lower: min(a.lower, bLower), upper: max(a.upper, bUpper), top: max(a.top, b.top),
                        bottom: min(a.bottom, b.bottom))
                    walls.remove(at: j)
                    merged = true
                    break search
                }
            }
        }
        return walls
    }

    /// A patch whose vertices are `corners` (room coordinates) expressed in `pose`.
    private static func patch(_ corners: [SIMD3<Float>], pose matrix: simd_float4x4, vertical: Bool) -> SurfacePatch? {
        guard let pose = try? Pose(matrix) else { return nil }
        let inverse = simd_inverse(matrix)
        let local = corners.map { Point3((inverse * SIMD4($0, 1)).xyz) }
        return SurfacePatch(id: UUID(), pose: pose, vertices: local, vertical: vertical)
    }

    /// Andrew's monotone chain, counter-clockwise.
    static func convexHull(_ points: [SIMD2<Float>]) -> [SIMD2<Float>] {
        let sorted = points.sorted { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }
        guard sorted.count >= 3 else { return sorted }
        func cross(_ o: SIMD2<Float>, _ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float {
            (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x)
        }
        var lower: [SIMD2<Float>] = []
        for p in sorted {
            while lower.count >= 2 && cross(lower[lower.count - 2], lower[lower.count - 1], p) <= 0 {
                lower.removeLast()
            }
            lower.append(p)
        }
        var upper: [SIMD2<Float>] = []
        for p in sorted.reversed() {
            while upper.count >= 2 && cross(upper[upper.count - 2], upper[upper.count - 1], p) <= 0 {
                upper.removeLast()
            }
            upper.append(p)
        }
        return Array(lower.dropLast() + upper.dropLast())
    }
}

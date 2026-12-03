import Foundation
import simd

/// Triangles ready for a RealityKit `MeshDescriptor`. Pure data, so the builders run and are tested without ARKit.
public struct TriangleMesh: Equatable, Sendable {
    public var positions: [SIMD3<Float>] = []
    public var indices: [UInt32] = []
    public init(positions: [SIMD3<Float>] = [], indices: [UInt32] = []) {
        self.positions = positions
        self.indices = indices
    }
    public var isEmpty: Bool { indices.isEmpty }
    /// Appends `other`, shifting its indices, so many small meshes become one draw call.
    public mutating func append(_ other: TriangleMesh) {
        let offset = UInt32(positions.count)
        positions += other.positions
        indices += other.indices.map { $0 + offset }
    }
}

/// Tubes along drawn paths, shared by the AR screen and the 3D view.
public enum TubeMesh {
    /// A freehand stroke: smoothed, then swept as a tube (8 sides, 3.5 mm radius by default). The side vector is
    /// the drawing normal crossed with the tangent, so the tube lies flat on its surface; a fallback axis avoids
    /// degenerate cross products.
    public static func stroke(
        _ controls: [Point3], normal: SIMD3<Float>, radius: Float = 0.0035, sides: Int = 8
    ) -> TriangleMesh? {
        path(DrawingGeometry.smoothStroke(controls).map(\.vector), normal: normal, radius: radius, sides: sides)
    }

    /// A tube through `p` in order, closed at both ends. Nil for fewer than two points or a zero-length path.
    public static func path(
        _ p: [SIMD3<Float>], normal: SIMD3<Float>, radius: Float = 0.0035, sides: Int = 8
    ) -> TriangleMesh? {
        guard p.count >= 2, sides >= 3 else { return nil }
        var vertices: [SIMD3<Float>] = []
        var indices: [UInt32] = []
        for i in p.indices {
            var tangent = p[min(i + 1, p.count - 1)] - p[max(i - 1, 0)]
            if simd_length(tangent) < 0.00001 { tangent = i > 0 ? p[i] - p[i - 1] : p[1] - p[0] }
            guard simd_length(tangent) > 0.00001 else { return nil }
            tangent = simd_normalize(tangent)
            var side = simd_cross(normal, tangent)
            if simd_length(side) < 0.001 {
                side = simd_cross(abs(tangent.x) < 0.9 ? SIMD3(1, 0, 0) : SIMD3(0, 1, 0), tangent)
            }
            side = simd_normalize(side)
            let up = simd_normalize(simd_cross(tangent, side))
            for j in 0..<sides {
                let a = Float(j) * 2 * Float.pi / Float(sides)
                vertices.append(p[i] + radius * (cos(a) * side + sin(a) * up))
            }
        }
        for i in 0..<(p.count - 1) {
            for j in 0..<sides {
                let a = UInt32(i * sides + j)
                let b = UInt32(i * sides + (j + 1) % sides)
                let c = a + UInt32(sides)
                let d = b + UInt32(sides)
                indices += [a, b, c, b, d, c]
            }
        }
        let start = UInt32(vertices.count)
        vertices.append(p[0])
        let end = UInt32(vertices.count)
        vertices.append(p[p.count - 1])
        for j in 0..<sides {
            indices += [
                start, UInt32((j + 1) % sides), UInt32(j), end, UInt32((p.count - 1) * sides + j),
                UInt32((p.count - 1) * sides + (j + 1) % sides),
            ]
        }
        return TriangleMesh(positions: vertices, indices: indices)
    }
}

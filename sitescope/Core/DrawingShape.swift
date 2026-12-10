import Foundation
import simd

/// The basic shapes drawn on a surface. Saved as a closed area outline, so the saved format is the one areas had.
public enum DrawingShape: String, CaseIterable, Identifiable, Sendable {
    case rectangle, circle, triangle
    public var id: String { rawValue }

    /// Corners on the drawing plane (x right, y up on a wall) for a drag from `start` to `end`: a rectangle and a
    /// triangle span the drag as a box whose edges run along the plane's axes, so they stay level; a circle is
    /// centred on `start` with the drag as its radius. Nil when the drag is shorter than `minimumSize`.
    public func outline(from start: SIMD2<Float>, to end: SIMD2<Float>, minimumSize: Float = 0.02)
        -> [SIMD2<Float>]?
    {
        let lower = simd_min(start, end)
        let upper = simd_max(start, end)
        switch self {
        case .rectangle:
            guard upper.x - lower.x >= minimumSize, upper.y - lower.y >= minimumSize else { return nil }
            return [lower, SIMD2(upper.x, lower.y), upper, SIMD2(lower.x, upper.y)]
        case .triangle:
            guard upper.x - lower.x >= minimumSize, upper.y - lower.y >= minimumSize else { return nil }
            // Flat side down, point up.
            return [lower, SIMD2(upper.x, lower.y), SIMD2((lower.x + upper.x) / 2, upper.y)]
        case .circle:
            let radius = simd_distance(start, end)
            guard radius >= minimumSize / 2 else { return nil }
            let segments = 48
            return (0..<segments).map { i in
                let angle = Float(i) / Float(segments) * 2 * .pi
                return start + radius * SIMD2(cos(angle), sin(angle))
            }
        }
    }

}

import Foundation
import simd

/// Each touch-down owns a separate path. Touch-up can never join it to the next path.
public struct FreehandDraft: Sendable {
    public private(set) var strokes: [[Point3]] = []
    public private(set) var isDrawing = false
    public init() {}
    public var points: [Point3] { strokes.flatMap { $0 } }
    /// The 32-stroke and 2048-point caps match the limits `Drawing.validate` enforces on saved strokes.
    public mutating func begin() {
        end()
        guard strokes.count < 32, points.count < 2048 else { return }
        strokes.append([])
        isDrawing = true
    }
    /// Samples closer than 3 mm to the previous point are dropped, so a hand that barely moves does not
    /// add thousands of near-duplicate points.
    public mutating func append(_ point: Point3) {
        guard isDrawing, let last = strokes.indices.last, points.count < 2048 else { return }
        if let previous = strokes[last].last, simd_distance(previous.vector, point.vector) < 0.003 { return }
        // A stroke holds 256 points, about four seconds. A longer one goes on where it stopped.
        if strokes[last].count >= 256, strokes.count < 32, let end = strokes[last].last {
            strokes.append([end, point])
        } else if strokes[last].count < 256 {
            strokes[last].append(point)
        }
    }
    /// A single touch point cannot form a line, so an unfinished one-point stroke is discarded on touch-up.
    public mutating func end() {
        guard isDrawing else { return }
        isDrawing = false
        if let last = strokes.last, last.count < 2 { strokes.removeLast() }
    }
    public mutating func undo() {
        end()
        if !strokes.isEmpty { strokes.removeLast() }
    }
    public mutating func clear() { self = FreehandDraft() }
}

extension DrawingGeometry {
    /// Corner cutting stays in the captured plane and its convex hull; endpoints remain fixed.
    /// Duplicate points are dropped first, and passes are capped at 3 because each pass roughly doubles the count.
    public static func smoothStroke(_ input: [Point3], passes: Int = 2) -> [Point3] {
        var p: [SIMD3<Float>] = []
        for point in input where p.last.map({ simd_distance($0, point.vector) > 0.0001 }) ?? true {
            p.append(point.vector)
        }
        guard p.count >= 2 else { return p.map(Point3.init) }
        for _ in 0..<max(0, min(passes, 3)) {
            var next = [p[0]]
            for (a, b) in zip(p, p.dropFirst()) {
                next.append(a * 0.75 + b * 0.25)
                next.append(a * 0.25 + b * 0.75)
            }
            next.append(p[p.count - 1])
            p = next
        }
        return p.map(Point3.init)
    }
}

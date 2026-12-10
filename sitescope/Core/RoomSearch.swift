import Foundation
import simd

/// Where the search for a scanned room stands, for the guide on screen. ARKit doesn't say which way to look, so the
/// guide leads once around, like a scan does: each of the four directions, held for a moment. When a round is done
/// and the room isn't found, it starts over from another spot.
public struct RoomSearch: Equatable, Sendable {
    /// How long a direction is looked at before the next one, in seconds. Shorter than in a scan: ARKit compares
    /// what it sees at once.
    static let dwell: TimeInterval = 0.75

    /// The directions looked at in this round.
    public private(set) var coverage = ScanCoverage(dwell: dwell)
    /// Rounds looked all the way around without finding the room.
    public private(set) var rounds = 0
    /// How much trackable detail the camera sees, 0 to 4 (`ScanProgress.detailLevel`).
    public var detailLevel = 0
    public var cameraYaw: Float = 0
    /// ARKit recognized the room; it only has to stay that way for a moment.
    public var found = false
    /// Seconds of steady tracking, up to the two that recognition needs.
    public var stableSeconds: Double = 0

    public init() {}

    /// The camera at `time`. Directions without detail don't count: ARKit can't recognize anything there.
    public mutating func look(
        position: SIMD3<Float>, forward: SIMD3<Float>, at time: TimeInterval
    ) {
        coverage.observe(position: position, forward: forward, reliable: detailLevel > 0, at: time)
        guard coverage.headings.count >= 4 else { return }
        rounds += 1
        coverage = ScanCoverage(dwell: Self.dwell)
    }

    /// The way to turn for the next direction (radians, positive = left); nil once the room is found.
    public var turn: Float? { found ? nil : coverage.turnToMissingDirection(fromYaw: cameraYaw) }

    /// 0 to 1: looking around fills three quarters, holding still the rest.
    public var progress: Double {
        if found { return 0.75 + 0.25 * min(1, stableSeconds / 2) }
        let pending =
            coverage.directionProgress.enumerated().filter { !coverage.headings.contains($0.offset) }
            .map(\.element).max() ?? 0
        return 0.75 * min(1, (Double(coverage.headings.count) + pending) / 4)
    }
}

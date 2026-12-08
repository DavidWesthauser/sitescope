import SwiftUI

/// Where to turn next while scanning: one arrow that points toward the nearest direction not recorded yet, seen
/// from where the iPhone points now, with a short word. A check mark once all four directions are recorded.
struct ScanDirectionCompass: View {
    let coverage: ScanCoverage
    /// `atan2(forward.x, forward.z)` of the camera, as in `ScanCoverage`.
    let yaw: Float
    @ScaledMetric(relativeTo: .title) private var size: CGFloat = 34

    private var turn: Float? { coverage.turnToMissingDirection(fromYaw: yaw) }

    var body: some View {
        HStack(spacing: 10) {
            if let turn {
                // Up is straight ahead; a turn to the left (positive) tilts the arrow to the left.
                Image(systemName: abs(turn) < Self.holdAngle ? "checkmark.circle.fill" : "arrow.up.circle.fill")
                    .font(.system(size: size))
                    .rotationEffect(abs(turn) < Self.holdAngle ? .zero : .radians(Double(-turn)))
                    .animation(.easeOut(duration: 0.2), value: turn)
                    .foregroundStyle(abs(turn) < Self.holdAngle ? Color.mint : Color.white)
                Text(Self.hint(for: turn)).font(.headline)
            } else {
                Image(systemName: "checkmark.circle.fill").font(.system(size: size)).foregroundStyle(.mint)
                Text("All directions recorded").font(.headline)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule())
        .accessibilityElement(children: .combine)
    }

    /// Within this angle of a missing direction, holding still records it.
    static let holdAngle: Float = .pi / 6

    static func hint(for turn: Float) -> LocalizedStringKey {
        let degrees = abs(turn) * 180 / .pi
        if degrees < 30 { return "Hold here" }
        if degrees > 135 { return "Turn around" }
        return turn > 0 ? "Turn left" : "Turn right"
    }
}

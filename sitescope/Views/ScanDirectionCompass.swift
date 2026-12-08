import SwiftUI

/// Which of the four viewing directions of a scan are still missing, seen from where the iPhone points now: the
/// top of the ring is straight ahead, recorded directions are filled, and an arrow says which way to turn next.
struct ScanDirectionCompass: View {
    let coverage: ScanCoverage
    /// `atan2(forward.x, forward.z)` of the camera, as in `ScanCoverage`.
    let yaw: Float
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 64

    private var turn: Float? { coverage.turnToMissingDirection(fromYaw: yaw) }

    var body: some View {
        HStack(spacing: 12) {
            Canvas { context, canvas in
                let centre = CGPoint(x: canvas.width / 2, y: canvas.height / 2)
                let radius = min(canvas.width, canvas.height) / 2 - 5
                let progress = coverage.directionProgress
                for heading in 0..<4 {
                    // Each direction is a 90-degree sector; a small gap keeps the four apart.
                    let start = Float(heading) * .pi / 2 - .pi + 0.08
                    let end = start + .pi / 2 - 0.16
                    let ring = arc(centre: centre, radius: radius, from: start, to: end)
                    context.stroke(
                        ring, with: .color(.white.opacity(0.28)), style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    let filled = Float(progress[heading])
                    if filled > 0 {
                        let part = arc(centre: centre, radius: radius, from: start, to: start + (end - start) * filled)
                        context.stroke(part, with: .color(.mint), style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    }
                }
                // Where the iPhone points: always the top.
                var marker = Path()
                marker.move(to: CGPoint(x: centre.x, y: centre.y - radius + 9))
                marker.addLine(to: CGPoint(x: centre.x - 6, y: centre.y - 2))
                marker.addLine(to: CGPoint(x: centre.x + 6, y: centre.y - 2))
                marker.closeSubpath()
                context.fill(marker, with: .color(.white))
            }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
            if let turn {
                Label(Self.hint(for: turn), systemImage: Self.symbol(for: turn))
                    .font(.subheadline.weight(.semibold))
                    .labelStyle(.titleAndIcon)
            } else {
                Label("All directions recorded", systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.semibold))
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText)
    }

    /// A ring segment for directions given as yaw. On screen the current yaw is up and turning left (positive yaw)
    /// is to the left, so a direction at relative angle `d` sits at screen angle `-π/2 - d` (y points down).
    private func arc(centre: CGPoint, radius: CGFloat, from start: Float, to end: Float) -> Path {
        var path = Path()
        let steps = 16
        for step in 0...steps {
            let direction = start + (end - start) * Float(step) / Float(steps)
            let angle = -Double.pi / 2 - Double(direction - yaw)
            let point = CGPoint(x: centre.x + radius * cos(angle), y: centre.y + radius * sin(angle))
            if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }

    private var accessibilityText: Text {
        let recorded = coverage.headings.count
        guard let turn else { return Text("All four directions recorded") }
        return Text("\(recorded) of 4 directions recorded. \(Text(Self.hint(for: turn))).")
    }
    static func hint(for turn: Float) -> LocalizedStringKey {
        let degrees = abs(turn) * 180 / .pi
        if degrees < 30 { return "Hold here" }
        if degrees > 135 { return "Turn around" }
        return turn > 0 ? "Turn left" : "Turn right"
    }
    static func symbol(for turn: Float) -> String {
        let degrees = abs(turn) * 180 / .pi
        if degrees < 30 { return "pause.circle" }
        if degrees > 135 { return "arrow.uturn.backward" }
        return turn > 0 ? "arrow.turn.up.left" : "arrow.turn.up.right"
    }
}

import SwiftUI

/// The scanning guide: a large arrow in the middle of the screen that shows where to go next, and a card at the
/// bottom with the current step, how to do it, and the five steps of a complete scan. Everything comes from
/// `ScanProgress.nextStep`, so there is always exactly one thing to do.
struct ScanCoachView: View {
    let progress: ScanProgress
    let trackingIssue: TrackingIssue
    let ready: Bool
    let showOptions: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Spacer(minLength: 0)
            ScanGuideArrow(
                step: step, coverage: progress.coverage, yaw: progress.cameraYaw, targetTurn: progress.targetTurn)
            Spacer(minLength: 0)
            card
        }
    }

    /// Tracking problems come first: nothing else works until they are solved.
    private var step: Step {
        if !ready { return .starting }
        if trackingIssue == .unavailable { return .unavailable }
        if trackingIssue != .none { return .tracking(trackingIssue) }
        return .scan(progress.nextStep)
    }

    enum Step: Equatable {
        case starting, unavailable
        case tracking(TrackingIssue)
        case scan(ScanStep)
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(title).font(.title3.weight(.bold))
                        .accessibilityIdentifier("scan.instruction")
                    Text(detail).font(.subheadline).foregroundStyle(.white.opacity(0.85))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Button(action: showOptions) {
                    Image(systemName: "ellipsis").font(.body.weight(.semibold)).frame(width: 44, height: 44)
                        .background(.white.opacity(0.15), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Scan options and progress")
            }
            if case .scan(let next) = step, let value = progress.stepProgress, let label = progressLabel(next) {
                // The guide stays on one subject; the bar shows when it is captured well enough to move on.
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(label)
                        Spacer()
                        Text(value, format: .percent.precision(.fractionLength(0))).monospacedDigit()
                    }
                    .font(.caption.weight(.semibold))
                    ProgressView(value: value).tint(.mint)
                        .animation(.easeOut(duration: 0.3), value: value)
                }
                .accessibilityElement(children: .combine)
            }
            ScanStepsBar(progress: progress)
        }
        .padding(16)
        .frame(maxWidth: 520)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .environment(\.colorScheme, .dark)
        .animation(.easeInOut(duration: 0.25), value: step)
    }

    private func progressLabel(_ next: ScanStep) -> LocalizedStringKey? {
        switch next {
        case .floor: return "Floor or ceiling – stay until full"
        case .walls: return "Walls around the room"
        case .directions: return "This direction – hold until full"
        default: return nil
        }
    }

    private var title: LocalizedStringKey {
        switch step {
        case .starting: return "Starting camera"
        case .unavailable: return "AR unavailable"
        case .tracking(let issue): return LocalizedStringKey(issue.title)
        case .scan(let next):
            switch next {
            case .startMoving: return "Move to begin"
            case .findDetail: return "Point at a detailed corner"
            case .floor: return "Scan the floor or the ceiling"
            case .walls:
                return progress.checklist.target?.kind == .sweepUp ? "Sweep this wall up" : "Find the next wall"
            case .positions(let visited): return "Change your spot · \(visited) of 3"
            case .directions: return "Look all around · \(progress.coverage.headings.count) of 4"
            case .mapping: return "Connect the room"
            case .holdStill: return "Hold still"
            case .ready: return "Room captured"
            }
        }
    }

    private var detail: LocalizedStringKey {
        switch step {
        case .starting: return "The camera is starting. Hold the iPhone upright."
        case .unavailable: return "This iPhone can’t scan right now. Close and reopen the room."
        case .tracking(let issue): return LocalizedStringKey(issue.instruction)
        case .scan(let next):
            switch next {
            case .startMoving: return "Hold the iPhone upright and move it slowly sideways for a moment."
            case .findDetail:
                return
                    "To finish, point at a corner with things in it – furniture, a door frame, a picture. Recognizing the room later starts from views like this."
            case .floor:
                return
                    "Where the floor is free, tilt down a metre ahead and sweep slowly left and right until it turns blue. If a bed or furniture is in the way, point up at the ceiling instead until it turns purple."
            case .walls:
                return progress.checklist.target?.kind == .sweepUp
                    ? "Turn to the orange marker. Only a strip of this wall was seen: sweep slowly over its whole height, from the floor up or from the ceiling down, until it turns green."
                    : "Turn to the orange marker: there is no wall there yet. Sweep slowly over its height, up into the edge with the ceiling – that edge also gives the ceiling height – and into the corners. Edges, sockets and pictures make a plain wall findable."
            case .positions:
                return
                    "Walk at least half a metre, for example to another corner of the room, and stop there for a moment."
            case .directions:
                return
                    "Turn the way the arrow points until it points straight up, then hold still for a second. Orange markers in the room show the missing directions."
            case .mapping:
                return "Slowly look back at a corner you scanned at the start. The iPhone joins all views into one map."
            case .holdStill: return "Keep the iPhone still for two seconds."
            case .ready: return "Everything needed is captured. Tap Finish to save the scan."
            }
        }
    }
}

/// The big arrow in the middle: turns toward the missing direction, points down to the floor, up and down along a
/// wall, or shows walking. A check mark when the scan is complete or holding still is what's needed.
private struct ScanGuideArrow: View {
    let step: ScanCoachView.Step
    let coverage: ScanCoverage
    let yaw: Float
    /// The turn toward what the walls still lack (`ScanChecklist.target`).
    let targetTurn: Float?
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 76

    var body: some View {
        VStack(spacing: 8) {
            symbol
                .font(.system(size: size, weight: .bold))
                .foregroundStyle(color)
                .shadow(color: .black.opacity(0.5), radius: 6)
            if let caption {
                Text(caption).font(.headline).shadow(color: .black.opacity(0.7), radius: 3)
            }
        }
        .accessibilityHidden(true)
    }

    private var turn: Float? {
        switch step {
        case .scan(.directions): return coverage.turnToMissingDirection(fromYaw: yaw)
        case .scan(.walls): return targetTurn
        default: return nil
        }
    }

    @ViewBuilder private var symbol: some View {
        switch step {
        case .scan(.directions), .scan(.walls):
            if let turn, abs(turn) > ScanGuideArrow.holdAngle {
                // Up is straight ahead; a left turn (positive) tilts the arrow left.
                Image(systemName: "arrow.up.circle.fill")
                    .rotationEffect(.radians(Double(-turn)))
                    .animation(.easeOut(duration: 0.2), value: turn)
            } else if case .scan(.walls) = step {
                Image(systemName: "arrow.up.and.down.circle.fill").symbolEffect(.pulse)
            } else {
                Image(systemName: "checkmark.circle.fill").symbolEffect(.pulse)
            }
        case .scan(.floor): Image(systemName: "arrow.up.and.down.circle.fill").symbolEffect(.pulse)
        case .scan(.positions): Image(systemName: "figure.walk.circle.fill").symbolEffect(.pulse)
        case .scan(.findDetail): Image(systemName: "viewfinder.circle.fill").symbolEffect(.pulse)
        case .scan(.mapping): Image(systemName: "arrow.uturn.backward.circle.fill").symbolEffect(.pulse)
        case .scan(.ready): Image(systemName: "checkmark.circle.fill")
        case .scan(.holdStill), .scan(.startMoving): Image(systemName: "hand.raised.circle.fill")
        case .tracking(.excessiveMotion): Image(systemName: "tortoise.circle.fill")
        case .tracking, .starting, .unavailable: Image(systemName: "exclamationmark.circle.fill")
        }
    }

    private var caption: LocalizedStringKey? {
        switch step {
        case .scan(.directions), .scan(.walls):
            guard let turn else { return nil }
            let degrees = Int((abs(turn) * 180 / .pi / 5).rounded() * 5)
            if abs(turn) <= ScanGuideArrow.holdAngle {
                if case .scan(.walls) = step { return "Over the whole height" }
                return "Hold still here"
            }
            if degrees > 135 { return "Turn around" }
            return turn > 0 ? "Turn left · \(degrees)°" : "Turn right · \(degrees)°"
        case .scan(.floor): return "Floor or ceiling"
        default: return nil
        }
    }

    private var color: Color {
        switch step {
        case .scan(.ready): return .mint
        case .scan(.directions): return turn.map { abs($0) <= ScanGuideArrow.holdAngle } == true ? .mint : .white
        case .tracking, .unavailable: return .orange
        default: return .white
        }
    }

    /// Within this angle of a missing direction, holding still records it.
    static let holdAngle: Float = .pi / 6
}

/// The five things a complete scan needs, as icons that fill in: done in mint, the current one ringed.
private struct ScanStepsBar: View {
    let progress: ScanProgress

    private struct Item {
        let title: LocalizedStringKey
        let symbol: String
        let done: Bool
    }

    private var items: [Item] {
        let list = progress.checklist
        let coverage = progress.coverage
        return [
            Item(title: "Floor/Ceiling", symbol: "square.split.1x2", done: list.floor),
            Item(
                title: "Walls \(Int(min(1, list.wallCoverage / ScanChecklist.requiredWallCoverage) * 100))%",
                symbol: "rectangle.portrait", done: list.wallsComplete),
            Item(
                title: "Spots \(min(coverage.positions.count, 3))/3", symbol: "figure.walk",
                done: coverage.positions.count >= 3),
            Item(
                title: "Views \(coverage.headings.count)/4", symbol: "arrow.triangle.2.circlepath",
                done: coverage.headings.count >= 4),
            Item(title: "Map", symbol: "map", done: progress.mapComplete),
        ]
    }

    var body: some View {
        let items = items
        let current = items.firstIndex { !$0.done }
        HStack(alignment: .top, spacing: 4) {
            ForEach(items.indices, id: \.self) { index in
                let item = items[index]
                VStack(spacing: 5) {
                    Image(systemName: item.done ? "checkmark" : item.symbol)
                        .font(.footnote.weight(.bold))
                        .frame(width: 34, height: 34)
                        .foregroundStyle(item.done ? Color.black : .white)
                        .background(
                            item.done ? AnyShapeStyle(Color.mint) : AnyShapeStyle(.white.opacity(0.12)), in: Circle()
                        )
                        .overlay {
                            if index == current { Circle().strokeBorder(.white, lineWidth: 2) }
                        }
                    Text(item.title).font(.caption2.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7)
                        .foregroundStyle(item.done || index == current ? .white : .white.opacity(0.6))
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
                .accessibilityValue(item.done ? Text("Done") : Text("Missing"))
            }
        }
    }
}

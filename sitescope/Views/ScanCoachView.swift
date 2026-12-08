import SwiftUI

/// The scanning guide. The user goes through the steps (`ScanStage`) in order and moves on with Next, also before
/// a step's check is met (a window can't be scanned); the app never jumps ahead. A large arrow in the middle shows
/// where to go for the current step, and the card at the bottom says what to do, how far the step is and lets the
/// user go on, go back or, at the end, finish.
struct ScanCoachView: View {
    let progress: ScanProgress
    @Binding var stage: ScanStage
    let trackingIssue: TrackingIssue
    let ready: Bool
    let saving: Bool
    let finish: () -> Void
    let showOptions: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Spacer(minLength: 0)
            ScanGuideArrow(
                stage: stage, done: progress.isDone(stage), problem: problem, coverage: progress.coverage,
                yaw: progress.cameraYaw, targetTurn: progress.targetTurn)
            Spacer(minLength: 0)
            card
        }
    }

    /// Tracking problems come first: nothing is captured until they are solved.
    private var problem: TrackingIssue? {
        if !ready { return .initializing }
        return trackingIssue == .none ? nil : trackingIssue
    }

    private var card: some View {
        let done = progress.isDone(stage)
        let value = progress.progress(of: stage)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(title).font(.title3.weight(.bold)).accessibilityIdentifier("scan.instruction")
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
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(done ? "Looks good" : "Keep going")
                    Spacer()
                    Text(value, format: .percent.precision(.fractionLength(0))).monospacedDigit()
                }
                .font(.caption.weight(.semibold))
                ProgressView(value: value).tint(done ? .mint : .white)
                    .animation(.easeOut(duration: 0.3), value: value)
            }
            .accessibilityElement(children: .combine)
            buttons(done: done)
            ScanStepsBar(progress: progress, stage: $stage)
        }
        .padding(16)
        .frame(maxWidth: 520)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .environment(\.colorScheme, .dark)
        .animation(.easeInOut(duration: 0.25), value: stage)
    }

    /// Back, and Next (or Finish on the last step). Next is green once the step's check is met, and still there
    /// when it isn't.
    private func buttons(done: Bool) -> some View {
        HStack(spacing: 10) {
            if let previous = stage.previous {
                Button {
                    stage = previous
                } label: {
                    Text("Back").font(.body.weight(.semibold)).padding(.horizontal, 18).frame(minHeight: 44)
                        .background(.white.opacity(0.15), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("scan.back")
            }
            Spacer(minLength: 0)
            if let next = stage.next {
                Button {
                    stage = next
                } label: {
                    Text(done ? "Next" : "Next Anyway").font(.body.weight(.semibold)).padding(.horizontal, 22)
                        .frame(minHeight: 44)
                        .foregroundStyle(done ? Color.black : .white)
                        .background(
                            done ? AnyShapeStyle(Color.mint) : AnyShapeStyle(.white.opacity(0.15)), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("scan.next")
            } else {
                Button(action: finish) {
                    Text("Finish").font(.body.weight(.semibold)).padding(.horizontal, 22).frame(minHeight: 44)
                        .foregroundStyle(progress.canFinish ? Color.black : .white)
                        .background(
                            progress.canFinish ? AnyShapeStyle(Color.mint) : AnyShapeStyle(.white.opacity(0.15)),
                            in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(!progress.canSave || saving)
                .opacity(progress.canSave && !saving ? 1 : 0.5)
                .accessibilityIdentifier("scan.finishStep")
            }
        }
    }

    private var title: LocalizedStringKey {
        if let problem {
            return !ready ? "Starting camera" : LocalizedStringKey(problem.title)
        }
        switch stage {
        case .level: return "Floor or ceiling"
        case .walls:
            return progress.checklist.target?.kind == .sweepUp ? "Sweep this wall over its height" : "The walls"
        case .spots: return "Change your spot · \(min(progress.coverage.positions.count, 3)) of 3"
        case .views: return "Look all around · \(progress.coverage.headings.count) of 4"
        case .connect: return "Connect the room"
        }
    }

    private var detail: LocalizedStringKey {
        if let problem {
            return !ready ? "The camera is starting. Hold the iPhone upright." : LocalizedStringKey(problem.instruction)
        }
        switch stage {
        case .level:
            return
                "Where the floor is free, tilt down and sweep slowly left and right until it turns blue. If a bed or furniture is in the way, point up at the ceiling until it turns purple. One of them is enough."
        case .walls:
            if progress.isDone(.walls) {
                return "The walls are found all around. Sweep any wall that isn’t green yet, or tap Next."
            }
            return progress.checklist.target?.kind == .sweepUp
                ? "Turn to the orange marker. Only a strip of this wall was seen: sweep slowly over its whole height, from the floor up or from the ceiling down, until it turns green."
                : "Turn to the orange marker: there is no wall there yet. Sweep slowly over its height, up into the edge with the ceiling – that edge also gives the ceiling height – and into the corners. If it is a window or a doorway that can’t be scanned, tap Next Anyway."
        case .spots:
            return "Walk at least half a metre, for example to another corner of the room, and stop there for a moment."
        case .views:
            return
                "Turn the way the arrow points until it points straight up, then hold still for a second. Orange markers in the room show the missing directions."
        case .connect:
            return
                "Slowly look back at a corner you scanned at the start, then at a corner with things in it – furniture, a door frame, a picture. Then tap Finish."
        }
    }
}

/// The big arrow in the middle for the current step: toward a missing wall or direction (with degrees), up and
/// down for floor or ceiling, a walking figure, or back. A check mark once the step's check is met.
private struct ScanGuideArrow: View {
    let stage: ScanStage
    let done: Bool
    let problem: TrackingIssue?
    let coverage: ScanCoverage
    let yaw: Float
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
        guard problem == nil, !done else { return nil }
        switch stage {
        case .views: return coverage.turnToMissingDirection(fromYaw: yaw)
        case .walls: return targetTurn
        default: return nil
        }
    }
    private var pointing: Bool { turn.map { abs($0) > Self.holdAngle } ?? false }

    @ViewBuilder private var symbol: some View {
        if let problem {
            Image(systemName: problem == .excessiveMotion ? "tortoise.circle.fill" : "exclamationmark.circle.fill")
        } else if done {
            Image(systemName: "checkmark.circle.fill")
        } else if pointing, let turn {
            // Up is straight ahead; a left turn (positive) tilts the arrow left.
            Image(systemName: "arrow.up.circle.fill")
                .rotationEffect(.radians(Double(-turn)))
                .animation(.easeOut(duration: 0.2), value: turn)
        } else {
            switch stage {
            case .level, .walls: Image(systemName: "arrow.up.and.down.circle.fill").symbolEffect(.pulse)
            case .spots: Image(systemName: "figure.walk.circle.fill").symbolEffect(.pulse)
            case .views: Image(systemName: "hand.raised.circle.fill").symbolEffect(.pulse)
            case .connect: Image(systemName: "arrow.uturn.backward.circle.fill").symbolEffect(.pulse)
            }
        }
    }

    private var caption: LocalizedStringKey? {
        if problem != nil { return nil }
        if done { return "Done – tap Next" }
        if pointing, let turn {
            let degrees = Int((abs(turn) * 180 / .pi / 5).rounded() * 5)
            if degrees > 135 { return "Turn around" }
            return turn > 0 ? "Turn left · \(degrees)°" : "Turn right · \(degrees)°"
        }
        switch stage {
        case .level: return "Floor or ceiling"
        case .walls: return "Over the whole height"
        case .views: return "Hold still here"
        default: return nil
        }
    }

    private var color: Color {
        if problem != nil { return .orange }
        return done || (!pointing && stage == .views) ? .mint : .white
    }

    /// Within this angle of a target, the arrow gives way to holding still or sweeping.
    static let holdAngle: Float = .pi / 6
}

/// The five steps, in order: done in mint, the current one ringed. Tapping one goes to it.
private struct ScanStepsBar: View {
    let progress: ScanProgress
    @Binding var stage: ScanStage

    private func title(_ stage: ScanStage) -> LocalizedStringKey {
        switch stage {
        case .level: return "Floor/Ceiling"
        case .walls:
            return "Walls \(Int(min(1, progress.checklist.wallCoverage / ScanChecklist.requiredWallCoverage) * 100))%"
        case .spots: return "Spots \(min(progress.coverage.positions.count, 3))/3"
        case .views: return "Views \(progress.coverage.headings.count)/4"
        case .connect: return "Map"
        }
    }
    private func symbol(_ stage: ScanStage) -> String {
        switch stage {
        case .level: return "square.split.1x2"
        case .walls: return "rectangle.portrait"
        case .spots: return "figure.walk"
        case .views: return "arrow.triangle.2.circlepath"
        case .connect: return "map"
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 4) {
            ForEach(ScanStage.allCases, id: \.self) { item in
                let done = progress.isDone(item)
                Button {
                    stage = item
                } label: {
                    VStack(spacing: 5) {
                        Image(systemName: done ? "checkmark" : symbol(item))
                            .font(.footnote.weight(.bold))
                            .frame(width: 34, height: 34)
                            .foregroundStyle(done ? Color.black : .white)
                            .background(
                                done ? AnyShapeStyle(Color.mint) : AnyShapeStyle(.white.opacity(0.12)), in: Circle()
                            )
                            .overlay { if item == stage { Circle().strokeBorder(.white, lineWidth: 2) } }
                        Text(title(item)).font(.caption2.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7)
                            .foregroundStyle(done || item == stage ? .white : .white.opacity(0.6))
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(done ? Text("Done") : Text("Missing"))
                .accessibilityAddTraits(item == stage ? .isSelected : [])
            }
        }
    }
}

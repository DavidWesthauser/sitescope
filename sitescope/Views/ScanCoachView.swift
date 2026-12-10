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
        return CoachCard(title: title, detail: detail) {
            Button(action: showOptions) {
                Image(systemName: "ellipsis").font(.body.weight(.semibold)).frame(width: 44, height: 44)
                    .background(.white.opacity(0.15), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Scan options and progress")
        } content: {
            CoachProgress(value: progress.progress(of: stage), done: done) {
                Text(done ? "Looks good" : "Keep going")
            }
            buttons(done: done)
            ScanStepsBar(progress: progress, stage: $stage)
        }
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
                    Text("Back").coachCapsule()
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("scan.back")
            }
            Spacer(minLength: 0)
            if let next = stage.next {
                Button {
                    stage = next
                } label: {
                    Text(done ? "Next" : "Next Anyway").coachCapsule(prominent: done)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("scan.next")
            } else {
                Button(action: finish) {
                    Text("Finish").coachCapsule(prominent: progress.canFinish)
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

    var body: some View {
        CoachArrow(
            turn: turn, symbol: symbol, caption: caption,
            color: problem != nil ? .orange : done || stage == .views ? .mint : .white,
            pulses: problem == nil && !done)
    }

    private var turn: Float? {
        guard problem == nil, !done else { return nil }
        switch stage {
        case .views: return coverage.turnToMissingDirection(fromYaw: yaw)
        case .walls: return targetTurn
        default: return nil
        }
    }

    private var symbol: String {
        if let problem {
            return problem == .excessiveMotion ? "tortoise.circle.fill" : "exclamationmark.circle.fill"
        }
        if done { return "checkmark.circle.fill" }
        switch stage {
        case .level, .walls: return "arrow.up.and.down.circle.fill"
        case .spots: return "figure.walk.circle.fill"
        case .views: return "hand.raised.circle.fill"
        case .connect: return "arrow.uturn.backward.circle.fill"
        }
    }

    private var caption: LocalizedStringKey? {
        if problem != nil { return nil }
        if done { return "Done – tap Next" }
        switch stage {
        case .level: return "Floor or ceiling"
        case .walls: return "Over the whole height"
        case .views: return "Hold still here"
        default: return nil
        }
    }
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
                    CoachStep(title: title(item), symbol: symbol(item), done: done, current: item == stage)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(item == stage ? .isSelected : [])
            }
        }
    }
}

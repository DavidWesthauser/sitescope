import SwiftUI

/// The guide while a scanned room is being found again, built like the one for scanning (`ScanCoachView`): the arrow
/// leads once around, the card says what helps, and the photo saved with the scan shows what to look for.
struct RoomSearchView: View {
    let search: RoomSearch
    let trackingIssue: TrackingIssue
    /// The camera runs.
    let ready: Bool
    /// The room has a scan to search for.
    let hasScan: Bool
    let timedOut: Bool
    /// The room was scanned a moment ago and only lost sight of.
    let justScanned: Bool
    let photo: UIImage?
    let showPhoto: () -> Void
    let restart: () -> Void

    /// What has to be solved before anything can be recognized.
    private enum Problem: Equatable {
        case starting, noScan, unavailable, tooFast, noDetail
    }
    private var problem: Problem? {
        if trackingIssue == .unavailable { return .unavailable }
        if !ready { return .starting }
        if !hasScan { return .noScan }
        if trackingIssue == .excessiveMotion { return .tooFast }
        if trackingIssue == .insufficientFeatures || (!search.found && search.detailLevel == 0) { return .noDetail }
        return nil
    }

    var body: some View {
        VStack(spacing: 16) {
            Spacer(minLength: 0)
            CoachArrow(
                turn: problem == nil ? search.turn : nil, symbol: symbol,
                caption: problem == nil ? "Hold still here" : nil,
                color: problem == nil ? .mint : problem == .starting ? .white : .orange,
                pulses: problem == nil || problem == .starting)
            Spacer(minLength: 0)
            CoachCard(title: title, detail: detail) {
                if let photo { photoButton(photo) }
            } content: {
                if hasScan && problem != .unavailable {
                    CoachProgress(value: search.progress, done: search.found) {
                        HStack(spacing: 8) {
                            DetailBars(level: search.detailLevel)
                            Text("Visible detail")
                        }
                    }
                    Button(action: restart) { Text("Restart").coachCapsule() }
                        .buttonStyle(.plain).disabled(!ready)
                        .accessibilityIdentifier("search.restart")
                    HStack(alignment: .top, spacing: 4) {
                        CoachStep(
                            title: "Look around", symbol: "arrow.triangle.2.circlepath", done: search.found,
                            current: !search.found)
                        CoachStep(title: "Room", symbol: "viewfinder", done: search.found, current: false)
                        CoachStep(title: "Hold still", symbol: "hand.raised", done: false, current: search.found)
                    }
                }
            }
            .animation(.easeInOut(duration: 0.25), value: search.found)
        }
    }

    /// The photo from the scan; tapping it shows it large.
    private func photoButton(_ photo: UIImage) -> some View {
        Button(action: showPhoto) {
            Image(uiImage: photo).resizable().scaledToFill().frame(width: 64, height: 84)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right").font(.caption2.weight(.bold))
                        .padding(5).background(.black.opacity(0.55), in: Circle()).padding(4)
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Match this saved view")
        .accessibilityHint("Tap to enlarge")
        .accessibilityIdentifier("room.scanGuide")
    }

    private var symbol: String {
        switch problem {
        case .starting: return "camera.circle.fill"
        case .tooFast: return "tortoise.circle.fill"
        case .noScan, .unavailable, .noDetail: return "exclamationmark.circle.fill"
        case nil: return "hand.raised.circle.fill"
        }
    }

    private var title: LocalizedStringKey {
        switch problem {
        case .starting: return "Starting camera"
        case .noScan: return "This room has no scan"
        case .unavailable: return LocalizedStringKey(TrackingIssue.unavailable.title)
        case .tooFast: return LocalizedStringKey(TrackingIssue.excessiveMotion.title)
        case .noDetail: return "Too little to recognize"
        case nil:
            if search.found { return "Room found" }
            if justScanned { return "Reconnecting to the room…" }
            return "Look around · \(search.coverage.headings.count) of 4"
        }
    }

    private var detail: LocalizedStringKey {
        switch problem {
        case .starting: return "The camera is starting. Hold the iPhone upright."
        case .noScan: return "Ask the person responsible to scan it."
        case .unavailable: return LocalizedStringKey(TrackingIssue.unavailable.instruction)
        case .tooFast: return LocalizedStringKey(TrackingIssue.excessiveMotion.instruction)
        case .noDetail: return "Point at furniture, a door frame or a picture, and turn on the light."
        case nil:
            if search.found { return "Hold the iPhone still for a moment, then the drawings appear." }
            if justScanned { return "Point at something you just scanned." }
            if search.rounds > 0 || timedOut {
                return
                    "Walk to a spot where you stood during the scan and look around again. Drawings stay hidden until the room is certain."
            }
            return
                "Turn the way the arrow points and stop there for a moment. Corners, furniture and door frames from the scan help most."
        }
    }
}

/// How much trackable detail the camera sees, as signal bars. Recognition needs the details the scan saved; the
/// yellow feature points on screen are the same details.
private struct DetailBars: View {
    let level: Int
    var body: some View {
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(0..<4, id: \.self) { bar in
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(bar < level ? AnyShapeStyle(color) : AnyShapeStyle(.white.opacity(0.25)))
                    .frame(width: 4, height: CGFloat(5 + bar * 3))
            }
        }
        .animation(.easeOut(duration: 0.2), value: level)
        .accessibilityElement()
        .accessibilityLabel(Text("Visible detail: \(level) of 4"))
    }
    private var color: Color { level >= 3 ? .mint : level >= 1 ? .yellow : .orange }
}

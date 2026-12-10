import SwiftUI

// The parts of the guide shown over the camera while scanning a room (`ScanCoachView`) and while finding it again
// (`RoomSearchView`): the big arrow in the middle, and a card at the bottom with what to do, how far it is and the steps.

/// The camera screen with a guide over it: darkened edges, a bar at the top, the guide below.
struct CoachOverlay<Bar: View, Guide: View>: View {
    @ViewBuilder let bar: Bar
    @ViewBuilder let guide: Guide

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                LinearGradient(colors: [.black.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom).frame(
                    height: 180)
                Spacer()
                LinearGradient(colors: [.clear, .black.opacity(0.18)], startPoint: .top, endPoint: .bottom).frame(
                    height: 180)
            }.ignoresSafeArea().allowsHitTesting(false)
            VStack(spacing: 12) {
                HStack { bar }
                    .font(.body).buttonStyle(.plain).shadow(color: .black.opacity(0.5), radius: 3, y: 1)
                guide
            }.padding(.horizontal, 20).padding(.bottom, 8)
        }.foregroundStyle(.white)
    }
}

/// The big arrow in the middle: which way to turn (with degrees), or a symbol for anything else.
struct CoachArrow: View {
    /// Radians to turn, positive = left; nil shows the symbol.
    var turn: Float?
    let symbol: String
    let caption: LocalizedStringKey?
    var color: Color = .white
    var pulses = false
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 76

    /// Within this angle of a target, the arrow gives way to holding still or sweeping.
    static let holdAngle: Float = .pi / 6
    private var pointing: Float? { turn.flatMap { abs($0) > Self.holdAngle ? $0 : nil } }

    var body: some View {
        VStack(spacing: 8) {
            Group {
                if let pointing {
                    // Up is straight ahead; a left turn (positive) tilts the arrow left.
                    Image(systemName: "arrow.up.circle.fill")
                        .rotationEffect(.radians(Double(-pointing)))
                        .animation(.easeOut(duration: 0.2), value: pointing)
                } else {
                    Image(systemName: symbol).symbolEffect(.pulse, isActive: pulses)
                }
            }
            .font(.system(size: size, weight: .bold))
            .foregroundStyle(pointing == nil ? color : .white)
            .shadow(color: .black.opacity(0.5), radius: 6)
            if let text = pointing.map(Self.caption) ?? caption {
                Text(text).font(.headline).shadow(color: .black.opacity(0.7), radius: 3)
            }
        }
        .accessibilityHidden(true)
    }

    private static func caption(_ turn: Float) -> LocalizedStringKey {
        let degrees = Int((abs(turn) * 180 / .pi / 5).rounded() * 5)
        if degrees > 135 { return "Turn around" }
        return turn > 0 ? "Turn left · \(degrees)°" : "Turn right · \(degrees)°"
    }
}

/// The card at the bottom: title, instruction, then whatever the guide adds.
struct CoachCard<Accessory: View, Content: View>: View {
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    @ViewBuilder let accessory: Accessory
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(title).font(.title3.weight(.bold)).accessibilityIdentifier("scan.instruction")
                    Text(detail).font(.subheadline).foregroundStyle(.white.opacity(0.85))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                accessory
            }
            content
        }
        .padding(16)
        .frame(maxWidth: 520)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .environment(\.colorScheme, .dark)
    }
}

/// A label on the left, percent on the right, and the bar below.
struct CoachProgress<Label: View>: View {
    let value: Double
    let done: Bool
    @ViewBuilder let label: Label

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                label
                Spacer()
                Text(value, format: .percent.precision(.fractionLength(0))).monospacedDigit()
            }
            .font(.caption.weight(.semibold))
            ProgressView(value: value).tint(done ? .mint : .white)
                .animation(.easeOut(duration: 0.3), value: value)
        }
        .accessibilityElement(children: .combine)
    }
}

/// One of the steps at the bottom of the card: mint with a check mark when done, ringed while it is the current one.
struct CoachStep: View {
    let title: LocalizedStringKey
    let symbol: String
    let done: Bool
    let current: Bool

    var body: some View {
        VStack(spacing: 5) {
            Image(systemName: done ? "checkmark" : symbol)
                .font(.footnote.weight(.bold))
                .frame(width: 34, height: 34)
                .foregroundStyle(done ? Color.black : .white)
                .background(done ? AnyShapeStyle(Color.mint) : AnyShapeStyle(.white.opacity(0.12)), in: Circle())
                .overlay { if current { Circle().strokeBorder(.white, lineWidth: 2) } }
            Text(title).font(.caption2.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(done || current ? .white : .white.opacity(0.6))
        }
        .frame(maxWidth: .infinity, minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityValue(done ? Text("Done") : Text("Missing"))
    }
}

extension View {
    /// A button label in the guide: a capsule, mint when it is the thing to do now.
    func coachCapsule(prominent: Bool = false) -> some View {
        font(.body.weight(.semibold)).padding(.horizontal, 20).frame(minHeight: 44)
            .foregroundStyle(prominent ? Color.black : .white)
            .background(
                prominent ? AnyShapeStyle(Color.mint) : AnyShapeStyle(.white.opacity(0.15)), in: Capsule())
    }
    /// A button label at the top of the camera screen.
    func coachBarCapsule(prominent: Bool = false) -> some View {
        padding(.horizontal, 14).frame(minHeight: 36)
            .foregroundStyle(prominent ? Color.black : .white)
            .background(
                prominent ? AnyShapeStyle(Color.mint) : AnyShapeStyle(.ultraThinMaterial), in: Capsule()
            )
            .frame(minHeight: 44)
    }
}

import SwiftUI
import UIKit

extension DrawingColor {
    var uiColor: UIColor {
        switch self {
        case .cyan: return .systemCyan
        case .red: return .systemRed
        case .orange: return .systemOrange
        case .yellow: return .systemYellow
        case .green: return .systemGreen
        case .purple: return .systemPurple
        case .white: return .white
        case .black: return .black
        }
    }
    var name: LocalizedStringKey {
        switch self {
        case .cyan: return "Cyan"
        case .red: return "Red"
        case .orange: return "Orange"
        case .yellow: return "Yellow"
        case .green: return "Green"
        case .purple: return "Purple"
        case .white: return "White"
        case .black: return "Black"
        }
    }
}

/// The drawing colours as dots in a row; the chosen one is ringed.
struct DrawingColorRow: View {
    let selected: DrawingColor
    let choose: (DrawingColor) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(DrawingColor.allCases) { color in
                Button {
                    choose(color)
                } label: {
                    DrawingColorDot(color: color, size: 26, ringed: color == selected)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(color.name))
                .accessibilityAddTraits(color == selected ? .isSelected : [])
                .accessibilityIdentifier("drawing.color.\(color.rawValue)")
            }
        }
    }
}

struct DrawingColorDot: View {
    let color: DrawingColor
    let size: CGFloat
    var ringed = false

    var body: some View {
        Circle().fill(Color(color.uiColor)).frame(width: size, height: size)
            .overlay { Circle().strokeBorder(.white.opacity(0.5), lineWidth: 1) }
            .padding(3)
            .overlay { if ringed { Circle().strokeBorder(.white, lineWidth: 2) } }
    }
}

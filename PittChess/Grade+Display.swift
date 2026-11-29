import PittChessCore
import SwiftUI

/// How a grade looks on a move chip. Presentation, so it lives in the app target.
///
/// Each grade has its own symbol as well as its own color, so they can be told apart
/// without seeing color.
extension Grade {
    /// The word for it, like "Blunder". VoiceOver reads it after the move.
    var name: String {
        switch self {
        case .great: "Great"
        case .good: "Good"
        case .inaccuracy: "Inaccuracy"
        case .mistake: "Mistake"
        case .blunder: "Blunder"
        }
    }

    /// The SF Symbol drawn on the chip. Each one is a shape inside a filled circle.
    var symbolName: String {
        switch self {
        case .great: "star.circle.fill"
        case .good: "checkmark.circle.fill"
        case .inaccuracy: "exclamationmark.circle.fill"
        case .mistake: "questionmark.circle.fill"
        case .blunder: "xmark.circle.fill"
        }
    }

    /// The circle's color. System colors adjust themselves for dark mode.
    var color: Color {
        switch self {
        case .great: .purple
        case .good: .green
        case .inaccuracy: .blue
        case .mistake: .orange
        case .blunder: .red
        }
    }
}

/// A grade's symbol: a white shape on a circle of the grade's color.
struct GradeBadge: View {
    let grade: Grade

    var body: some View {
        Image(systemName: grade.symbolName)
            // `.palette` paints the symbol's layers separately: the shape, then the circle.
            .symbolRenderingMode(.palette)
            .foregroundStyle(.white, grade.color)
            // The chip's VoiceOver label already says the grade.
            .accessibilityHidden(true)
    }
}

#Preview {
    VStack(alignment: .leading, spacing: 8) {
        ForEach(Grade.allCases, id: \.self) { grade in
            Label {
                Text(grade.name)
            } icon: {
                GradeBadge(grade: grade)
            }
        }
    }
}

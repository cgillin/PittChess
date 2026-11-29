import PittChessCore
import SwiftUI

/// The moves so far as a scrolling line of tappable chips, one column per move
/// number, with White's move on top and Black's underneath:
///
///     1. [e4]   2. [♞f3]
///        [e5]      [♞c6]
///
/// The highlighted chip is the move the board is showing. Tapping a chip shows
/// the board as it was right after that move. A graded move has a colored badge,
/// and its chip is tinted to match.
struct MoveListView: View {
    let rows: [MoveListRow]
    /// Each graded move's grade, by move index. Moves without one show no badge.
    let grades: [Int: Grade]
    /// The move whose chip is lit up, or nil for none.
    let highlightedMoveIndex: Int?
    /// Called with a move's index when its chip is tapped.
    let selectMove: (Int) -> Void

    var body: some View {
        // ScrollViewReader lets code scroll the list, here to the highlighted chip.
        ScrollViewReader { scroller in
            ScrollView(.horizontal, showsIndicators: false) {
                // The invisible pair of chips keeps the list two chips tall from the
                // start, so nothing below it jumps down when Black's first move appears.
                ZStack(alignment: .topLeading) {
                    VStack(spacing: Self.chipSpacing) {
                        chipLabel(san: "e4", grade: nil, isHighlighted: false)
                        chipLabel(san: "e5", grade: nil, isHighlighted: false)
                    }
                    // `fixedSize` keeps the chips their natural size; the zero-width
                    // frame then stops them taking up any room across.
                    .fixedSize()
                    .frame(width: 0)
                    .hidden()

                    HStack(alignment: .top, spacing: 12) {
                        if rows.isEmpty {
                            Text("No moves yet")
                                .foregroundStyle(.secondary)
                        }
                        ForEach(rows, id: \.number) { row in
                            rowView(row)
                        }
                    }
                }
                .padding(.horizontal)
            }
            // `initial: true` also scrolls when the list first appears with moves in it.
            .onChange(of: highlightedMoveIndex, initial: true) {
                scrollToHighlightedChip(using: scroller)
            }
            // A new badge makes its chip wider, which can push the highlighted chip
            // out of view, so scroll back to it. Only for grades that can do that:
            // a grade further back arriving shouldn't pull the list away from
            // wherever the player has scrolled.
            .onChange(of: Self.gradesThatCanHideTheHighlight(grades, highlightedMoveIndex)) {
                scrollToHighlightedChip(using: scroller)
            }
        }
        .accessibilityIdentifier("move-list")
    }

    /// The space between White's chip and Black's chip below it.
    private static let chipSpacing: CGFloat = 4

    /// "2." beside a column of White's chip with Black's chip under it. A missing
    /// White move (Black moved first) shows as "…".
    private func rowView(_ row: MoveListRow) -> some View {
        // Line the move number up with the text inside White's chip, not the chip edge.
        // A VStack's first baseline is its top item's, so the number sits by White's move.
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text("\(row.number).")
                .foregroundStyle(.secondary)
                .monospacedDigit()
            VStack(alignment: .leading, spacing: Self.chipSpacing) {
                if let white = row.white {
                    chip(for: white, number: row.number, side: "White")
                } else {
                    Text("…").foregroundStyle(.secondary)
                }
                if let black = row.black {
                    chip(for: black, number: row.number, side: "Black")
                }
            }
        }
    }

    private func chip(for entry: MoveListRow.Entry, number: Int, side: String) -> some View {
        let isHighlighted = entry.index == highlightedMoveIndex
        let grade = grades[entry.index]
        return Button {
            selectMove(entry.index)
        } label: {
            chipLabel(san: entry.san, grade: grade, isHighlighted: isHighlighted)
        }
        .buttonStyle(.plain)
        .id(Self.chipID(entry.index))
        // VoiceOver reads the letter version: it would call ♞ "black chess knight"
        // even for White's knight.
        .accessibilityLabel(
            Self.accessibilityLabel(number: number, side: side, san: entry.san, grade: grade)
        )
        .accessibilityAddTraits(isHighlighted ? .isSelected : [])
        .accessibilityIdentifier("move-\(entry.index)")
    }

    /// What a chip looks like: the move, its grade badge, and a capsule behind them.
    ///
    /// The padding and capsule are part of the label, so the whole chip is tappable,
    /// not just the move text in the middle.
    private func chipLabel(san: String, grade: Grade?, isHighlighted: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            MoveText(san: san)
            if let grade {
                GradeBadge(grade: grade)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        // Black on the yellow accent: white text on yellow is hard to read.
        .foregroundStyle(isHighlighted ? .black : .primary)
        .background(Self.chipBackground(grade: grade, isHighlighted: isHighlighted), in: .capsule)
        .contentShape(.capsule)
    }

    /// The highlighted chip uses the accent color. Other graded chips get a faint wash
    /// of their grade's color, and chips still waiting for a grade stay plain gray.
    private static func chipBackground(grade: Grade?, isHighlighted: Bool) -> AnyShapeStyle {
        if isHighlighted { return AnyShapeStyle(.tint) }
        if let grade { return AnyShapeStyle(grade.color.opacity(0.25)) }
        return AnyShapeStyle(.fill.tertiary)
    }

    /// The grades whose badges can push the highlighted chip out of view: its own, and
    /// the move just before it. That earlier move shares its column or sits right
    /// beside it, and usually gets its grade last, after the reply has been played.
    /// (Nil for a move with no grade yet.)
    static func gradesThatCanHideTheHighlight(
        _ grades: [Int: Grade], _ highlightedMoveIndex: Int?
    ) -> [Grade?] {
        guard let highlightedMoveIndex else { return [] }
        return [grades[highlightedMoveIndex - 1], grades[highlightedMoveIndex]]
    }

    private func scrollToHighlightedChip(using scroller: ScrollViewProxy) {
        if let highlightedMoveIndex {
            withAnimation { scroller.scrollTo(Self.chipID(highlightedMoveIndex)) }
        }
    }

    /// What VoiceOver says for a chip, like "Move 2, White: Nf3, Blunder".
    static func accessibilityLabel(number: Int, side: String, san: String, grade: Grade?)
        -> String
    {
        let move = "Move \(number), \(side): \(san)"
        guard let grade else { return move }
        return "\(move), \(grade.name)"
    }

    /// The scroll tag for a chip, like "move-4". It's a string on purpose: the rows
    /// are already tagged with their move numbers (plain numbers), and a chip tagged
    /// with the number 4 could be mixed up with row 4.
    private static func chipID(_ index: Int) -> String {
        "move-\(index)"
    }
}

#Preview("A few moves in") {
    MoveListView(
        rows: [
            MoveListRow(
                number: 1, white: .init(index: 0, san: "e4"), black: .init(index: 1, san: "e5")),
            MoveListRow(
                number: 2, white: .init(index: 2, san: "Nf3"), black: .init(index: 3, san: "Nc6")),
            MoveListRow(number: 3, white: .init(index: 4, san: "Bb5"), black: nil),
        ],
        grades: [0: .good, 2: .great, 4: .inaccuracy],
        highlightedMoveIndex: 4, selectMove: { _ in })
}

#Preview("Looking back at move 2") {
    MoveListView(
        rows: [
            MoveListRow(
                number: 1, white: .init(index: 0, san: "e4"), black: .init(index: 1, san: "e5")),
            MoveListRow(
                number: 2, white: .init(index: 2, san: "Nf3"), black: .init(index: 3, san: "Nc6")),
            MoveListRow(number: 3, white: .init(index: 4, san: "Bb5"), black: nil),
        ],
        grades: [0: .good, 1: .good, 2: .mistake, 3: .good, 4: .blunder],
        highlightedMoveIndex: 2, selectMove: { _ in })
}

#Preview("No moves yet") {
    MoveListView(rows: [], grades: [:], highlightedMoveIndex: nil, selectMove: { _ in })
}

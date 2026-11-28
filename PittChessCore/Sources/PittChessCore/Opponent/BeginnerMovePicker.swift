/// The kind of move the beginner bot plays on one turn.
enum BeginnerMoveKind: Sendable, Equatable {
    /// Stockfish's favorite.
    case best
    /// Not the best, but not much worse.
    case ordinary
    /// Much worse than the best, like leaving a piece hanging.
    case blunder
}

/// Chooses the beginner bot's move from Stockfish's top moves.
///
/// Stockfish ranks the moves; this only decides how far down the list to go. The
/// pieces are pure functions so tests can check each one with fixed numbers.
enum BeginnerMovePicker {
    /// Picks a move from `candidates` (Stockfish's top moves, best first) for `mover`.
    /// Nil only if there are no candidates.
    static func chooseMove(
        from candidates: [CandidateMove], mover: Side, style: BeginnerStyle,
        using generator: inout some RandomNumberGenerator
    ) -> String? {
        let roll = Double.random(in: 0..<1, using: &generator)
        let moves = choices(
            for: kind(forRoll: roll, style: style), from: candidates, mover: mover,
            style: style)
        return moves.randomElement(using: &generator)
    }

    /// Which kind of move to play, given a random number from 0 up to 1.
    ///
    /// The number line is split into a blunder slice, then a best-move slice, then
    /// ordinary moves for the rest.
    static func kind(forRoll roll: Double, style: BeginnerStyle) -> BeginnerMoveKind {
        if roll < style.blunderChance { return .blunder }
        if roll < style.blunderChance + style.bestMoveChance { return .best }
        return .ordinary
    }

    /// The moves that count as `kind`.
    ///
    /// Each move is judged by how much win % it gives up compared with the best one,
    /// from the mover's point of view. If there's no blunder to make (every move is
    /// about as good), the bot plays an ordinary move instead.
    static func choices(
        for kind: BeginnerMoveKind, from candidates: [CandidateMove], mover: Side,
        style: BeginnerStyle
    ) -> [String] {
        let winPercents = candidates.map { $0.evaluation.winPercent(for: mover) }
        guard let best = winPercents.max() else { return [] }
        let losses = zip(candidates, winPercents).map { (move: $0.move, loss: best - $1) }

        switch kind {
        case .best:
            return losses.first { $0.loss == 0 }.map { [$0.move] } ?? []
        case .ordinary:
            return losses.filter { $0.loss <= style.ordinaryMoveLoss }.map(\.move)
        case .blunder:
            let blunders = losses.filter { $0.loss > style.ordinaryMoveLoss }.map(\.move)
            return blunders.isEmpty
                ? choices(for: .ordinary, from: candidates, mover: mover, style: style)
                : blunders
        }
    }
}

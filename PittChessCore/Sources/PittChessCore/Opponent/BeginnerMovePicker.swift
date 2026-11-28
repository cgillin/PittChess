/// The kind of move the beginner bot plays on one turn.
enum BeginnerMoveKind: Sendable, Equatable {
    /// Stockfish's favorite.
    case best
    /// Not the best, but not much worse.
    case ordinary
    /// Much worse than the best, like leaving a piece hanging.
    case blunder
}

/// A move and how likely it is to be chosen, compared with the others in its list.
struct WeightedMove: Equatable, Sendable {
    let move: String
    let weight: Double
}

/// Chooses the beginner bot's move from Stockfish's top moves.
///
/// Stockfish ranks the moves; this only decides how far down the list to go. First a
/// random number picks the kind of move (best, ordinary, or blunder). Then a move of
/// that kind is picked, favoring moves a person would notice (see the instincts in
/// `BeginnerStyle`). The pieces are pure functions so tests can check each one with
/// fixed numbers.
enum BeginnerMovePicker {
    /// Picks a move from `candidates` (Stockfish's top moves in `game`, best first)
    /// for the side to move. Nil only if there are no candidates.
    static func chooseMove(
        from candidates: [CandidateMove], in game: ChessGame, style: BeginnerStyle,
        using generator: inout some RandomNumberGenerator
    ) -> String? {
        let roll = Double.random(in: 0..<1, using: &generator)
        let weighted = choices(
            for: kind(forRoll: roll, style: style), from: candidates, in: game, style: style)
        let total = weighted.map(\.weight).reduce(0, +)
        guard total > 0 else { return nil }
        return pick(from: weighted, at: Double.random(in: 0..<total, using: &generator))
    }

    /// The exact chance, from 0 to 1, of the bot playing each move in `candidates`:
    /// what `chooseMove` does on average, without rolling any dice. The chances add up
    /// to 1. Used to measure a level's strength without luck getting in the way.
    static func moveChances(
        from candidates: [CandidateMove], in game: ChessGame, style: BeginnerStyle
    ) -> [String: Double] {
        let kindChances: [(BeginnerMoveKind, Double)] = [
            (.blunder, style.blunderChance),
            (.best, style.bestMoveChance),
            (.ordinary, max(0, 1 - style.blunderChance - style.bestMoveChance)),
        ]
        var chances: [String: Double] = [:]
        for (kind, kindChance) in kindChances where kindChance > 0 {
            let weighted = choices(for: kind, from: candidates, in: game, style: style)
            let total = weighted.map(\.weight).reduce(0, +)
            guard total > 0 else { continue }
            for choice in weighted {
                chances[choice.move, default: 0] += kindChance * choice.weight / total
            }
        }
        return chances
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

    /// The moves that count as `kind`, each with its weight.
    ///
    /// Each move is judged by how much win % it gives up compared with the best one,
    /// from the mover's point of view. If there's no blunder to make (every move is
    /// about as good), the bot plays an ordinary move instead.
    static func choices(
        for kind: BeginnerMoveKind, from candidates: [CandidateMove], in game: ChessGame,
        style: BeginnerStyle
    ) -> [WeightedMove] {
        let winPercents = candidates.map { $0.evaluation.winPercent(for: game.sideToMove) }
        guard let best = winPercents.max() else { return [] }
        let losses = zip(candidates, winPercents).map { (move: $0.move, loss: best - $1) }

        func instincts(_ move: String) -> Double {
            instinctWeight(MoveTraits(engineMove: move, in: game))
        }

        switch kind {
        case .best:
            return losses.first { $0.loss == 0 }.map { [WeightedMove(move: $0.move, weight: 1)] }
                ?? []
        case .ordinary:
            return losses.filter { $0.loss <= style.ordinaryMoveLoss }.map {
                WeightedMove(
                    move: $0.move,
                    weight: closeness(loss: $0.loss, style: style) * instincts($0.move))
            }
        case .blunder:
            let blunders = losses.filter { $0.loss > style.ordinaryMoveLoss }
            guard !blunders.isEmpty else {
                return choices(for: .ordinary, from: candidates, in: game, style: style)
            }
            // Any blunder is as natural as any other, apart from the instincts: taking
            // a defended piece is a very human way to blunder.
            return blunders.map { WeightedMove(move: $0.move, weight: instincts($0.move)) }
        }
    }

    /// How much an ordinary move's weight shrinks because it's further from the best:
    /// 1 for the best move, falling in a straight line to
    /// `BeginnerStyle.farthestOrdinaryMoveWeight` at the ordinary-move limit.
    static func closeness(loss: Double, style: BeginnerStyle) -> Double {
        guard style.ordinaryMoveLoss > 0 else { return 1 }
        let share = min(max(loss / style.ordinaryMoveLoss, 0), 1)
        return 1 - (1 - BeginnerStyle.farthestOrdinaryMoveWeight) * share
    }

    /// How much a move's traits make a beginner more or less likely to play it.
    /// A move ChessKit can't read (which shouldn't happen) gets the plain weight, 1.
    static func instinctWeight(_ traits: MoveTraits?) -> Double {
        guard let traits else { return 1 }
        var weight = 1.0
        if traits.isCapture { weight *= BeginnerStyle.captureBonus }
        if traits.givesCheck { weight *= BeginnerStyle.checkBonus }
        if traits.isKingWalk { weight *= BeginnerStyle.kingWalkPenalty }
        if traits.isUnderpromotion { weight *= BeginnerStyle.underpromotionPenalty }
        return weight
    }

    /// The move found `point` of the way along the weights laid end to end. With
    /// `point` random from 0 up to the total weight, each move's chance is its share.
    static func pick(from weighted: [WeightedMove], at point: Double) -> String? {
        var remaining = point
        for choice in weighted {
            if remaining < choice.weight { return choice.move }
            remaining -= choice.weight
        }
        // Rounding can leave a sliver past the end; it belongs to the last move.
        return weighted.last?.move
    }
}

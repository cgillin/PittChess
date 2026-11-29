/// Grades a played move: asks the engine about the position, then lets
/// `MoveClassifier` do the math.
///
/// The engine is the judge of what's good. This only gathers its scores.
public struct MoveGrader: Sendable {
    private let ranker: any MoveRanker

    /// - parameter ranker: the engine. In the app, the one Stockfish everything shares.
    public init(ranker: any MoveRanker) {
        self.ranker = ranker
    }

    /// The grade for the move that turned `before` into `after`.
    ///
    /// Asks the engine for its top two moves in `before`: the best sets the bar, and the
    /// second shows whether the best was the only good one. If the played move is one
    /// of those two, its score is already known. Otherwise the engine looks at `after`.
    ///
    /// Both are the eval bar's search of that position (`SharedSearch`), so the engine
    /// usually has the answer already, or searches once for both.
    ///
    /// - throws: `EngineError.noEvaluation` if the engine had nothing to say, or
    ///   whatever the engine throws (`CancellationError` if the task was cancelled).
    public func grade(before: ChessGame, after: ChessGame) async throws -> Grade {
        let topMoves = try await sharedSearch(of: before)
        guard let best = topMoves.first else { throw EngineError.noEvaluation }
        let secondBest = topMoves.dropFirst().first

        let played = try await evaluation(after: after, before: before, topMoves: topMoves)
        return MoveClassifier.grade(
            mover: before.sideToMove, best: best.evaluation,
            secondBest: secondBest?.evaluation, played: played)
    }

    /// How good `after` is: from the rules if the game ended, from the engine's top
    /// moves if the played move is one of them, or else from a new search.
    private func evaluation(after: ChessGame, before: ChessGame, topMoves: [CandidateMove])
        async throws -> Evaluation
    {
        if let outcome = after.outcome, let evaluation = Evaluation(outcome: outcome) {
            return evaluation
        }
        // ChessKit plays each top move, so "is this the played move?" is answered by
        // comparing positions, not by reading move notation.
        for candidate in topMoves {
            var trial = before
            if trial.move(engineMove: candidate.move), trial.fen == after.fen {
                return candidate.evaluation
            }
        }
        // The best reply's score is how good `after` is. This search looks one half-move
        // further ahead than the one that scored the top moves (it starts a move later),
        // so the two don't agree exactly; `MoveClassifier` allows for that.
        let replies = try await sharedSearch(of: after)
        guard let bestReply = replies.first else { throw EngineError.noEvaluation }
        return bestReply.evaluation
    }

    /// The top moves in `game`, from the search it shares with the eval bar. Grades wait
    /// behind the bot and the eval bar.
    private func sharedSearch(of game: ChessGame) async throws -> [CandidateMove] {
        try await ranker.rankedMoves(
            fen: game.fen, count: SharedSearch.lineCount, depth: SharedSearch.depth,
            priority: .grading)
    }
}

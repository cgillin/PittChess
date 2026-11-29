/// Anything that can list the best few moves in a position, best first.
///
/// `StockfishEngine` is the real one. Tests use pretend ones that answer instantly.
public protocol MoveRanker: Sendable {
    /// Up to `count` of the best moves in `fen`, best first, each with how good the
    /// position is after it. Looks `depth` half-moves ahead. Empty if the game is over.
    ///
    /// - parameter priority: who's asking: the bot, or the grader.
    func rankedMoves(fen: String, count: Int, depth: Int, priority: SearchPriority)
        async throws -> [CandidateMove]
}

extension StockfishEngine: MoveRanker {
    public func rankedMoves(fen: String, count: Int, depth: Int, priority: SearchPriority)
        async throws -> [CandidateMove]
    {
        try await start()
        // Full strength: the beginner bot weakens itself by choosing among these moves,
        // so it needs to know how good each one really is. The grader's searches are
        // shared with the eval bar; the bot's never are.
        let analysis = try await analyze(
            fen: fen, depth: depth, strength: .full, lineCount: count, priority: priority,
            sharesResult: true)
        return analysis.candidates
    }
}

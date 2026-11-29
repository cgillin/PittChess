/// Anything that can list the best few moves in a position, best first.
///
/// `StockfishEngine` is the real one. Tests use pretend ones that answer instantly.
public protocol MoveRanker: Sendable {
    /// Up to `count` of the best moves in `fen`, best first, each with how good the
    /// position is after it. Looks `depth` half-moves ahead. Empty if the game is over.
    func rankedMoves(fen: String, count: Int, depth: Int) async throws -> [CandidateMove]
}

extension StockfishEngine: MoveRanker {
    public func rankedMoves(fen: String, count: Int, depth: Int) async throws
        -> [CandidateMove]
    {
        try await start()
        // Full strength: the beginner bot weakens itself by choosing among these moves,
        // so it needs to know how good each one really is.
        let analysis = try await analyze(
            fen: fen, depth: depth, strength: .full, lineCount: count)
        return analysis.candidates
    }
}

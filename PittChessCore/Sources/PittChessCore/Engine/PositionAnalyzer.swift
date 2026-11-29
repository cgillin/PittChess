/// Anything that can look at a position and say how good it is.
///
/// `StockfishEngine` is the real one. Tests and previews use pretend ones that answer
/// instantly, so they don't have to start Stockfish.
public protocol PositionAnalyzer: Sendable {
    /// Gets ready to analyze. Safe to call more than once.
    func start() async throws

    /// How good `fen` is and which move is best, looking `depth` half-moves ahead and
    /// listing the top `lineCount` moves: a rough answer first, then better ones as the
    /// search goes deeper. Stopping reading early stops the search.
    ///
    /// A position already searched with the same settings may get just the finished
    /// answer, shared from that search. If the bot's move interrupts the search, the
    /// rounds start over from a rough answer.
    ///
    /// - parameter priority: who's asking, which decides its place in the engine's queue.
    func analyses(fen: String, depth: Int, lineCount: Int, priority: SearchPriority)
        -> AsyncThrowingStream<EngineAnalysis, any Error>
}

extension StockfishEngine: PositionAnalyzer {}

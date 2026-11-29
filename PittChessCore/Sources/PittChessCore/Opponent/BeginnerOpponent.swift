/// Our own computer opponent for beginners, below the lowest rating Stockfish can
/// play at by itself.
///
/// Stockfish at full strength lists its top moves; the bot then sometimes picks a
/// worse one, or blunders on purpose, by its level's odds (`BeginnerStyle`), with
/// human instincts like noticing pieces it can take. So every
/// move it plays is one Stockfish considered, which keeps its mistakes believable.
public struct BeginnerOpponent: Opponent {
    public let rating: Int
    let style: BeginnerStyle
    private let ranker: any MoveRanker

    /// How far ahead Stockfish looks when ranking moves. Enough to see a piece left
    /// hanging; more would only make the bot slower.
    static let depth = 8

    /// - parameter ranker: what lists the top moves: the app's one Stockfish.
    /// - parameter rating: how strongly to play. Uses the closest beginner level.
    public init(ranker: any MoveRanker, rating: Int) {
        self.init(ranker: ranker, style: BeginnerStyle.closest(toRating: rating))
    }

    init(ranker: any MoveRanker, style: BeginnerStyle) {
        self.ranker = ranker
        self.style = style
        rating = style.rating
    }

    public func chooseMove(in game: ChessGame) async throws -> String {
        // The player is waiting, so this search goes ahead of everything else.
        let candidates = try await ranker.rankedMoves(
            fen: game.fen, count: style.lineCount, depth: Self.depth, priority: .opponent)
        var generator = SystemRandomNumberGenerator()
        guard
            let move = BeginnerMovePicker.chooseMove(
                from: candidates, in: game, style: style, using: &generator)
        else { throw EngineError.noMove }
        return move
    }
}

/// The right computer opponent for `rating`: our beginner bot below Stockfish's
/// lowest rating, and Stockfish holding back from there up.
///
/// - parameter engine: the app's one Stockfish. Both kinds of opponent use it.
public func makeOpponent(rating: Int, engine: StockfishEngine) -> any Opponent {
    if rating < EngineStrength.lowestRating {
        BeginnerOpponent(ranker: engine, rating: rating)
    } else {
        StockfishOpponent(engine: engine, rating: rating)
    }
}

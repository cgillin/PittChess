/// How one beginner level plays: how often it finds the best move, how much it lets
/// slip on an ordinary move, and how often it blunders.
///
/// All the beginner bot's odds live here, so tuning a level means changing one line.
/// They're first guesses. Expect to change them after playing each level.
public struct BeginnerStyle: Sendable, Equatable {
    /// The rating this level is meant to play at.
    public let rating: Int

    /// How many of Stockfish's top moves the bot chooses from. More means wilder moves.
    public let lineCount: Int

    /// The chance, from 0 to 1, of playing Stockfish's best move.
    public let bestMoveChance: Double

    /// On an ordinary move, the most win % (in percentage points) the bot will give up
    /// compared with the best move. Anything worse counts as a blunder.
    public let ordinaryMoveLoss: Double

    /// The chance, from 0 to 1, of choosing a blunder on purpose: a move that gives up
    /// more than `ordinaryMoveLoss`, like leaving a piece hanging.
    public let blunderChance: Double

    /// Every level, weakest first. Each goes up to just below Stockfish's own lowest
    /// level (`EngineStrength.lowestRating`), where `StockfishOpponent` takes over.
    public static let levels: [BeginnerStyle] = [
        BeginnerStyle(
            rating: 250, lineCount: 12, bestMoveChance: 0.15, ordinaryMoveLoss: 25,
            blunderChance: 0.30),
        BeginnerStyle(
            rating: 500, lineCount: 10, bestMoveChance: 0.25, ordinaryMoveLoss: 18,
            blunderChance: 0.20),
        BeginnerStyle(
            rating: 750, lineCount: 8, bestMoveChance: 0.35, ordinaryMoveLoss: 12,
            blunderChance: 0.12),
        BeginnerStyle(
            rating: 1000, lineCount: 8, bestMoveChance: 0.45, ordinaryMoveLoss: 8,
            blunderChance: 0.07),
        BeginnerStyle(
            rating: 1200, lineCount: 6, bestMoveChance: 0.55, ordinaryMoveLoss: 5,
            blunderChance: 0.04),
    ]

    // MARK: Instincts
    //
    // Within a kind of move (ordinary or blunder), a beginner doesn't choose evenly.
    // These weights, the same for every level, make the bot notice what people notice.
    // A weight of 3 makes a move three times as likely as one with weight 1.

    /// How much less likely the worst ordinary move is than the best one. Moves in
    /// between fall on a straight line, so the bot drifts down Stockfish's list rather
    /// than jumping anywhere on it.
    public static let farthestOrdinaryMoveWeight = 0.25

    /// Beginners spot pieces they can take.
    public static let captureBonus = 3.0

    /// Checks are exciting, so they get noticed too.
    public static let checkBonus = 2.0

    /// People rarely walk their king around for no reason.
    public static let kingWalkPenalty = 0.25

    /// The level whose rating is closest to `rating`.
    public static func closest(toRating rating: Int) -> BeginnerStyle {
        // `levels` is never empty, so the fallback is never used.
        levels.min { abs($0.rating - rating) < abs($1.rating - rating) } ?? levels[0]
    }
}

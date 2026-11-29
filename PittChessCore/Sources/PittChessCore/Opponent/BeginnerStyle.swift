/// How one beginner level plays: how often it finds the best move, how much it lets
/// slip on an ordinary move, and how often it blunders.
///
/// All the beginner bot's odds live here, so tuning a level means changing one line.
/// They were tuned with `BotStrengthReport` (in the tests) so each level gives away
/// about 0.7 times as much win % per move as the one below it, and Skilled (1200) gives
/// away a little more than Stockfish's own weakest level (1320). The report judges every
/// level's moves with the same depth-8 search, whatever depth the level itself uses.
/// Playtesting decides whether the ratings feel right.
public struct BeginnerStyle: Sendable, Equatable {
    /// The rating this level is meant to play at.
    public let rating: Int

    /// How many of Stockfish's top moves the bot chooses from. Beginners consider every
    /// legal move, bad ones included, so this is more than any position has (60). With
    /// only the top dozen, every "blunder" was a sensible move and the bots played far
    /// above their ratings.
    public let lineCount: Int

    /// How many half-moves ahead Stockfish looks when scoring those moves. Deeper is
    /// slower, and the bot shares its one Stockfish with the eval bar and the move
    /// grader, which wait while it thinks. The weakest levels look less far ahead
    /// (about 7 times faster): their mistakes come from the dice, not from Stockfish
    /// missing something. Depth 6 still sees a piece left hanging. The strongest
    /// levels look further, so they sit just below Stockfish's own weakest level.
    public let depth: Int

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
            rating: 250, lineCount: 60, depth: 6, bestMoveChance: 0.15, ordinaryMoveLoss: 28,
            blunderChance: 0.33),
        BeginnerStyle(
            rating: 500, lineCount: 60, depth: 6, bestMoveChance: 0.25, ordinaryMoveLoss: 20,
            blunderChance: 0.22),
        BeginnerStyle(
            rating: 750, lineCount: 60, depth: 6, bestMoveChance: 0.30, ordinaryMoveLoss: 14,
            blunderChance: 0.15),
        BeginnerStyle(
            rating: 1000, lineCount: 60, depth: 8, bestMoveChance: 0.40, ordinaryMoveLoss: 10,
            blunderChance: 0.12),
        BeginnerStyle(
            rating: 1200, lineCount: 60, depth: 8, bestMoveChance: 0.45, ordinaryMoveLoss: 8,
            blunderChance: 0.09),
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

    /// Beginners always make a queen. Stockfish lists the rook, bishop and knight
    /// promotions as separate moves, and when the bot is winning they all score
    /// about the same, so without this it would often make a bishop for no reason.
    public static let underpromotionPenalty = 0.05

    /// The level whose rating is closest to `rating`.
    public static func closest(toRating rating: Int) -> BeginnerStyle {
        // `levels` is never empty, so the fallback is never used.
        levels.min { abs($0.rating - rating) < abs($1.rating - rating) } ?? levels[0]
    }
}

/// Every cutoff the grader uses, in one place so they're easy to tune after real games.
///
/// All of them are in win-percentage points, from the mover's point of view: a move that
/// takes the mover from a 60% chance to a 52% chance lost 8 points.
public enum GradingThresholds {
    /// A great move loses at most this much…
    public static let greatMostLost = 2.0
    /// …and the best move must be at least this much better than the second best,
    /// so it really was the only good move.
    public static let greatLeadOverSecondBest = 10.0

    /// A good move loses at most this much.
    public static let goodMostLost = 5.0
    /// An inaccuracy loses at most this much.
    public static let inaccuracyMostLost = 10.0
    /// A mistake loses at most this much. Anything more is a blunder.
    public static let mistakeMostLost = 20.0
}

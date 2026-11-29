/// The one search of a position that the eval bar and the grader share.
///
/// A full-strength search of a position that reports its top two moves serves three
/// things:
///
/// - the eval bar's score for that position (the top line),
/// - the grade of the move played from it (the best and second-best moves), and
/// - the grade of the move played into it, when that move wasn't in the previous
///   position's top two (the top line again: how good the position is after it).
///
/// Both ask with these settings, so whichever asks second gets the first one's answer
/// without searching again.
public enum SharedSearch {
    /// How far ahead to look. Deep enough to see simple tactics, and quick enough on
    /// an iPhone XR to keep up with play.
    public static let depth = 12

    /// How many top moves to list.
    public static let lineCount = 2
}

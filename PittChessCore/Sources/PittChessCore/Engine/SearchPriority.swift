/// Who a search is for, which decides when it gets the one Stockfish.
///
/// Searches take turns. When one finishes, the waiting search with the highest priority
/// goes next, and searches of equal priority go in the order they were asked for. The
/// bot's move comes first because the player is waiting for it; the eval bar next,
/// because it's on screen; grades last, because they fill in quietly on the move list.
///
/// `Comparable` lets two priorities be compared with `<`, like numbers. An enum backed
/// by `Int` (`rawValue`) gives each case a number to compare by.
public enum SearchPriority: Int, Comparable, Sendable {
    case grading
    case evaluationBar
    case opponent

    public static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    /// Whether a search of this priority stops a `running` search, which then waits
    /// for another turn and starts over. Only the bot does, to a grade or the eval bar:
    /// the player is waiting for the bot's move, and both of those can start over after it.
    func interrupts(_ running: SearchPriority) -> Bool {
        self == .opponent && running != .opponent
    }

    /// Whether this search's answer can be shared with another search of the same
    /// position and settings. Never the bot's: it searches at other depths, with other
    /// line counts, or at reduced strength, and it shouldn't be handed anyone else's answer.
    var canShareResults: Bool {
        self != .opponent
    }
}

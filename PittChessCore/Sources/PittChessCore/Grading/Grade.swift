/// How good a played move was, judged by how much of the mover's chance of winning it
/// gave away. DESIGN.md §3 explains each grade; the cutoffs are in `GradingThresholds`.
public enum Grade: Sendable, Equatable, CaseIterable {
    /// The only good move: it lost almost nothing, and every other move was clearly worse.
    case great
    /// Lost little or nothing.
    case good
    /// Gave away a little.
    case inaccuracy
    /// Gave away a lot.
    case mistake
    /// Gave away the game, or most of it.
    case blunder
}

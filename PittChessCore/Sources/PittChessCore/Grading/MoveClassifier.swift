/// Turns the engine's scores into a grade. Pure math: scores in, grade out.
///
/// The engine's best move sets the bar. A move is judged by how much of the mover's
/// chance of winning it gave away compared with that best move (DESIGN.md §3).
public enum MoveClassifier {
    /// The grade for a move.
    ///
    /// - parameter mover: who played the move. Scores are from White's point of view,
    ///   so Black's moves are judged by Black's chance of winning instead.
    /// - parameter best: how good the position is after the engine's best move.
    /// - parameter secondBest: the same after its second-best move, or nil when there
    ///   was only one legal move.
    /// - parameter played: how good the position is after the move that was played.
    public static func grade(
        mover: Side, best: Evaluation, secondBest: Evaluation?, played: Evaluation
    ) -> Grade {
        let lead = secondBest.map {
            best.winPercent(for: mover) - $0.winPercent(for: mover)
        }
        return grade(
            winPercentLost: winPercentLost(mover: mover, best: best, played: played),
            leadOverSecondBest: lead)
    }

    /// How many points of the mover's winning chance the played move gave away, compared
    /// with the best move. Never below zero: two searches of different positions don't
    /// agree exactly, so the played move can score a hair better than the "best" one.
    public static func winPercentLost(mover: Side, best: Evaluation, played: Evaluation)
        -> Double
    {
        max(0, best.winPercent(for: mover) - played.winPercent(for: mover))
    }

    /// The grade for a move that lost `winPercentLost` points of the mover's winning
    /// chance, when the best move was `leadOverSecondBest` points better than the
    /// second best (nil when there was only one legal move).
    public static func grade(winPercentLost: Double, leadOverSecondBest: Double?) -> Grade {
        // `if let` inside a condition: only true when there was a second-best move.
        if winPercentLost <= GradingThresholds.greatMostLost, let leadOverSecondBest,
            leadOverSecondBest >= GradingThresholds.greatLeadOverSecondBest
        {
            return .great
        }
        if winPercentLost <= GradingThresholds.goodMostLost { return .good }
        if winPercentLost <= GradingThresholds.inaccuracyMostLost { return .inaccuracy }
        if winPercentLost <= GradingThresholds.mistakeMostLost { return .mistake }
        return .blunder
    }
}

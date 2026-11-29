import Observation
import PittChessCore

/// The engine's opinion of the position on the board, for the eval bar.
///
/// The view calls `update(for:)` whenever the board changes. If the board changes
/// again before the engine answers, SwiftUI cancels the old request, so the bar
/// only ever shows the position that's actually on screen.
///
/// The bar shows only the engine's finished answer, and each position keeps the
/// first finished answer it got, so going back to a move shows the same score again.
@Observable
final class AnalysisModel {
    /// How good the position is, from White's point of view.
    /// Nil until the first answer arrives. Between moves it keeps the last answer,
    /// so the bar slides to the new value instead of jumping back to the middle.
    private(set) var evaluation: Evaluation?

    /// The position `evaluation` belongs to, as FEN. When it doesn't match the board,
    /// the score is the previous position's and the header shows it faded.
    private(set) var evaluatedFEN: String?

    /// True if the engine couldn't start, for example because its network files are missing.
    private(set) var isUnavailable = false

    /// How far ahead the engine looks for the bar. The bar asks for the same search as
    /// the grader (`SharedSearch`), so the engine searches each position once for both.
    static let depth = SharedSearch.depth

    /// Most positions the cache remembers. A game is rarely more than 200 positions,
    /// so this covers several games; when it's full, it starts over.
    static let cacheLimit = 1_000

    private let analyzer: any PositionAnalyzer

    /// Finished scores, by position (FEN). Stockfish can score the same position a little
    /// differently each time, so a position that has been scored keeps its first score.
    private var finishedScores: [String: Evaluation] = [:]

    init(analyzer: any PositionAnalyzer) {
        self.analyzer = analyzer
    }

    /// True when `evaluation` is about the position `fen`, not an earlier one.
    func isCurrent(for fen: String) -> Bool {
        evaluatedFEN == fen
    }

    /// Asks the engine about `game`'s current position and updates `evaluation`.
    func update(for game: ChessGame) async {
        let fen = game.fen
        // Checkmate and draws need no engine: the rules already score them.
        // (After a resignation the engine still scores the position left on the board.)
        if let outcome = game.outcome, let evaluation = Evaluation(outcome: outcome) {
            show(evaluation, for: fen)
            return
        }
        // Seen this position before: show its score again without asking the engine.
        if let remembered = finishedScores[fen] {
            show(remembered, for: fen)
            return
        }

        do {
            try await analyzer.start()
        } catch {
            isUnavailable = true
            return
        }

        do {
            // The engine answers round by round as it looks deeper, and the early rounds
            // swing around. Keep only the last one; until then the bar shows the previous
            // score, faded. If the board changes, SwiftUI cancels this task: the loop
            // ends and the engine is told to stop.
            var latest: EngineAnalysis?
            let analyses = analyzer.analyses(
                fen: fen, depth: Self.depth, lineCount: SharedSearch.lineCount,
                priority: .evaluationBar)
            for try await analysis in analyses {
                // The board may have moved on while we waited; then this answer is stale.
                try Task.checkCancellation()
                latest = analysis
            }
            // A search stopped partway isn't finished, so it's neither shown nor kept.
            try Task.checkCancellation()
            guard let latest else { return }
            // If Stockfish took too long, its watchdog stops it early and the search
            // ends short of `depth`. That's still the best answer we have, so show it,
            // but don't keep it: the next visit looks again.
            if latest.depth >= Self.depth {
                remember(latest.evaluation, for: fen)
            }
            show(latest.evaluation, for: fen)
        } catch {
            // The board changed (cancelled), or this one search went wrong. Either way
            // the next move asks again; the last score stays, shown faded as out of date.
        }
    }

    private func remember(_ finishedScore: Evaluation, for fen: String) {
        if finishedScores.count >= Self.cacheLimit {
            finishedScores.removeAll()
        }
        finishedScores[fen] = finishedScore
    }

    private func show(_ newEvaluation: Evaluation, for fen: String) {
        evaluation = newEvaluation
        evaluatedFEN = fen
    }
}

extension AnalysisModel {
    /// A model that always gives the same answer, for previews.
    static func preview(showing evaluation: Evaluation) -> AnalysisModel {
        AnalysisModel(analyzer: FixedAnalyzer(evaluation: evaluation))
    }
}

/// A pretend engine that always gives the same answer, instantly.
private struct FixedAnalyzer: PositionAnalyzer {
    let evaluation: Evaluation

    func start() async throws {}

    func analyses(fen: String, depth: Int, lineCount: Int, priority: SearchPriority)
        -> AsyncThrowingStream<EngineAnalysis, any Error>
    {
        let (stream, continuation) = AsyncThrowingStream<EngineAnalysis, any Error>.makeStream()
        continuation.yield(EngineAnalysis(evaluation: evaluation, bestMove: nil, depth: depth))
        continuation.finish()
        return stream
    }
}

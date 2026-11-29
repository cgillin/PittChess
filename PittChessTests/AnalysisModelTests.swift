import PittChessCore
import Testing

@testable import PittChess

// AnalysisModel with pretend engines, so these run instantly without Stockfish.

/// Gives the same answers, round by round, for every position, and remembers what it
/// was asked.
private actor PretendAnalyzer: PositionAnalyzer {
    let answers: [EngineAnalysis]
    private(set) var askedFENs: [String] = []
    /// The depth, line count and priority of each search, in the order asked.
    private(set) var askedSettings: [SearchSettings] = []

    /// The bar's score each time the model asked for the next round, so a test can see
    /// what was on screen in the middle of a search. Only filled in for a watched model.
    private(set) var barWhileSearching: [Evaluation?] = []
    private var watchedModel: AnalysisModel?

    /// One answer per round: `(depth, evaluation)`.
    init(rounds: [(depth: Int, evaluation: Evaluation)]) {
        answers = rounds.map { EngineAnalysis(evaluation: $1, bestMove: "e2e4", depth: $0) }
    }

    /// Starts writing down the model's score during each search.
    func watch(_ model: AnalysisModel) {
        watchedModel = model
    }

    func start() async throws {}

    nonisolated func analyses(fen: String, depth: Int, lineCount: Int, priority: SearchPriority)
        -> AsyncThrowingStream<EngineAnalysis, any Error>
    {
        // `unfolding` hands out one round each time the model asks for the next one,
        // so the model has finished with a round before the next one arrives.
        let rounds = RoundCounter()
        let settings = SearchSettings(depth: depth, lineCount: lineCount, priority: priority)
        return AsyncThrowingStream {
            let round = await rounds.next()
            if round == 0 { await self.remember(fen, settings) }
            await self.lookAtTheBar()
            return round < self.answers.count ? self.answers[round] : nil
        }
    }

    private func remember(_ fen: String, _ settings: SearchSettings) {
        askedFENs.append(fen)
        askedSettings.append(settings)
    }

    private func lookAtTheBar() async {
        guard let watchedModel else { return }
        barWhileSearching.append(await watchedModel.evaluation)
    }
}

/// How a search was asked for.
private struct SearchSettings: Equatable {
    let depth: Int
    let lineCount: Int
    let priority: SearchPriority
}

/// Counts the rounds of one search.
private actor RoundCounter {
    private var count = 0

    /// The number of the round about to be handed out, starting at 0.
    func next() -> Int {
        defer { count += 1 }
        return count
    }
}

/// An engine that starts fine but whose search fails, like when Stockfish's answer
/// gets lost.
private struct FailingSearchAnalyzer: PositionAnalyzer {
    func start() async throws {}

    func analyses(fen: String, depth: Int, lineCount: Int, priority: SearchPriority)
        -> AsyncThrowingStream<EngineAnalysis, any Error>
    {
        AsyncThrowingStream { $0.finish(throwing: EngineError.noEvaluation) }
    }
}

/// An engine that can't start, like when its network files are missing.
private struct BrokenAnalyzer: PositionAnalyzer {
    func start() async throws {
        throw EngineError.missingNetworkFile("nn-1111cefa1111.nnue")
    }

    func analyses(fen: String, depth: Int, lineCount: Int, priority: SearchPriority)
        -> AsyncThrowingStream<EngineAnalysis, any Error>
    {
        AsyncThrowingStream { $0.finish(throwing: EngineError.notStarted) }
    }
}

@MainActor @Test func barEndsOnTheDeepestAnswer() async {
    let analyzer = PretendAnalyzer(rounds: [
        (5, .centipawns(10)), (8, .centipawns(25)), (12, .centipawns(35)),
    ])
    let model = AnalysisModel(analyzer: analyzer)

    await model.update(for: ChessGame())

    #expect(model.evaluation == .centipawns(35))
    #expect(await analyzer.askedFENs == [ChessGame().fen])
}

@MainActor @Test func barAsksForTheSearchItSharesWithTheGrader() async {
    // Same depth and line count as the grader, so the engine searches each position
    // once for both. It waits for the bot's move, but goes ahead of grades.
    let analyzer = PretendAnalyzer(rounds: [(12, .centipawns(35))])
    let model = AnalysisModel(analyzer: analyzer)

    await model.update(for: ChessGame())

    let shared = SearchSettings(
        depth: SharedSearch.depth, lineCount: SharedSearch.lineCount, priority: .evaluationBar)
    #expect(await analyzer.askedSettings == [shared])
}

@MainActor @Test func barWaitsForTheFinishedAnswer() async {
    // Round answers swing around as the engine looks deeper; showing them made the
    // bar flicker. Only the engine's last word should appear.
    let analyzer = PretendAnalyzer(rounds: [
        (5, .centipawns(10)), (8, .centipawns(-60)), (12, .centipawns(35)),
    ])
    let model = AnalysisModel(analyzer: analyzer)
    await analyzer.watch(model)

    await model.update(for: ChessGame())

    let barWhileSearching = await analyzer.barWhileSearching
    #expect(barWhileSearching.count == 4)  // Before each of 3 rounds, and before "done".
    #expect(barWhileSearching.allSatisfy { $0 == nil })
    #expect(model.evaluation == .centipawns(35))
}

@MainActor @Test func scoreRemembersWhichPositionItIsFor() async throws {
    let model = AnalysisModel(analyzer: PretendAnalyzer(rounds: [(12, .centipawns(35))]))
    var afterE4 = ChessGame()
    afterE4.move(
        from: try #require(BoardSquare(name: "e2")), to: try #require(BoardSquare(name: "e4")))

    await model.update(for: ChessGame())

    // Right after a move, the score on screen is still the previous position's.
    #expect(model.isCurrent(for: ChessGame().fen))
    #expect(!model.isCurrent(for: afterE4.fen))
}

@MainActor @Test func oneFailedSearchDoesNotMarkTheEngineUnavailable() async {
    let model = AnalysisModel(analyzer: FailingSearchAnalyzer())

    await model.update(for: ChessGame())

    #expect(!model.isUnavailable)
    #expect(model.evaluation == nil)
}

@MainActor @Test func checkmateNeedsNoEngine() async throws {
    // After Fool's Mate (1. f3 e5 2. g4 Qh4#), Black has won.
    var game = ChessGame()
    for (from, to) in [("f2", "f3"), ("e7", "e5"), ("g2", "g4"), ("d8", "h4")] {
        game.move(
            from: try #require(BoardSquare(name: from)), to: try #require(BoardSquare(name: to)))
    }
    let analyzer = PretendAnalyzer(rounds: [(12, .centipawns(0))])
    let model = AnalysisModel(analyzer: analyzer)

    await model.update(for: game)

    #expect(model.evaluation == .mate(winner: .black, moves: 0))
    #expect(await analyzer.askedFENs.isEmpty)
}

@MainActor @Test func engineThatCantStartMarksTheBarUnavailable() async {
    let model = AnalysisModel(analyzer: BrokenAnalyzer())

    await model.update(for: ChessGame())

    #expect(model.isUnavailable)
    #expect(model.evaluation == nil)
}

@MainActor @Test func cancelledRequestDoesNotChangeTheBar() async {
    let model = AnalysisModel(analyzer: PretendAnalyzer(rounds: [(12, .centipawns(500))]))
    let request = Task { await model.update(for: ChessGame()) }
    request.cancel()
    await request.value

    // The answer arrived after the board moved on, so it's thrown away.
    #expect(model.evaluation == nil)
    #expect(!model.isUnavailable)
}

@MainActor @Test func goingBackToAPositionReusesItsScore() async throws {
    // Stockfish can give the same position a slightly different score each time, so
    // a position that has been scored once keeps that score.
    let analyzer = PretendAnalyzer(rounds: [(12, .centipawns(35))])
    let model = AnalysisModel(analyzer: analyzer)
    var afterE4 = ChessGame()
    afterE4.move(
        from: try #require(BoardSquare(name: "e2")), to: try #require(BoardSquare(name: "e4")))

    await model.update(for: ChessGame())
    await model.update(for: afterE4)
    await model.update(for: ChessGame())

    #expect(await analyzer.askedFENs == [ChessGame().fen, afterE4.fen])
    #expect(model.isCurrent(for: ChessGame().fen))
    #expect(model.evaluation == .centipawns(35))
}

@MainActor @Test func cancelledSearchIsNotRemembered() async {
    let analyzer = PretendAnalyzer(rounds: [(12, .centipawns(500))])
    let model = AnalysisModel(analyzer: analyzer)
    let request = Task { await model.update(for: ChessGame()) }
    request.cancel()
    await request.value
    let searchesSoFar = await analyzer.askedFENs.count

    await model.update(for: ChessGame())

    // The unfinished search left nothing behind, so the engine is asked again.
    #expect(await analyzer.askedFENs.count == searchesSoFar + 1)
    #expect(model.evaluation == .centipawns(500))
}

@MainActor @Test func searchCutShortIsShownButNotRemembered() async {
    // If Stockfish takes too long, its watchdog stops it early and the search ends
    // normally, but shallower than asked. That score is the best we have, so it's
    // shown, but the next visit should look again instead of keeping it.
    let shallow = AnalysisModel.depth - 5
    let analyzer = PretendAnalyzer(rounds: [(5, .centipawns(10)), (shallow, .centipawns(210))])
    let model = AnalysisModel(analyzer: analyzer)

    await model.update(for: ChessGame())
    #expect(model.evaluation == .centipawns(210))
    #expect(model.isCurrent(for: ChessGame().fen))

    await model.update(for: ChessGame())

    #expect(await analyzer.askedFENs == [ChessGame().fen, ChessGame().fen])
}

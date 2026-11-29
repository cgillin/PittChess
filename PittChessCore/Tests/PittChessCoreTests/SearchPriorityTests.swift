import Testing

@testable import PittChessCore

// The shared Stockfish's queue and its shared searches, with the real engine. These
// count the searches sent to Stockfish, which works because `StockfishEngineTests` runs
// one test at a time.

/// Writes down the order searches finished in.
private actor FinishOrder {
    private(set) var names: [String] = []

    func add(_ name: String) {
        names.append(name)
    }
}

/// A signal that a search has started: Stockfish has sent its first round.
private func startSignal() -> (
    started: AsyncStream<Void>, onRound: @Sendable (EngineAnalysis) -> Void
) {
    let (stream, continuation) = AsyncStream<Void>.makeStream()
    return (stream, { _ in continuation.yield() })
}

extension StockfishEngineTests {
    /// Positions no other test uses, so nothing has been remembered about them yet.
    private static let scandinavian = "rnbqkbnr/ppp1pppp/8/3P4/8/8/PPPP1PPP/RNBQKBNR b KQkq - 0 2"
    private static let frenchAdvance =
        "rnbqkbnr/ppp2ppp/4p3/3pP3/3P4/8/PPP2PPP/RNBQKBNR b KQkq - 0 3"
    private static let caroKann = "rnbqkbnr/pp1ppppp/2p5/8/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2"
    /// Another position no other test shares a search of.
    private static let italianCastled =
        "r1bq1rk1/ppp2ppp/2np1n2/2b1p3/2B1P3/2NP1N2/PPP2PPP/R1BQ1RK1 w - - 0 7"
    /// A busy middlegame, slow enough to search deeply that other searches can arrive.
    private static let busyMiddlegame =
        "r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1"

    @Test func evalBarReusesTheGradersSearchOfThePosition() async throws {
        let engine = try await startedEngine()
        let graded = try await engine.rankedMoves(
            fen: Self.scandinavian, count: SharedSearch.lineCount, depth: SharedSearch.depth,
            priority: .grading)
        let searchesBefore = await engine.searchesSent

        var barAnswers: [EngineAnalysis] = []
        for try await answer in engine.analyses(
            fen: Self.scandinavian, depth: SharedSearch.depth, lineCount: SharedSearch.lineCount,
            priority: .evaluationBar)
        {
            barAnswers.append(answer)
        }

        #expect(await engine.searchesSent == searchesBefore, "Stockfish searched again")
        let bar = try #require(barAnswers.last)
        #expect(bar.candidates == graded)
        #expect(bar.depth >= SharedSearch.depth)
    }

    @Test func searchWithOtherSettingsIsNotShared() async throws {
        let engine = try await startedEngine()
        _ = try await engine.rankedMoves(
            fen: Self.frenchAdvance, count: 2, depth: SharedSearch.depth, priority: .grading)
        let searchesBefore = await engine.searchesSent

        _ = try await engine.rankedMoves(
            fen: Self.frenchAdvance, count: 1, depth: SharedSearch.depth, priority: .grading)
        _ = try await engine.rankedMoves(
            fen: Self.frenchAdvance, count: 2, depth: 8, priority: .grading)

        #expect(await engine.searchesSent == searchesBefore + 2)
    }

    @Test func botsSearchesAreNeverShared() async throws {
        // Even with the same settings as the shared search, the bot always asks
        // Stockfish itself, and nothing it finds is handed to anyone else.
        let engine = try await startedEngine()
        let searchesBefore = await engine.searchesSent

        _ = try await engine.rankedMoves(
            fen: Self.caroKann, count: SharedSearch.lineCount, depth: SharedSearch.depth,
            priority: .opponent)
        _ = try await engine.rankedMoves(
            fen: Self.caroKann, count: SharedSearch.lineCount, depth: SharedSearch.depth,
            priority: .opponent)
        _ = try await engine.rankedMoves(
            fen: Self.caroKann, count: SharedSearch.lineCount, depth: SharedSearch.depth,
            priority: .grading)

        #expect(await engine.searchesSent == searchesBefore + 3)
    }

    @Test func botGoesAheadOfGradesWaitingInLine() async throws {
        let engine = try await startedEngine()
        let order = FinishOrder()
        // A long bot search holds the engine (a bot doesn't interrupt another bot)
        // while the others line up: first a grade, then the bot.
        let (started, onRound) = startSignal()
        let longSearch = Task {
            try await engine.analyze(
                fen: Self.busyMiddlegame, depth: 30, priority: .opponent, onRound: onRound)
        }
        for await _ in started { break }

        let grade = Task {
            _ = try await engine.analyze(fen: ChessGame().fen, depth: 6, priority: .grading)
            await order.add("grade")
        }
        while await engine.waitingSearchCount < 1 { await Task.yield() }
        let bot = Task {
            _ = try await engine.analyze(fen: ChessGame().fen, depth: 6, priority: .opponent)
            await order.add("bot")
        }
        while await engine.waitingSearchCount < 2 { await Task.yield() }
        longSearch.cancel()

        try await grade.value
        try await bot.value
        _ = await longSearch.result
        #expect(await order.names == ["bot", "grade"])
    }

    @Test(arguments: [SearchPriority.grading, .evaluationBar])
    func botInterruptsARunningSearchWhichFinishesLater(_ interrupted: SearchPriority)
        async throws
    {
        // The player is waiting for the bot, so a running grade or eval bar search
        // stops, lets the bot go, then starts over.
        let engine = try await startedEngine()
        let order = FinishOrder()
        let (started, onRound) = startSignal()
        let running = Task {
            let analysis = try await engine.analyze(
                fen: Self.busyMiddlegame, depth: 16, lineCount: 2, priority: interrupted,
                onRound: onRound)
            await order.add("interrupted")
            return analysis
        }
        for await _ in started { break }

        let botAnalysis = try await engine.analyze(
            fen: ChessGame().fen, depth: 6, priority: .opponent)
        await order.add("bot")

        let finished = try await running.value
        #expect(await order.names == ["bot", "interrupted"])
        #expect(botAnalysis.bestMove != nil)
        // The interrupted search ran again, all the way down, so its answer is complete.
        #expect(finished.depth >= 16)
        #expect(finished.candidates.count == 2)
    }

    @Test func waitingSearchOfTheSamePositionIsAnsweredAsSoonAsTheSearchFinishes()
        async throws
    {
        // The eval bar is searching a position. A grade of another position lines up,
        // then a grade of the eval bar's position. The second grade doesn't wait for the
        // first: it gets the eval bar's answer the moment that search finishes.
        let engine = try await startedEngine()
        let order = FinishOrder()
        let searchesBefore = await engine.searchesSent
        let (started, onRound) = startSignal()
        let evalBar = Task {
            _ = try await engine.analyze(
                fen: Self.italianCastled, depth: SharedSearch.depth,
                lineCount: SharedSearch.lineCount, priority: .evaluationBar,
                sharesResult: true, onRound: onRound)
            await order.add("eval bar")
        }
        for await _ in started { break }

        let otherGrade = Task {
            _ = try await engine.analyze(
                fen: ChessGame().fen, depth: 6, priority: .grading)
            await order.add("other grade")
        }
        while await engine.waitingSearchCount < 1 { await Task.yield() }
        let sharedGrade = Task {
            let moves = try await engine.rankedMoves(
                fen: Self.italianCastled, count: SharedSearch.lineCount,
                depth: SharedSearch.depth, priority: .grading)
            await order.add("shared grade")
            return moves
        }
        while await engine.waitingSearchCount < 2 { await Task.yield() }

        try await evalBar.value
        let moves = try await sharedGrade.value
        try await otherGrade.value

        let names = await order.names
        let sharedIndex = try #require(names.firstIndex(of: "shared grade"))
        let otherIndex = try #require(names.firstIndex(of: "other grade"))
        #expect(sharedIndex < otherIndex, "The shared grade waited its turn: \(names)")
        #expect(moves.count == 2)
        // The eval bar and the other grade searched; the shared grade didn't.
        #expect(await engine.searchesSent == searchesBefore + 2)
    }
}

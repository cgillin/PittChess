import Testing

@testable import PittChessCore

// Grading a played move: asking the engine, then classifying. The first tests use a
// pretend engine with made-up scores (from White's point of view, as always). The last
// ones start the real Stockfish.

/// One question the grader asked the engine.
private struct Question: Equatable {
    let fen: String
    let count: Int
    let depth: Int
    let priority: SearchPriority
}

/// A pretend engine that answers from a list, and remembers what it was asked.
private actor PretendRanker: MoveRanker {
    private let answers: [String: [CandidateMove]]
    private(set) var questions: [Question] = []

    /// The positions it was asked about, in order.
    var askedAbout: [String] { questions.map(\.fen) }

    init(answers: [String: [CandidateMove]]) {
        self.answers = answers
    }

    func rankedMoves(fen: String, count: Int, depth: Int, priority: SearchPriority)
        async throws -> [CandidateMove]
    {
        questions.append(Question(fen: fen, count: count, depth: depth, priority: priority))
        return Array((answers[fen] ?? []).prefix(count))
    }
}

/// `game` after `engineMove`.
private func playing(_ engineMove: String, in game: ChessGame) throws -> ChessGame {
    var after = game
    let wasPlayed = after.move(engineMove: engineMove)
    try #require(wasPlayed)
    return after
}

@Test func moveFromTheEnginesTopTwoIsScoredWithoutAnotherSearch() async throws {
    let start = ChessGame()
    let ranker = PretendRanker(answers: [
        start.fen: [
            CandidateMove(move: "e2e4", evaluation: .centipawns(30)),
            CandidateMove(move: "d2d4", evaluation: .centipawns(25)),
        ]
    ])

    let grade = try await MoveGrader(ranker: ranker).grade(
        before: start, after: playing("d2d4", in: start))

    #expect(grade == .good)
    #expect(await ranker.askedAbout == [start.fen])
}

@Test func moveOutsideTheTopTwoIsScoredBySearchingTheNewPosition() async throws {
    let start = ChessGame()
    let afterF3 = try playing("f2f3", in: start)
    let ranker = PretendRanker(answers: [
        start.fen: [
            CandidateMove(move: "e2e4", evaluation: .centipawns(30)),
            CandidateMove(move: "d2d4", evaluation: .centipawns(25)),
        ],
        // Black's best answer to 1. f3, and how good it is for White.
        afterF3.fen: [CandidateMove(move: "e7e5", evaluation: .centipawns(-100))],
    ])

    let grade = try await MoveGrader(ranker: ranker).grade(before: start, after: afterF3)

    // From +30 to -100 for White: about 12% lost.
    #expect(grade == .mistake)
    #expect(await ranker.askedAbout == [start.fen, afterF3.fen])
}

@Test func bothPositionsAreAskedAboutWithTheSharedSearch() async throws {
    // The same search the eval bar asks for, so Stockfish can answer it once for both.
    // Grades wait behind the bot and the eval bar.
    let start = ChessGame()
    let afterF3 = try playing("f2f3", in: start)
    let ranker = PretendRanker(answers: [
        start.fen: [
            CandidateMove(move: "e2e4", evaluation: .centipawns(30)),
            CandidateMove(move: "d2d4", evaluation: .centipawns(25)),
        ],
        afterF3.fen: [
            CandidateMove(move: "e7e5", evaluation: .centipawns(-100)),
            CandidateMove(move: "d7d5", evaluation: .centipawns(-90)),
        ],
    ])

    _ = try await MoveGrader(ranker: ranker).grade(before: start, after: afterF3)

    let shared = { (fen: String) in
        Question(
            fen: fen, count: SharedSearch.lineCount, depth: SharedSearch.depth,
            priority: .grading)
    }
    #expect(await ranker.questions == [shared(start.fen), shared(afterF3.fen)])
}

@Test func moveOutsideTheTopTwoIsScoredByTheBestReplyNotTheSecond() async throws {
    // The search of the new position lists two replies. The move is judged by the best
    // one: Black answers 1. f3 with e5, so White is -100, not -40.
    let start = ChessGame()
    let afterF3 = try playing("f2f3", in: start)
    let ranker = PretendRanker(answers: [
        start.fen: [
            CandidateMove(move: "e2e4", evaluation: .centipawns(30)),
            CandidateMove(move: "d2d4", evaluation: .centipawns(25)),
        ],
        afterF3.fen: [
            CandidateMove(move: "e7e5", evaluation: .centipawns(-100)),
            CandidateMove(move: "a7a6", evaluation: .centipawns(-40)),
        ],
    ])

    let grade = try await MoveGrader(ranker: ranker).grade(before: start, after: afterF3)

    #expect(grade == .mistake)
}

@Test func checkmateIsScoredByTheRulesNotTheEngine() async throws {
    // 1. f3 e5 2. g4, and Black can mate with Qh4. This pretend engine missed it, so
    // the mate isn't in its top two; the rules still know it's checkmate.
    let before = try #require(
        ChessGame(fen: "rnbqkbnr/pppp1ppp/8/4p3/6P1/5P2/PPPPP2P/RNBQKBNR b KQkq - 0 2"))
    let ranker = PretendRanker(answers: [
        before.fen: [
            CandidateMove(move: "b8c6", evaluation: .centipawns(-50)),
            CandidateMove(move: "g8f6", evaluation: .centipawns(-40)),
        ]
    ])

    let grade = try await MoveGrader(ranker: ranker).grade(
        before: before, after: playing("d8h4", in: before))

    #expect(grade == .good)
    #expect(await ranker.askedAbout == [before.fen])
}

@Test func onlyGoodMoveIsGreat() async throws {
    // Made-up scores after 1. e4: Black's best reply keeps it level, and the next best
    // gives White three pawns' worth.
    let afterE4 = try playing("e2e4", in: ChessGame())
    let ranker = PretendRanker(answers: [
        afterE4.fen: [
            CandidateMove(move: "e7e5", evaluation: .centipawns(0)),
            CandidateMove(move: "c7c5", evaluation: .centipawns(300)),
        ]
    ])

    let grade = try await MoveGrader(ranker: ranker).grade(
        before: afterE4, after: playing("e7e5", in: afterE4))

    #expect(grade == .great)
}

@Test func positionWithNoMovesCantBeGraded() async throws {
    // The pretend engine has nothing to say about any position.
    let start = ChessGame()
    let ranker = PretendRanker(answers: [:])

    await #expect(throws: EngineError.noEvaluation) {
        try await MoveGrader(ranker: ranker).grade(
            before: start, after: playing("e2e4", in: start))
    }
}

// MARK: - With the real Stockfish

extension StockfishEngineTests {
    /// White's queen on d4 is attacked by Black's pawn on e5.
    private static let queenAttackedByPawn = "4k3/8/8/4p3/3Q4/8/8/4K3 w - - 0 1"

    @Test func leavingTheQueenToBeTakenIsABlunder() async throws {
        let before = try #require(ChessGame(fen: Self.queenAttackedByPawn))
        let grader = try await MoveGrader(ranker: startedEngine())

        let grade = try await grader.grade(before: before, after: playing("e1d1", in: before))

        #expect(grade == .blunder)
    }

    @Test func savingTheQueenIsGood() async throws {
        // Taking the pawn with check wins easily, but so do other queen moves, so it's
        // good rather than great.
        let before = try #require(ChessGame(fen: Self.queenAttackedByPawn))
        let grader = try await MoveGrader(ranker: startedEngine())

        let grade = try await grader.grade(before: before, after: playing("d4e5", in: before))

        #expect(grade == .good)
    }
}

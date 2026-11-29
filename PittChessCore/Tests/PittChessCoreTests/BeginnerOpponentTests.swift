import Testing

@testable import PittChessCore

// The beginner bot's choices, without starting Stockfish. Scores are made up but
// shaped like Stockfish's: White to move, best first, from White's point of view.

private let style = BeginnerStyle(
    rating: 500, lineCount: 4, depth: 6, bestMoveChance: 0.25, ordinaryMoveLoss: 10,
    blunderChance: 0.20)

/// White's top moves in a quiet position: one best, two close behind, and one that
/// leaves a piece hanging.
private let whiteMoves = [
    CandidateMove(move: "g1f3", evaluation: .centipawns(40)),
    CandidateMove(move: "e2e4", evaluation: .centipawns(30)),
    CandidateMove(move: "d2d4", evaluation: .centipawns(20)),
    CandidateMove(move: "f2f3", evaluation: .centipawns(-300)),
]

/// After 1. e4: Black to move.
private let afterE4 = "rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1"

/// After 1. e4 e5: White to move.
private let afterE4E5 = "rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2"

/// The moves that count as `kind`, without their weights.
private func moves(
    _ kind: BeginnerMoveKind, _ candidates: [CandidateMove], fen: String = ChessGame().fen,
    style: BeginnerStyle = style
) throws -> [String] {
    let game = try #require(ChessGame(fen: fen))
    return BeginnerMovePicker.choices(for: kind, from: candidates, in: game, style: style)
        .map(\.move)
}

// MARK: - Which kind of move

@Test func lowRollIsABlunder() {
    #expect(BeginnerMovePicker.kind(forRoll: 0, style: style) == .blunder)
    #expect(BeginnerMovePicker.kind(forRoll: 0.199, style: style) == .blunder)
}

@Test func rollAtTheBlunderChanceIsTheBestMove() {
    // The boundary belongs to the next slice up.
    #expect(BeginnerMovePicker.kind(forRoll: 0.20, style: style) == .best)
}

@Test func rollPastBlunderAndBestSlicesIsOrdinary() {
    #expect(BeginnerMovePicker.kind(forRoll: 0.449, style: style) == .best)
    #expect(BeginnerMovePicker.kind(forRoll: 0.45, style: style) == .ordinary)
    #expect(BeginnerMovePicker.kind(forRoll: 0.999, style: style) == .ordinary)
}

// MARK: - Which moves count as that kind

@Test func bestMoveIsStockfishsFavorite() throws {
    #expect(try moves(.best, whiteMoves) == ["g1f3"])
}

@Test func ordinaryMovesAreTheOnesCloseToTheBest() throws {
    #expect(try moves(.ordinary, whiteMoves) == ["g1f3", "e2e4", "d2d4"])
}

@Test func blunderLeavesThePieceHanging() throws {
    #expect(try moves(.blunder, whiteMoves) == ["f2f3"])
}

@Test func moveLosingExactlyTheOrdinaryLimitIsOrdinary() throws {
    // Set the limit to exactly what a2a3 gives up; it's still an ordinary move.
    let best = Evaluation.centipawns(0)
    let worse = Evaluation.centipawns(-120)
    let limitStyle = BeginnerStyle(
        rating: 500, lineCount: 2, depth: 6, bestMoveChance: 0,
        ordinaryMoveLoss: best.whiteWinPercent - worse.whiteWinPercent, blunderChance: 0)
    let candidates = [
        CandidateMove(move: "e2e4", evaluation: best),
        CandidateMove(move: "a2a3", evaluation: worse),
    ]

    #expect(try moves(.ordinary, candidates, style: limitStyle) == ["e2e4", "a2a3"])
}

@Test func withNoBlunderAvailableTheBotPlaysAnOrdinaryMove() throws {
    let closeMoves = Array(whiteMoves.prefix(3))
    #expect(try moves(.blunder, closeMoves) == ["g1f3", "e2e4", "d2d4"])
}

@Test func blackJudgesMovesFromBlacksPointOfView() throws {
    // Black to move. Scores are from White's side, so lower is better for Black.
    let blackMoves = [
        CandidateMove(move: "g8f6", evaluation: .centipawns(-20)),
        CandidateMove(move: "e7e5", evaluation: .centipawns(-10)),
        CandidateMove(move: "f7f6", evaluation: .centipawns(300)),
    ]
    #expect(try moves(.best, blackMoves, fen: afterE4) == ["g8f6"])
    #expect(try moves(.blunder, blackMoves, fen: afterE4) == ["f7f6"])
}

@Test func missingAMateIsABlunder() throws {
    // White has mate in 2. Anything else gives up a sure win.
    let candidates = [
        CandidateMove(move: "d1h5", evaluation: .mate(winner: .white, moves: 2)),
        CandidateMove(move: "b1c3", evaluation: .centipawns(150)),
    ]
    #expect(try moves(.blunder, candidates, fen: afterE4E5) == ["b1c3"])
}

@Test func noCandidatesMeansNoMove() {
    var generator = SystemRandomNumberGenerator()
    let move = BeginnerMovePicker.chooseMove(
        from: [], in: ChessGame(), style: style, using: &generator)
    #expect(move == nil)
}

@Test func chosenMoveIsAlwaysOneStockfishListed() {
    var generator = SystemRandomNumberGenerator()
    let listed = Set(whiteMoves.map(\.move))
    for _ in 0..<200 {
        let move = BeginnerMovePicker.chooseMove(
            from: whiteMoves, in: ChessGame(), style: style, using: &generator)
        #expect(move.map(listed.contains) == true)
    }
}

// MARK: - Instincts

@Test func bestOrdinaryMoveHasFullWeight() {
    #expect(BeginnerMovePicker.closeness(loss: 0, style: style) == 1)
}

@Test func moveAtTheOrdinaryLimitHasTheLowestWeight() {
    let weight = BeginnerMovePicker.closeness(loss: style.ordinaryMoveLoss, style: style)
    #expect(weight == BeginnerStyle.farthestOrdinaryMoveWeight)
}

@Test func moveHalfwayToTheLimitIsWeightedHalfwayBetween() {
    let weight = BeginnerMovePicker.closeness(loss: style.ordinaryMoveLoss / 2, style: style)
    #expect(abs(weight - (1 + BeginnerStyle.farthestOrdinaryMoveWeight) / 2) < 0.000_1)
}

@Test func plainMoveHasNoInstinct() {
    #expect(BeginnerMovePicker.instinctWeight(MoveTraits()) == 1)
}

@Test func capturingIsMoreTempting() {
    let weight = BeginnerMovePicker.instinctWeight(MoveTraits(isCapture: true))
    #expect(weight == BeginnerStyle.captureBonus)
}

@Test func captureWithCheckIsTemptingTwice() {
    let weight = BeginnerMovePicker.instinctWeight(MoveTraits(isCapture: true, givesCheck: true))
    #expect(weight == BeginnerStyle.captureBonus * BeginnerStyle.checkBonus)
}

@Test func aimlessKingMoveIsLessTempting() {
    let weight = BeginnerMovePicker.instinctWeight(MoveTraits(isKingWalk: true))
    #expect(weight == BeginnerStyle.kingWalkPenalty)
}

@Test func makingABishopInsteadOfAQueenIsRare() {
    let weight = BeginnerMovePicker.instinctWeight(MoveTraits(isUnderpromotion: true))
    #expect(weight == BeginnerStyle.underpromotionPenalty)
}

@Test func winningBotAlmostAlwaysMakesAQueen() throws {
    // White's pawn promotes while far ahead: all four promotions win, so they score
    // about the same. The queen should still be the bot's overwhelming choice.
    let game = try #require(ChessGame(fen: "8/4P3/8/8/8/8/k7/4K3 w - - 0 1"))
    let candidates = ["q", "r", "b", "n"].map {
        CandidateMove(move: "e7e8" + $0, evaluation: .centipawns(1500))
    }
    let chances = BeginnerMovePicker.moveChances(
        from: candidates, in: game, style: BeginnerStyle.closest(toRating: 250))
    let queen = try #require(chances["e7e8q"])
    #expect(queen > 0.85)
}

@Test func takingTheFreeKnightOutweighsWalkingTheKing() throws {
    // 1. e4 Nc6 2. d4 Nxd4?: Qxd4 wins the knight. Like the Rookie game where the bot
    // walked its king instead.
    let fen = "r1bqkbnr/pppppppp/8/8/3nP3/8/PPP2PPP/RNBQKBNR w KQkq - 0 3"
    let game = try #require(ChessGame(fen: fen))
    let candidates = [
        CandidateMove(move: "d1d4", evaluation: .centipawns(60)),
        CandidateMove(move: "g1f3", evaluation: .centipawns(0)),
        CandidateMove(move: "e1d2", evaluation: .centipawns(0)),
    ]
    let looseStyle = BeginnerStyle(
        rating: 250, lineCount: 3, depth: 6, bestMoveChance: 0, ordinaryMoveLoss: 25,
        blunderChance: 0)

    let weighted = BeginnerMovePicker.choices(
        for: .ordinary, from: candidates, in: game, style: looseStyle)
    let weights = Dictionary(uniqueKeysWithValues: weighted.map { ($0.move, $0.weight) })

    let capture = try #require(weights["d1d4"])
    let knightMove = try #require(weights["g1f3"])
    let kingWalk = try #require(weights["e1d2"])
    #expect(capture > knightMove)
    #expect(knightMove > kingWalk)
}

@Test func blunderingByTakingADefendedPawnIsTempting() throws {
    // 1. e4 e5 2. Qh5 Nc6: Qxe5+?? looks greedy but the knight takes the queen.
    let fen = "r1bqkbnr/pppp1ppp/2n5/4p2Q/4P3/8/PPPP1PPP/RNB1KBNR w KQkq - 2 3"
    let game = try #require(ChessGame(fen: fen))
    let candidates = [
        CandidateMove(move: "f1c4", evaluation: .centipawns(20)),
        CandidateMove(move: "h5e5", evaluation: .centipawns(-800)),
        CandidateMove(move: "a2a3", evaluation: .centipawns(-700)),
    ]
    let weighted = BeginnerMovePicker.choices(
        for: .blunder, from: candidates, in: game, style: style)
    let weights = Dictionary(uniqueKeysWithValues: weighted.map { ($0.move, $0.weight) })

    let greedy = try #require(weights["h5e5"])
    let quiet = try #require(weights["a2a3"])
    #expect(greedy > quiet)
}

@Test func moveChancesAddUpToOne() throws {
    let chances = BeginnerMovePicker.moveChances(from: whiteMoves, in: ChessGame(), style: style)
    let total = chances.values.reduce(0, +)
    #expect(abs(total - 1) < 0.000_1)
}

@Test func moveChancesMatchEachKindsShare() throws {
    // Only f2f3 is a blunder, so it gets the whole blunder share and nothing else.
    let chances = BeginnerMovePicker.moveChances(from: whiteMoves, in: ChessGame(), style: style)
    let hangingMove = try #require(chances["f2f3"])
    #expect(abs(hangingMove - style.blunderChance) < 0.000_1)
    let best = try #require(chances["g1f3"])
    let second = try #require(chances["e2e4"])
    #expect(best > second)
}

// MARK: - Picking by weight

private let weighted = [
    WeightedMove(move: "a", weight: 1),
    WeightedMove(move: "b", weight: 3),
]

@Test func pointsInTheFirstMovesShareChooseIt() {
    #expect(BeginnerMovePicker.pick(from: weighted, at: 0) == "a")
    #expect(BeginnerMovePicker.pick(from: weighted, at: 0.999) == "a")
}

@Test func pointAtTheEdgeBelongsToTheNextMove() {
    #expect(BeginnerMovePicker.pick(from: weighted, at: 1) == "b")
    #expect(BeginnerMovePicker.pick(from: weighted, at: 3.999) == "b")
}

@Test func pointPastTheEndChoosesTheLastMove() {
    #expect(BeginnerMovePicker.pick(from: weighted, at: 4) == "b")
}

@Test func nothingToPickFromChoosesNothing() {
    #expect(BeginnerMovePicker.pick(from: [], at: 0) == nil)
}

// MARK: - Levels

@Test func levelsGetStrongerAsTheRatingGoesUp() {
    let levels = BeginnerStyle.levels
    for (weaker, stronger) in zip(levels, levels.dropFirst()) {
        #expect(weaker.rating < stronger.rating)
        #expect(weaker.bestMoveChance < stronger.bestMoveChance)
        #expect(weaker.blunderChance > stronger.blunderChance)
        #expect(weaker.ordinaryMoveLoss > stronger.ordinaryMoveLoss)
    }
}

@Test func everyLevelsOddsAddUpToAtMostOne() {
    for level in BeginnerStyle.levels {
        #expect(level.bestMoveChance + level.blunderChance <= 1)
        #expect(level.lineCount > 1)
    }
}

@Test func weakerLevelsNeverLookFurtherAheadThanStrongerOnes() {
    let levels = BeginnerStyle.levels
    for (weaker, stronger) in zip(levels, levels.dropFirst()) {
        #expect(weaker.depth <= stronger.depth)
    }
}

@Test func weakestLevelLooksLessFarAheadThanTheStrongest() throws {
    // The weakest levels save time with a shallower search; the strongest keeps the
    // deeper one, to sit just below Stockfish's own weakest level.
    let weakest = try #require(BeginnerStyle.levels.first)
    let strongest = try #require(BeginnerStyle.levels.last)
    #expect(weakest.depth < strongest.depth)
}

@Test func beginnerLevelsStopBelowStockfishsLowestRating() throws {
    let strongest = try #require(BeginnerStyle.levels.last)
    #expect(strongest.rating < EngineStrength.lowestRating)
}

@Test func ratingBetweenLevelsUsesTheClosestOne() {
    #expect(BeginnerStyle.closest(toRating: 600).rating == 500)
    #expect(BeginnerStyle.closest(toRating: 100).rating == 250)
    #expect(BeginnerStyle.closest(toRating: 1300).rating == 1200)
}

// MARK: - The opponent

/// Answers with fixed moves, instantly, and remembers what it was asked.
private actor PretendRanker: MoveRanker {
    let moves: [CandidateMove]
    private(set) var countsAsked: [Int] = []
    private(set) var prioritiesAsked: [SearchPriority] = []
    private(set) var depthsAsked: [Int] = []

    init(moves: [CandidateMove]) { self.moves = moves }

    func rankedMoves(fen: String, count: Int, depth: Int, priority: SearchPriority)
        async throws -> [CandidateMove]
    {
        countsAsked.append(count)
        prioritiesAsked.append(priority)
        depthsAsked.append(depth)
        return Array(moves.prefix(count))
    }
}

@Test func beginnerOpponentThatAlwaysPlaysBestPlaysStockfishsFavorite() async throws {
    let alwaysBest = BeginnerStyle(
        rating: 1000, lineCount: 4, depth: 6, bestMoveChance: 1, ordinaryMoveLoss: 10,
        blunderChance: 0)
    let ranker = PretendRanker(moves: whiteMoves)
    let opponent = BeginnerOpponent(ranker: ranker, style: alwaysBest)

    let move = try await opponent.chooseMove(in: ChessGame())

    #expect(move == "g1f3")
    #expect(await ranker.countsAsked == [4])
    // The player is waiting for the bot, so its search goes first.
    #expect(await ranker.prioritiesAsked == [.opponent])
}

@Test func beginnerOpponentAsksForItsLevelsDepth() async throws {
    for level in BeginnerStyle.levels {
        let ranker = PretendRanker(moves: whiteMoves)
        let opponent = BeginnerOpponent(ranker: ranker, style: level)

        _ = try await opponent.chooseMove(in: ChessGame())

        #expect(await ranker.depthsAsked == [level.depth])
    }
}

@Test func beginnerOpponentHasNoMoveWhenStockfishListsNone() async throws {
    let opponent = BeginnerOpponent(ranker: PretendRanker(moves: []), rating: 500)
    await #expect(throws: EngineError.noMove) {
        try await opponent.chooseMove(in: ChessGame())
    }
}

@Test func beginnerOpponentUsesTheClosestLevelsRating() {
    let opponent = BeginnerOpponent(ranker: PretendRanker(moves: []), rating: 480)
    #expect(opponent.rating == 500)
}

@Test func lowRatingsGetTheBeginnerBot() {
    #expect(makeOpponent(rating: 250, engine: StockfishEngine()) is BeginnerOpponent)
    #expect(makeOpponent(rating: 1200, engine: StockfishEngine()) is BeginnerOpponent)
}

@Test func ratingsStockfishSupportsGetStockfish() {
    let lowest = EngineStrength.lowestRating
    #expect(makeOpponent(rating: lowest, engine: StockfishEngine()) is StockfishOpponent)
    #expect(makeOpponent(rating: 1800, engine: StockfishEngine()) is StockfishOpponent)
}

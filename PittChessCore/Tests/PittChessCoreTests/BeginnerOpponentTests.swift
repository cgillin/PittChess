import Testing

@testable import PittChessCore

// The beginner bot's choices, without starting Stockfish. Scores are made up but
// shaped like Stockfish's: White to move, best first, from White's point of view.

private let style = BeginnerStyle(
    rating: 500, lineCount: 4, bestMoveChance: 0.25, ordinaryMoveLoss: 10,
    blunderChance: 0.20)

/// White's top moves in a quiet position: one best, two close behind, and one that
/// leaves a piece hanging.
private let whiteMoves = [
    CandidateMove(move: "g1f3", evaluation: .centipawns(40)),
    CandidateMove(move: "e2e4", evaluation: .centipawns(30)),
    CandidateMove(move: "d2d4", evaluation: .centipawns(20)),
    CandidateMove(move: "f2f3", evaluation: .centipawns(-300)),
]

private func blunderChoices(_ candidates: [CandidateMove], mover: Side) -> [String] {
    BeginnerMovePicker.choices(for: .blunder, from: candidates, mover: mover, style: style)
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

@Test func bestMoveIsStockfishsFavorite() {
    let moves = BeginnerMovePicker.choices(
        for: .best, from: whiteMoves, mover: .white, style: style)
    #expect(moves == ["g1f3"])
}

@Test func ordinaryMovesAreTheOnesCloseToTheBest() {
    let moves = BeginnerMovePicker.choices(
        for: .ordinary, from: whiteMoves, mover: .white, style: style)
    #expect(moves == ["g1f3", "e2e4", "d2d4"])
}

@Test func blunderLeavesThePieceHanging() {
    #expect(blunderChoices(whiteMoves, mover: .white) == ["f2f3"])
}

@Test func moveLosingExactlyTheOrdinaryLimitIsOrdinary() {
    // Set the limit to exactly what a2a3 gives up; it's still an ordinary move.
    let best = Evaluation.centipawns(0)
    let worse = Evaluation.centipawns(-120)
    let limitStyle = BeginnerStyle(
        rating: 500, lineCount: 2, bestMoveChance: 0,
        ordinaryMoveLoss: best.whiteWinPercent - worse.whiteWinPercent, blunderChance: 0)
    let candidates = [
        CandidateMove(move: "e2e4", evaluation: best),
        CandidateMove(move: "a2a3", evaluation: worse),
    ]

    let moves = BeginnerMovePicker.choices(
        for: .ordinary, from: candidates, mover: .white, style: limitStyle)
    #expect(moves == ["e2e4", "a2a3"])
}

@Test func withNoBlunderAvailableTheBotPlaysAnOrdinaryMove() {
    let closeMoves = Array(whiteMoves.prefix(3))
    #expect(blunderChoices(closeMoves, mover: .white) == ["g1f3", "e2e4", "d2d4"])
}

@Test func blackJudgesMovesFromBlacksPointOfView() {
    // Black to move. Scores are from White's side, so lower is better for Black.
    let blackMoves = [
        CandidateMove(move: "g8f6", evaluation: .centipawns(-20)),
        CandidateMove(move: "e7e5", evaluation: .centipawns(-10)),
        CandidateMove(move: "f7f6", evaluation: .centipawns(300)),
    ]
    let best = BeginnerMovePicker.choices(
        for: .best, from: blackMoves, mover: .black, style: style)
    #expect(best == ["g8f6"])
    #expect(blunderChoices(blackMoves, mover: .black) == ["f7f6"])
}

@Test func missingAMateIsABlunder() {
    // White has mate in 2. Anything else gives up a sure win.
    let candidates = [
        CandidateMove(move: "d1h5", evaluation: .mate(winner: .white, moves: 2)),
        CandidateMove(move: "b1c3", evaluation: .centipawns(150)),
    ]
    #expect(blunderChoices(candidates, mover: .white) == ["b1c3"])
}

@Test func noCandidatesMeansNoMove() {
    var generator = SystemRandomNumberGenerator()
    let move = BeginnerMovePicker.chooseMove(
        from: [], mover: .white, style: style, using: &generator)
    #expect(move == nil)
}

@Test func chosenMoveIsAlwaysOneStockfishListed() {
    var generator = SystemRandomNumberGenerator()
    let listed = Set(whiteMoves.map(\.move))
    for _ in 0..<200 {
        let move = BeginnerMovePicker.chooseMove(
            from: whiteMoves, mover: .white, style: style, using: &generator)
        #expect(move.map(listed.contains) == true)
    }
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

    init(moves: [CandidateMove]) { self.moves = moves }

    func rankedMoves(fen: String, count: Int, depth: Int) async throws -> [CandidateMove] {
        countsAsked.append(count)
        return Array(moves.prefix(count))
    }
}

@Test func beginnerOpponentThatAlwaysPlaysBestPlaysStockfishsFavorite() async throws {
    let alwaysBest = BeginnerStyle(
        rating: 1000, lineCount: 4, bestMoveChance: 1, ordinaryMoveLoss: 10,
        blunderChance: 0)
    let ranker = PretendRanker(moves: whiteMoves)
    let opponent = BeginnerOpponent(ranker: ranker, style: alwaysBest)

    let move = try await opponent.chooseMove(in: ChessGame())

    #expect(move == "g1f3")
    #expect(await ranker.countsAsked == [4])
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

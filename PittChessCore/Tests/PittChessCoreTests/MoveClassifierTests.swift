import PittChessCore
import Testing

// Turning "how much did this move cost?" into a grade. DESIGN.md §3.

// MARK: - The edge of each threshold

@Test func losingNothingIsGood() {
    #expect(MoveClassifier.grade(winPercentLost: 0, leadOverSecondBest: nil) == .good)
}

@Test func onlyGoodMoveAtTheGreatEdgeIsGreat() {
    // Lost exactly 2%, and the next-best move was exactly 10% worse.
    let grade = MoveClassifier.grade(winPercentLost: 2, leadOverSecondBest: 10)
    #expect(grade == .great)
}

@Test func losingJustOverTwoPercentIsNotGreat() {
    #expect(MoveClassifier.grade(winPercentLost: 2.01, leadOverSecondBest: 30) == .good)
}

@Test func bestMoveIsNotGreatWhenAnotherMoveWasAlmostAsGood() {
    #expect(MoveClassifier.grade(winPercentLost: 0, leadOverSecondBest: 9.99) == .good)
}

@Test func forcedMoveIsNotGreat() {
    // With only one legal move there's no second-best move, and no choice to praise.
    #expect(MoveClassifier.grade(winPercentLost: 0, leadOverSecondBest: nil) == .good)
}

@Test func losingFivePercentIsStillGood() {
    #expect(MoveClassifier.grade(winPercentLost: 5, leadOverSecondBest: nil) == .good)
}

@Test func losingJustOverFivePercentIsAnInaccuracy() {
    #expect(MoveClassifier.grade(winPercentLost: 5.01, leadOverSecondBest: nil) == .inaccuracy)
}

@Test func losingTenPercentIsStillAnInaccuracy() {
    #expect(MoveClassifier.grade(winPercentLost: 10, leadOverSecondBest: nil) == .inaccuracy)
}

@Test func losingJustOverTenPercentIsAMistake() {
    #expect(MoveClassifier.grade(winPercentLost: 10.01, leadOverSecondBest: nil) == .mistake)
}

@Test func losingTwentyPercentIsStillAMistake() {
    #expect(MoveClassifier.grade(winPercentLost: 20, leadOverSecondBest: nil) == .mistake)
}

@Test func losingJustOverTwentyPercentIsABlunder() {
    #expect(MoveClassifier.grade(winPercentLost: 20.01, leadOverSecondBest: nil) == .blunder)
}

// MARK: - Whose point of view

@Test func blackThrowingAwayAWinningPositionIsABlunder() {
    // Scores are from White's point of view, so -150 is good for Black and +300 is bad.
    // Judged from White's side by mistake, this would look like a great move.
    let grade = MoveClassifier.grade(
        mover: .black, best: .centipawns(-150), secondBest: nil, played: .centipawns(300))
    #expect(grade == .blunder)
}

@Test func blackKeepingTheirLeadIsGood() {
    // Judged from White's side by mistake, Black's lead growing would look like a blunder.
    let grade = MoveClassifier.grade(
        mover: .black, best: .centipawns(-150), secondBest: nil, played: .centipawns(-160))
    #expect(grade == .good)
}

@Test func whiteDroppingAPawnInAnEvenPositionIsAMistake() {
    // From +30 to -100: about 52.8% down to 40.9%, a loss of about 12%.
    let grade = MoveClassifier.grade(
        mover: .white, best: .centipawns(30), secondBest: nil, played: .centipawns(-100))
    #expect(grade == .mistake)
}

@Test func playedMoveScoredBetterThanTheBestLosesNothing() {
    // Two searches of different positions don't agree exactly, so the played move can
    // come out slightly ahead of the "best" one. That counts as losing nothing.
    let lost = MoveClassifier.winPercentLost(
        mover: .white, best: .centipawns(30), played: .centipawns(45))
    #expect(lost == 0)
}

// MARK: - Mate scores

@Test func lettingTheOpponentMateIsABlunder() {
    let grade = MoveClassifier.grade(
        mover: .white, best: .centipawns(50), secondBest: nil,
        played: .mate(winner: .black, moves: 2))
    #expect(grade == .blunder)
}

@Test func missingAForcedMateForASmallEdgeIsABlunder() {
    // A sure win (100%) traded for a one-pawn edge (about 59%).
    let grade = MoveClassifier.grade(
        mover: .white, best: .mate(winner: .white, moves: 3), secondBest: nil,
        played: .centipawns(100))
    #expect(grade == .blunder)
}

@Test func slowerMateIsStillGood() {
    // Mate in 5 instead of mate in 2 still wins for sure.
    let grade = MoveClassifier.grade(
        mover: .white, best: .mate(winner: .white, moves: 2), secondBest: nil,
        played: .mate(winner: .white, moves: 5))
    #expect(grade == .good)
}

@Test func alreadyLostPositionCantGetWorse() {
    // Black mates either way, so White's move costs nothing.
    let grade = MoveClassifier.grade(
        mover: .white, best: .mate(winner: .black, moves: 3), secondBest: nil,
        played: .mate(winner: .black, moves: 1))
    #expect(grade == .good)
}

@Test func onlyMoveThatSavesTheGameIsGreat() {
    // The best move keeps it level; the next best loses three pawns' worth.
    let grade = MoveClassifier.grade(
        mover: .white, best: .centipawns(0), secondBest: .centipawns(-300),
        played: .centipawns(0))
    #expect(grade == .great)
}

@Test func onlyMateIsGreatForBlack() {
    // Black's best move mates; the next best is merely good for Black.
    let grade = MoveClassifier.grade(
        mover: .black, best: .mate(winner: .black, moves: 0),
        secondBest: .centipawns(-100), played: .mate(winner: .black, moves: 0))
    #expect(grade == .great)
}

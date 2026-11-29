import PittChessCore
import Testing

@testable import PittChess

// Moves getting grades, with a pretend engine so no Stockfish is needed.
// `@MainActor` because the app's code runs on the main thread by default.

/// A pretend engine that likes 1. e4 and 1. d4 about equally, and knows nothing else.
private struct PretendRanker: MoveRanker {
    func rankedMoves(fen: String, count: Int, depth: Int, priority: SearchPriority)
        async throws -> [CandidateMove]
    {
        guard fen == ChessGame().fen else { return [] }
        return [
            CandidateMove(move: "e2e4", evaluation: .centipawns(30)),
            CandidateMove(move: "d2d4", evaluation: .centipawns(25)),
        ]
    }
}

/// A bot that always opens with 1. e4.
private struct KingsPawnOpponent: Opponent {
    let rating = 1400

    func chooseMove(in game: ChessGame) async throws -> String {
        "e2e4"
    }
}

@MainActor private func gradedModel(setup: GameSetup = .passAndPlay) -> GameModel {
    GameModel(
        setup: setup, botThinkingTime: .zero, makeOpponent: { _ in KingsPawnOpponent() },
        grader: MoveGrader(ranker: PretendRanker()))
}

@MainActor private func play(_ from: String, _ to: String, in model: GameModel) throws {
    model.tap(try #require(BoardSquare(name: from)))
    model.tap(try #require(BoardSquare(name: to)))
}

@MainActor @Test func playersMoveGetsAGrade() async throws {
    let model = gradedModel()

    try play("e2", "e4", in: model)
    await model.moveGrades.waitForGrading()

    #expect(model.moveGrades.grades == [0: .good])
}

@MainActor @Test func moveTheEngineCantJudgeGetsNoGrade() async throws {
    // The pretend engine knows nothing about the position after 1. e4, so Black's reply
    // can't be graded. It just shows without a badge.
    let model = gradedModel()

    try play("e2", "e4", in: model)
    try play("e7", "e5", in: model)
    await model.moveGrades.waitForGrading()

    #expect(model.moveGrades.grades == [0: .good])
}

@MainActor @Test func undoThrowsAwayTheTakenBackMovesGrade() async throws {
    let model = gradedModel()
    try play("e2", "e4", in: model)
    await model.moveGrades.waitForGrading()

    model.undo()

    #expect(model.moveGrades.grades.isEmpty)
}

@MainActor @Test func newGameStartsWithNoGrades() async throws {
    let model = gradedModel()
    try play("e2", "e4", in: model)
    await model.moveGrades.waitForGrading()

    model.startNewGame()

    #expect(model.moveGrades.grades.isEmpty)
}

@MainActor @Test func botsMovesAreGradedToo() async throws {
    // You play Black, so the bot opens, with 1. e4.
    let model = gradedModel(setup: .bot(level: .advanced, humanSide: .black))

    await model.playBotMove()
    await model.moveGrades.waitForGrading()

    #expect(model.game.moveHistory == ["e4"])
    #expect(model.moveGrades.grades == [0: .good])
}

@MainActor @Test func withoutAGraderMovesGetNoGrades() async throws {
    let model = GameModel()
    try play("e2", "e4", in: model)
    await model.moveGrades.waitForGrading()

    #expect(model.moveGrades.grades.isEmpty)
}

// MARK: - How grades look

@MainActor @Test func everyGradeHasItsOwnSymbol() {
    // So grades can be told apart without seeing color.
    let symbols = Set(Grade.allCases.map(\.symbolName))
    #expect(symbols.count == Grade.allCases.count)
}

@MainActor @Test func aGradeFarBackDoesntPullTheListAway() {
    // Looking at move 4: a grade arriving for move 1 can't hide it, so the list stays put.
    let before = MoveListView.gradesThatCanHideTheHighlight([3: .good, 4: .good], 4)
    let after = MoveListView.gradesThatCanHideTheHighlight([1: .blunder, 3: .good, 4: .good], 4)
    #expect(before == after)
}

@MainActor @Test func theHighlightedMovesGradeAndTheOneBeforeItCount() {
    #expect(
        MoveListView.gradesThatCanHideTheHighlight([3: .mistake, 4: .great], 4) == [
            .mistake, .great,
        ])
    #expect(MoveListView.gradesThatCanHideTheHighlight([0: .good], 0) == [nil, .good])
    #expect(MoveListView.gradesThatCanHideTheHighlight([0: .good], nil) == [])
}

@MainActor @Test func voiceOverSaysTheGradeAfterTheMove() {
    let label = MoveListView.accessibilityLabel(
        number: 2, side: "White", san: "Nf3", grade: .blunder)
    #expect(label == "Move 2, White: Nf3, Blunder")
}

@MainActor @Test func voiceOverSaysJustTheMoveBeforeItsGraded() {
    let label = MoveListView.accessibilityLabel(
        number: 2, side: "Black", san: "Nc6", grade: nil)
    #expect(label == "Move 2, Black: Nc6")
}

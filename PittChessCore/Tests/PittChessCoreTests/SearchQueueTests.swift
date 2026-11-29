import Testing

@testable import PittChessCore

// The order searches get Stockfish in. No Stockfish needed: the queue just holds names.

@Test func botGoesAheadOfGradesThatHaveNotStarted() {
    var queue = SearchQueue<String>()
    queue.add("grade 1. e4", priority: .grading, order: 0)
    queue.add("grade 1... e5", priority: .grading, order: 1)
    queue.add("bot", priority: .opponent, order: 2)

    #expect(queue.removeNext() == "bot")
    #expect(queue.removeNext() == "grade 1. e4")
    #expect(queue.removeNext() == "grade 1... e5")
    #expect(queue.removeNext() == nil)
}

@Test func evalBarGoesAfterTheBotButBeforeGrades() {
    var queue = SearchQueue<String>()
    queue.add("grade", priority: .grading, order: 0)
    queue.add("eval bar", priority: .evaluationBar, order: 1)
    queue.add("bot", priority: .opponent, order: 2)

    #expect(queue.removeNext() == "bot")
    #expect(queue.removeNext() == "eval bar")
    #expect(queue.removeNext() == "grade")
}

@Test func searchesOfEqualPriorityAreFirstComeFirstServed() {
    // A grade sent back to wait (because the bot interrupted it) keeps its place:
    // it was asked for first, so it still goes before grades asked for later.
    var queue = SearchQueue<String>()
    queue.add("later grade", priority: .grading, order: 5)
    queue.add("interrupted grade", priority: .grading, order: 3)

    #expect(queue.nextPriority == .grading)
    #expect(queue.removeNext() == "interrupted grade")
    #expect(queue.removeNext() == "later grade")
    #expect(queue.isEmpty)
}

@Test func onlyTheBotInterruptsAndOnlyGrades() {
    #expect(SearchPriority.opponent.interrupts(.grading))
    #expect(!SearchPriority.opponent.interrupts(.evaluationBar))
    #expect(!SearchPriority.opponent.interrupts(.opponent))
    #expect(!SearchPriority.evaluationBar.interrupts(.grading))
    #expect(!SearchPriority.grading.interrupts(.grading))
}

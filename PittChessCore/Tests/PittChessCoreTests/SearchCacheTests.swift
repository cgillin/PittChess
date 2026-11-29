import Testing

@testable import PittChessCore

// Remembering finished searches, so the eval bar and the grader don't search the same
// position twice. No Stockfish needed: the answers are made up.

private let startFEN = ChessGame().fen

private func key(
    fen: String = startFEN, depth: Int = 12, lineCount: Int = 2,
    strength: EngineStrength = .full
) -> SearchCache.Key {
    SearchCache.Key(fen: fen, depth: depth, lineCount: lineCount, strength: strength)
}

private func answer(depth: Int = 12) -> EngineAnalysis {
    EngineAnalysis(
        evaluation: .centipawns(30), bestMove: "e2e4", depth: depth,
        candidates: [
            CandidateMove(move: "e2e4", evaluation: .centipawns(30)),
            CandidateMove(move: "d2d4", evaluation: .centipawns(25)),
        ])
}

@Test func finishedSearchIsReusedWithTheSameSettings() {
    var cache = SearchCache()
    cache.remember(answer(), for: key())

    #expect(cache.analysis(for: key()) == answer())
}

@Test func finishedSearchIsNotReusedWithOtherSettings() {
    var cache = SearchCache()
    cache.remember(answer(), for: key())

    #expect(cache.analysis(for: key(depth: 8)) == nil)
    #expect(cache.analysis(for: key(lineCount: 1)) == nil)
    #expect(cache.analysis(for: key(lineCount: 60)) == nil)
    #expect(cache.analysis(for: key(strength: .limited(rating: 1320))) == nil)
    let afterE4 = "rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1"
    #expect(cache.analysis(for: key(fen: afterE4)) == nil)
}

@Test func searchStoppedShortIsNotRemembered() {
    // The watchdog or a cancel stopped it at depth 9 of 12. The next asker searches again.
    var cache = SearchCache()
    cache.remember(answer(depth: 9), for: key())

    #expect(cache.analysis(for: key()) == nil)
}

@Test func fullCacheStartsOver() {
    var cache = SearchCache()
    for number in 0..<SearchCache.limit {
        cache.remember(answer(), for: key(fen: "position \(number)"))
    }
    #expect(cache.analysis(for: key(fen: "position 0")) != nil)

    cache.remember(answer(), for: key())

    #expect(cache.analysis(for: key(fen: "position 0")) == nil)
    #expect(cache.analysis(for: key()) != nil)
}

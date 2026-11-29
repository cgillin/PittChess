import Testing

@testable import PittChessCore

// What a beginner notices about a move. ChessKit plays each move on a copy.

private func traits(_ move: String, _ fen: String) throws -> MoveTraits {
    let game = try #require(ChessGame(fen: fen))
    return try #require(MoveTraits(engineMove: move, in: game))
}

@Test func takingAKnightIsACapture() throws {
    // 1. e4 Nc6 2. d4 Nxd4?: White's queen can take the knight.
    let fen = "r1bqkbnr/pppppppp/8/8/3nP3/8/PPP2PPP/RNBQKBNR w KQkq - 0 3"
    #expect(try traits("d1d4", fen) == MoveTraits(isCapture: true))
}

@Test func enPassantIsACapture() throws {
    // Black just played d7d5 next to White's pawn on e5.
    let fen = "rnbqkbnr/ppp1p1pp/8/3pPp2/8/8/PPPP1PPP/RNBQKBNR w KQkq d6 0 3"
    #expect(try traits("e5d6", fen).isCapture)
}

@Test func quietPawnMoveHasNoTraits() throws {
    #expect(try traits("e2e4", ChessGame().fen) == MoveTraits())
}

@Test func bishopCheckGivesCheck() throws {
    // 1. e4 d6: Bb5+ checks the king on e8.
    let fen = "rnbqkbnr/ppp1pppp/3p4/8/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2"
    #expect(try traits("f1b5", fen) == MoveTraits(givesCheck: true))
}

@Test func kingSteppingAsideForNoReasonIsAKingWalk() throws {
    // 1. e4 e5: Ke2 is the classic aimless king move.
    let fen = "rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2"
    #expect(try traits("e1e2", fen) == MoveTraits(isKingWalk: true))
}

@Test func castlingIsNotAKingWalk() throws {
    let fen = "r3k2r/pppppppp/8/8/8/8/PPPPPPPP/R3K2R w KQkq - 0 1"
    #expect(try traits("e1g1", fen).isKingWalk == false)
}

@Test func kingEscapingCheckIsNotAKingWalk() throws {
    // White's king is in check from the rook on e8 and steps aside.
    let fen = "4r1k1/8/8/8/8/8/8/4K3 w - - 0 1"
    #expect(try traits("e1d1", fen).isKingWalk == false)
}

@Test func promotingToAKnightIsAnUnderpromotion() throws {
    let fen = "8/4P3/8/8/8/8/k7/4K3 w - - 0 1"
    #expect(try traits("e7e8n", fen) == MoveTraits(isUnderpromotion: true))
}

@Test func promotingToAQueenIsNotAnUnderpromotion() throws {
    let fen = "8/4P3/8/8/8/8/k7/4K3 w - - 0 1"
    #expect(try traits("e7e8q", fen).isUnderpromotion == false)
}

@Test func illegalMoveHasNoTraits() throws {
    let game = ChessGame()
    #expect(MoveTraits(engineMove: "e2e5", in: game) == nil)
}

@Test func kingAttackedByARookIsInCheck() throws {
    let game = try #require(ChessGame(fen: "4r1k1/8/8/8/8/8/8/4K3 w - - 0 1"))
    #expect(game.isInCheck)
}

@Test func sideNotToMoveBeingAttackedIsNotCheckForTheMover() throws {
    // Black's king on e8 faces White's rook, but it's White's turn (an impossible
    // position, used only to check which king is looked at).
    let game = try #require(ChessGame(fen: "4k3/8/8/8/8/8/8/4RK2 w - - 0 1"))
    #expect(!game.isInCheck)
}

@Test func checkAfterAMoveIsSeen() {
    var game = ChessGame()
    for move in ["e2e4", "d7d6", "f1b5"] { game.move(engineMove: move) }
    #expect(game.isInCheck)
}

@Test func startingPositionIsNotCheck() {
    #expect(!ChessGame().isInCheck)
}

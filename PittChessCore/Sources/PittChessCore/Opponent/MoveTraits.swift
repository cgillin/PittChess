/// What kind of move something is, the way a beginner would notice it: does it take
/// something, does it give check, does the king just wander off?
///
/// These say nothing about whether a move is good (Stockfish decides that). The
/// beginner bot uses them to choose among Stockfish's moves the way a person would.
struct MoveTraits: Equatable, Sendable {
    /// The move takes a piece, including en passant.
    var isCapture: Bool
    /// The move puts the other king in check.
    var givesCheck: Bool
    /// The king steps somewhere while it isn't in check. Castling doesn't count.
    var isKingWalk: Bool
    /// A pawn reaches the last rank and becomes anything but a queen.
    var isUnderpromotion: Bool

    /// The traits of `engineMove` ("e2e4") in `game`'s current position, or nil if it
    /// isn't a legal move there. ChessKit plays it on a copy, so `game` doesn't change.
    init?(engineMove: String, in game: ChessGame) {
        guard let start = BoardSquare(name: String(engineMove.prefix(2))),
            let end = BoardSquare(name: String(engineMove.dropFirst(2).prefix(2))),
            let mover = game.piece(at: start)
        else { return nil }
        var after = game
        guard after.move(engineMove: engineMove) else { return nil }

        // A pawn that moves sideways always captures; onto an empty square, that's
        // en passant.
        let isEnPassant = mover.kind == .pawn && start.file != end.file
        isCapture = game.piece(at: end) != nil || isEnPassant
        givesCheck = after.isInCheck
        let isCastling = mover.kind == .king && abs(start.file - end.file) == 2
        isKingWalk = mover.kind == .king && !isCastling && !game.isInCheck
        // A promotion has a fifth letter for the new piece: "e7e8q" is a queen.
        isUnderpromotion = engineMove.count == 5 && engineMove.last != "q"
    }

    init(
        isCapture: Bool = false, givesCheck: Bool = false, isKingWalk: Bool = false,
        isUnderpromotion: Bool = false
    ) {
        self.isCapture = isCapture
        self.givesCheck = givesCheck
        self.isKingWalk = isKingWalk
        self.isUnderpromotion = isUnderpromotion
    }
}

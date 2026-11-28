/// What the engine found when it looked at one position.
public struct EngineAnalysis: Sendable, Equatable {
    /// How good the position is, from White's point of view.
    public let evaluation: Evaluation

    /// The move the engine likes best, written the way engines write moves
    /// ("e2e4", or "e7e8q" for a promotion). Nil when there are no legal moves
    /// because the game is over.
    public let bestMove: String?

    /// How many half-moves ahead the engine looked.
    public let depth: Int

    /// The engine's top few moves, best first, when the search asked for more than one
    /// line. Empty otherwise.
    public let candidates: [CandidateMove]

    public init(
        evaluation: Evaluation, bestMove: String?, depth: Int, candidates: [CandidateMove] = []
    ) {
        self.evaluation = evaluation
        self.bestMove = bestMove
        self.depth = depth
        self.candidates = candidates
    }
}

/// One of the engine's top moves, and how good the position is after it.
public struct CandidateMove: Sendable, Equatable {
    /// Written the way engines write moves ("e2e4", or "e7e8q" for a promotion).
    public let move: String

    /// How good the position is if this move is played, from White's point of view.
    public let evaluation: Evaluation

    public init(move: String, evaluation: Evaluation) {
        self.move = move
        self.evaluation = evaluation
    }
}

/// Things that can go wrong when talking to the engine.
public enum EngineError: Error, Equatable, CustomStringConvertible {
    /// A neural-network file isn't in the app. Stockfish can't evaluate without it.
    case missingNetworkFile(String)

    /// Stockfish didn't answer when we started it.
    case didNotStart

    /// `analyze` was called before `start`.
    case notStarted

    /// The position isn't valid FEN.
    case invalidPosition(String)

    /// Stockfish finished without ever giving a score.
    case noEvaluation

    /// Stockfish finished without choosing a move.
    case noMove

    public var description: String {
        switch self {
        case .missingNetworkFile(let name):
            "Stockfish's network file \(name) is missing. Run scripts/fetch-stockfish-networks.sh."
        case .didNotStart: "Stockfish didn't start."
        case .notStarted: "Start the engine before asking it about a position."
        case .invalidPosition(let fen): "Not a valid position: \(fen)"
        case .noEvaluation: "Stockfish finished without giving a score."
        case .noMove: "Stockfish finished without choosing a move."
        }
    }
}

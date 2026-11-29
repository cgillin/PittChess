import Foundation
import Testing

@testable import PittChessCore

// A measuring tool, not a regular test. It prints how long each kind of search the app
// sends Stockfish takes, so we can see which one makes the game wait. It also times the
// beginner bot's search at lower depths and with 40 lines instead of 60, to see what
// those would save.
//
// Timing one search is noisy, for two reasons:
//
// - Stockfish searches with two threads, which share out the work a little differently
//   every time, so the same search can take very different times.
// - Stockfish remembers positions it has already worked out, so whichever kind of
//   search looks at a position first does the most work.
//
// So it runs several rounds, and each round a different kind goes first. Every search
// is timed, and the report shows the middle time (the median) and the slowest.
//
// Like `BotStrengthReport`, it only runs when asked. Build it optimized ("-c release");
// a debug build of Stockfish is many times slower:
//
//     PITTCHESS_TIMING_REPORT=1 swift test --package-path PittChessCore -c release \
//         -Xswiftc -enable-testing --filter SearchTimingReport
//
// A Mac is several times faster than an iPhone XR, so read the columns against each
// other: which search is the slow one, and how much a change would save.

private let isRequested = ProcessInfo.processInfo.environment["PITTCHESS_TIMING_REPORT"] != nil

@Suite(.tags(.engine), .enabled(if: isRequested), .serialized)
struct SearchTimingReport {
    /// Real positions, from quiet to busy. Several are standard positions that engine
    /// programmers use for testing, picked for having lots of legal moves.
    static let positions: [(name: String, fen: String)] = [
        ("Start", "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"),
        ("Ruy Lopez", "r1bqkbnr/pppp1ppp/2n5/1B2p3/4P3/5N2/PPPP1PPP/RNBQK2R b KQkq - 3 3"),
        (
            "Italian, castled",
            "r1bq1rk1/ppp2ppp/2np1n2/2b1p3/2B1P3/2NP1N2/PPP2PPP/R1BQ1RK1 w - - 0 7"
        ),
        (
            "Busy middlegame",
            "r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1"
        ),
        (
            "Pins both ways",
            "r4rk1/1pp1qppp/p1np1n2/2b1p1B1/2B1P1b1/P1NP1N2/1PP1QPPP/R4RK1 w - - 0 10"
        ),
        ("Wild tactics", "rnbq1k1r/pp1Pbppp/2p5/8/2B5/8/PPP1NnPP/RNBQK2R w KQ - 1 8"),
        ("Rook endgame", "8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1"),
        ("Queen vs pawn", "4k3/8/8/4p3/3Q4/8/8/4K3 w - - 0 1"),
    ]

    /// How many times every search is timed. More rounds, steadier numbers.
    static let rounds = 4

    /// One kind of search, with a short name for its column.
    private struct Kind {
        let name: String
        let run: @Sendable (StockfishEngine, ChessGame) async throws -> Void
    }

    private static let kinds: [Kind] = [
        Kind(name: "Bot 60@8") { engine, game in
            _ = try await engine.rankedMoves(
                fen: game.fen, count: 60, depth: BeginnerOpponent.depth, priority: .opponent)
        },
        Kind(name: "Bot 40@8") { engine, game in
            _ = try await engine.rankedMoves(
                fen: game.fen, count: 40, depth: 8, priority: .opponent)
        },
        Kind(name: "Bot 60@6") { engine, game in
            _ = try await engine.rankedMoves(
                fen: game.fen, count: 60, depth: 6, priority: .opponent)
        },
        Kind(name: "Bot 60@4") { engine, game in
            _ = try await engine.rankedMoves(
                fen: game.fen, count: 60, depth: 4, priority: .opponent)
        },
        Kind(name: "SF 1320") { engine, game in
            _ = try await StockfishOpponent(engine: engine, rating: 1320).chooseMove(in: game)
        },
        // The search the eval bar and the grader share. Asked as `.opponent`, the one
        // kind that's never shared, so every try really searches.
        Kind(name: "Shared") { engine, game in
            _ = try await engine.rankedMoves(
                fen: game.fen, count: SharedSearch.lineCount, depth: SharedSearch.depth,
                priority: .opponent)
        },
    ]

    @Test func printHowLongEachSearchTakes() async throws {
        let engine = try await startedEngine()
        let games = try Self.positions.map { try #require(ChessGame(fen: $0.fen)) }

        // The first search after starting is slower while Stockfish settles in.
        _ = try await engine.analyze(fen: ChessGame().fen, depth: 8, priority: .evaluationBar)

        // Legal moves in each position: asking for 60 lines gets one line per move.
        var legalMoves: [Int] = []
        for game in games {
            let lines = try await engine.rankedMoves(
                fen: game.fen, count: 60, depth: 1, priority: .opponent)
            legalMoves.append(lines.count)
        }

        // times[kind][position] holds one time per round, in milliseconds.
        let empty = Array(repeating: [Double](), count: games.count)
        var times = Array(repeating: empty, count: Self.kinds.count)
        for round in 0..<Self.rounds {
            // Each round starts with a different kind, so no kind always goes first.
            for step in 0..<Self.kinds.count {
                let kindIndex = (round + step) % Self.kinds.count
                let kind = Self.kinds[kindIndex]
                for (positionIndex, game) in games.enumerated() {
                    let time = try await Self.time(kind, on: game, using: engine)
                    times[kindIndex][positionIndex].append(time)
                }
            }
        }

        show("\nMilliseconds per search, the median of \(Self.rounds) tries.")
        show("\"Bot 60@8\" is 60 lines at depth 8. Shared is 2 lines at depth 12: the")
        show("one search per position that the eval bar and the grader share.\n")
        show(Self.row(["Position", "moves"] + Self.kinds.map(\.name)))
        for (index, position) in Self.positions.enumerated() {
            let medians = times.map { Self.format(Self.median($0[index])) }
            show(Self.row([position.name, "\(legalMoves[index])"] + medians))
        }
        let everyTime = times.map { $0.flatMap { $0 } }
        show(Self.row(["Median", ""] + everyTime.map { Self.format(Self.median($0)) }))
        show(Self.row(["Slowest", ""] + everyTime.map { Self.format($0.max() ?? 0) }))
    }

    /// How long the bot's move takes when a grade is already running: the bot interrupts
    /// it. Before priorities, the bot waited for the whole grade first.
    @Test func printHowLongTheBotWaitsBehindAGrade() async throws {
        let engine = try await startedEngine()
        _ = try await engine.analyze(fen: ChessGame().fen, depth: 8, priority: .evaluationBar)

        var botTimes: [Double] = []
        var gradeTimes: [Double] = []
        for _ in 0..<Self.rounds {
            for game in try Self.positions.map({ try #require(ChessGame(fen: $0.fen)) }) {
                let (started, startedContinuation) = AsyncStream<Void>.makeStream()
                let grade = Task {
                    try await Self.milliseconds {
                        _ = try await engine.analyze(
                            fen: game.fen, depth: SharedSearch.depth,
                            lineCount: SharedSearch.lineCount, priority: .grading
                        ) { _ in startedContinuation.yield() }
                    }
                }
                for await _ in started { break }
                botTimes.append(
                    try await Self.milliseconds {
                        _ = try await engine.rankedMoves(
                            fen: game.fen, count: 60, depth: BeginnerOpponent.depth,
                            priority: .opponent)
                    })
                gradeTimes.append(try await grade.value)
            }
        }

        show("\nA grade (2 lines at depth 12) is running when the bot (60 lines at depth")
        show("8) asks. Milliseconds from asking to answer, over every position and try.\n")
        show(Self.row(["", "Bot", "Grade"]))
        show(
            Self.row([
                "Median", Self.format(Self.median(botTimes)),
                Self.format(Self.median(gradeTimes)),
            ]))
        show(
            Self.row([
                "Slowest", Self.format(botTimes.max() ?? 0),
                Self.format(gradeTimes.max() ?? 0),
            ]))
    }

    private static func milliseconds(_ work: () async throws -> Void) async throws -> Double {
        let clock = ContinuousClock()
        let start = clock.now
        try await work()
        let parts = (clock.now - start).components
        return Double(parts.seconds) * 1000 + Double(parts.attoseconds) / 1e15
    }

    private static func time(
        _ kind: Kind, on game: ChessGame, using engine: StockfishEngine
    ) async throws -> Double {
        let clock = ContinuousClock()
        let start = clock.now
        try await kind.run(engine, game)
        let parts = (clock.now - start).components
        return Double(parts.seconds) * 1000 + Double(parts.attoseconds) / 1e15
    }

    private static func median(_ numbers: [Double]) -> Double {
        let sorted = numbers.sorted()
        guard !sorted.isEmpty else { return 0 }
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2)
            ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }

    private static func format(_ milliseconds: Double) -> String {
        String(format: "%.0f", milliseconds)
    }

    /// The position's name in a wide column, then everything else in narrow ones.
    private static func row(_ cells: [String]) -> String {
        guard let first = cells.first else { return "" }
        let rest = cells.dropFirst().map { cell in
            String(repeating: " ", count: max(0, 9 - cell.count)) + cell
        }
        return first.padding(toLength: 18, withPad: " ", startingAt: 0)
            + rest.joined(separator: " ")
    }

    /// Prints a line right away. Standard output is held back when it isn't going to a
    /// terminal, so the report uses standard error.
    private func show(_ line: String) {
        FileHandle.standardError.write(Data((line + "\n").utf8))
    }
}

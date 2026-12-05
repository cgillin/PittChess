import Foundation
import Testing

@testable import PittChessCore

// A tuning tool, not a regular test. It prints how much win % each bot level gives away
// per move, compared with Stockfish's own weakest level. Use it to tune `BeginnerStyle`
// with numbers instead of a feeling.
//
// Rolling dice to measure a bot is noisy: a few lucky games can swing the numbers more
// than the gap between two levels. So for the beginner levels it doesn't roll at all.
// At each position, Stockfish scores every legal move, and the bot's exact chance of
// playing each one gives its expected loss. Every level is judged on the same
// positions, so differences between levels are real, not luck. Stockfish 1320 can't be
// worked out that way, so it plays one move per position and that move is scored.
//
// Choosing and judging are kept apart. Each level chooses from a search at its own depth
// (`BeginnerStyle.depth`), the way it does in a game. But every move is judged by one
// deeper search at `judgingDepth`, the same for every level. A shallow level can think a
// move is fine when it isn't; judging at its own depth would hide what that costs.
//
// It starts Stockfish and takes a couple of minutes, so it only runs when asked. Build
// it optimized ("-c release"); a debug build of Stockfish is many times slower:
//
//     PITTCHESS_BOT_REPORT=1 swift test --package-path PittChessCore -c release \
//         -Xswiftc -enable-testing --filter BotStrengthReport

private let isRequested = ProcessInfo.processInfo.environment["PITTCHESS_BOT_REPORT"] != nil

@Suite(.tags(.engine), .enabled(if: isRequested), .serialized)
struct BotStrengthReport {
    /// Where the positions come from: games between two Novice (750) bots, so there's a
    /// mix of tidy and messy positions, like a beginner's real games.
    static let games = 6
    static let pliesPerGame = 40

    /// How far ahead the search that judges every level's moves looks. Deeper than (or
    /// as deep as) any level's own search, so a level's shortsighted moves still cost it.
    static let judgingDepth = 8

    /// Totals for one level: how much win % its moves give up, on average.
    private struct Tally {
        var positions = 0
        var loss = 0.0
        var inaccuracies = 0.0
        var mistakes = 0.0
        var blunders = 0.0

        /// Adds one position, where the level plays each move with the given chance.
        mutating func add(_ chancesAndLosses: [(chance: Double, loss: Double)]) {
            positions += 1
            for (chance, loss) in chancesAndLosses {
                self.loss += chance * loss
                if loss >= 5 { inaccuracies += chance }
                if loss >= 10 { mistakes += chance }
                if loss >= 15 { blunders += chance }
            }
        }

        func row(_ name: String) -> String {
            let count = Double(max(positions, 1))
            func percent(_ total: Double) -> String {
                String(format: "%9.0f%%", 100 * total / count)
            }
            return name.padding(toLength: 16, withPad: " ", startingAt: 0)
                + String(format: "| %5d | %8.1f |", positions, loss / count)
                + percent(inaccuracies) + "  |" + percent(mistakes) + "     |"
                + percent(blunders)
        }
    }

    @Test func printEachLevelsMoveQuality() async throws {
        let engine = try await startedEngine()

        let driver = BeginnerOpponent(ranker: engine, rating: 750)
        let stockfish = StockfishOpponent(engine: engine, rating: EngineStrength.lowestRating)
        var tallies = Array(repeating: Tally(), count: BeginnerStyle.levels.count)
        var stockfishTally = Tally()

        for _ in 0..<Self.games {
            var game = ChessGame()
            for _ in 0..<Self.pliesPerGame where game.outcome == nil {
                // Every legal move, scored the way each level sees them. These come
                // first, so the deeper judging search below can't leave behind
                // findings (in Stockfish's memory) that a shallow search would miss.
                var candidatesByDepth: [Int: [CandidateMove]] = [:]
                for style in BeginnerStyle.levels where candidatesByDepth[style.depth] == nil {
                    candidatesByDepth[style.depth] = try await engine.rankedMoves(
                        fen: game.fen, count: style.lineCount, depth: style.depth,
                        priority: .opponent)
                }

                // Every legal move, scored by the one search that judges them all. The
                // levels that already searched at the judging depth (every level lists
                // all 60 moves) did this search; running it again would only cost time,
                // and could score their moves a little differently from what they saw.
                let judged: [CandidateMove]
                if let levelsSearch = candidatesByDepth[Self.judgingDepth] {
                    judged = levelsSearch
                } else {
                    judged = try await engine.rankedMoves(
                        fen: game.fen, count: 60, depth: Self.judgingDepth,
                        priority: .opponent)
                }
                let mover = game.sideToMove
                // Searches at different depths list the same moves, so match them up by
                // their UCI text ("e2e4").
                let winPercents = Dictionary(
                    uniqueKeysWithValues: judged.map {
                        ($0.move, $0.evaluation.winPercent(for: mover))
                    })
                guard let best = winPercents.values.max(), let worst = winPercents.values.min()
                else { break }

                for (index, style) in BeginnerStyle.levels.enumerated() {
                    let chances = BeginnerMovePicker.moveChances(
                        from: candidatesByDepth[style.depth] ?? [], in: game, style: style)
                    tallies[index].add(
                        chances.map { move, chance in
                            // A move the judge didn't list is no better than its worst.
                            (chance, best - (winPercents[move] ?? worst))
                        })
                }

                let stockfishMove = try await stockfish.chooseMove(in: game)
                if let played = winPercents[stockfishMove] {
                    stockfishTally.add([(1, best - played)])
                }

                let move = try await driver.chooseMove(in: game)
                guard game.move(engineMove: move) else {
                    Issue.record("The driver chose \(move), which isn't legal")
                    break
                }
            }
        }

        show("\nLevel           | moves | avg loss | ≥5 (inacc) | ≥10 (mistake) | ≥15 (blunder)")
        for (style, tally) in zip(BeginnerStyle.levels, tallies) {
            show(tally.row("Beginner \(style.rating)"))
        }
        show(stockfishTally.row("Stockfish 1320"))
    }

    /// Prints a line right away. Standard output is held back when it isn't going to a
    /// terminal, so the report uses standard error.
    private func show(_ line: String) {
        FileHandle.standardError.write(Data((line + "\n").utf8))
    }
}

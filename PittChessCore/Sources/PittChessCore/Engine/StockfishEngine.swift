import ChessKitEngine
import Foundation

/// Talks to Stockfish: give it a position, get back a score and its favorite move.
///
/// This is an `actor`, so only one caller at a time can be inside it. On top of that,
/// `analyze` waits its turn: one search finishes before the next starts, so answers
/// never get mixed up between positions.
///
/// **Only one Stockfish can run per app.** ChessKitEngine talks to it through the app's
/// own input and output streams, so a second one would steal the first one's answers.
/// Everything that needs the engine (the eval bar, the computer opponent, and the
/// grader) shares this one, and its queue keeps them from talking over each other.
///
/// The queue goes by `SearchPriority`: the bot's move first, then the eval bar, then
/// grades. The bot even interrupts a running grade or eval bar search, which starts
/// over later.
/// The eval bar and the grader ask for the same search of a position (`SharedSearch`),
/// so a finished one is remembered and handed to the second asker.
public actor StockfishEngine {
    private let connection = StockfishConnection()
    private var responses: AsyncStream<EngineResponse>.Iterator

    private var startup: Task<Void, any Error>?
    private var isStarted = false

    // The queue of searches. Only the search holding the turn talks to Stockfish.
    private var isSearching = false
    private var waitingSearches = SearchQueue<WaitingSearch>()
    private var nextSearchID = 0
    /// The search talking to Stockfish right now.
    private var currentSearch: (id: Int, priority: SearchPriority)?
    /// True once a more urgent search has asked the current one to stop and make way.
    private var isCurrentSearchInterrupted = false
    /// Searches that haven't finished and weren't cancelled. Cancelling one removes it,
    /// so it's skipped when its turn comes.
    private var liveSearchIDs: Set<Int> = []

    /// Finished searches the eval bar and the grader can share.
    private var finishedSearches = SearchCache()

    /// How many searches were sent to Stockfish. A shared answer doesn't count. For tests.
    private(set) var searchesSent = 0

    /// How many searches are waiting for their turn. For tests.
    var waitingSearchCount: Int { waitingSearches.count }

    /// How many "isready" questions Stockfish hasn't answered yet.
    private var unansweredReadyChecks = 0

    /// How long a search may run before we ask Stockfish to stop and answer.
    private let searchTimeLimit: Duration

    public init(searchTimeLimit: Duration = .seconds(10)) {
        self.searchTimeLimit = searchTimeLimit
        responses = connection.responses.makeAsyncIterator()
    }

    /// Starts Stockfish and loads its neural networks. Safe to call more than once,
    /// even at the same time: later callers wait for the first start to finish.
    ///
    /// If starting fails, every later call throws the same error. Stockfish can only be
    /// started once per app, and none of the failures fix themselves while it runs.
    public func start() async throws {
        if let startup {
            return try await startup.value
        }
        let newStartup = Task { try await self.startStockfish() }
        startup = newStartup
        try await newStartup.value
    }

    /// How long Stockfish gets to start and load its networks before we give up.
    static let startupTimeLimit: Duration = .seconds(20)

    private func startStockfish() async throws {
        // Check before starting: Stockfish quits the whole app if a network is missing.
        let networks = try StockfishNetworks.locate()

        connection.start()
        // If Stockfish never answers, closing the connection ends the waiting below.
        let timeout = Task { [connection] in
            do {
                try await Task.sleep(for: Self.startupTimeLimit)
                connection.close()
            } catch {
                // Cancelled because Stockfish started in time.
            }
        }
        defer { timeout.cancel() }

        connection.send(.uci)
        var saidUCIOK = false
        while let response = await nextResponse() {
            if response == .uciok {
                saidUCIOK = true
                break
            }
        }
        guard saidUCIOK else { throw EngineError.didNotStart }

        connection.send(.setoption(name: "EvalFile", value: networks.main))
        connection.send(.setoption(name: "EvalFileSmall", value: networks.small))
        connection.send(.setoption(name: "Threads", value: "\(Self.threadCount)"))
        guard await waitUntilReady() else { throw EngineError.didNotStart }
        isStarted = true
    }

    /// How many processor cores Stockfish searches with: two, or one on a single-core
    /// machine. An iPhone XR has two fast cores; leaving the rest keeps the app smooth.
    static let threadCount = max(1, min(2, ProcessInfo.processInfo.activeProcessorCount))

    /// Stockfish's answer as it improves, for showing right away.
    ///
    /// Stockfish searches in rounds, one half-move deeper each time, and has a score
    /// after every round. This hands over each round's answer as it comes (the first
    /// within milliseconds), then the finished answer with Stockfish's chosen move.
    ///
    /// Stopping early (say, the player moved again, so the task reading this was
    /// cancelled) tells Stockfish to stop.
    ///
    /// Shares answers, like `analyze(…, sharesResult: true)`: a position already searched
    /// with these settings hands over the remembered answer, with no rounds before it.
    public nonisolated func analyses(
        fen: String, depth: Int, lineCount: Int, priority: SearchPriority
    ) -> AsyncThrowingStream<EngineAnalysis, any Error> {
        let (stream, continuation) = AsyncThrowingStream<EngineAnalysis, any Error>.makeStream()
        let search = Task {
            do {
                let finished = try await self.analyze(
                    fen: fen, depth: depth, lineCount: lineCount, priority: priority,
                    sharesResult: true
                ) { roundAnswer in
                    continuation.yield(roundAnswer)
                }
                continuation.yield(finished)
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
        continuation.onTermination = { termination in
            if case .cancelled = termination { search.cancel() }
        }
        return stream
    }

    /// Asks Stockfish how good a position is and which move it would play.
    ///
    /// If the task calling this is cancelled (say, the player moved again), Stockfish
    /// is told to stop and this throws `CancellationError`.
    ///
    /// - parameter fen: the position to look at.
    /// - parameter depth: how many half-moves ahead to look. More is stronger and slower.
    /// - parameter strength: how hard Stockfish tries. Analysis uses `.full`; the
    ///   computer opponent asks for less.
    /// - parameter lineCount: how many of its top moves Stockfish should report, in
    ///   `candidates`. More lines make each round slower.
    /// - parameter priority: who's asking, which decides its place in the queue. No
    ///   default, so every new caller decides whether the player is waiting on it.
    /// - parameter sharesResult: true to reuse a finished search of the same position
    ///   with the same settings, and to remember this one for the next asker. The bot's
    ///   searches are never shared, whatever this says.
    /// - parameter onRound: called with Stockfish's answer after each round of its search.
    ///   A search the bot interrupts starts over, so its rounds start over too.
    public func analyze(
        fen: String, depth: Int, strength: EngineStrength = .full, lineCount: Int = 1,
        priority: SearchPriority, sharesResult: Bool = false,
        onRound: @escaping @Sendable (EngineAnalysis) -> Void = { _ in }
    ) async throws -> EngineAnalysis {
        guard isStarted else { throw EngineError.notStarted }
        // Stockfish trusts whatever it's given and can crash on a broken position,
        // so ChessKit checks the FEN first.
        guard let game = ChessGame(fen: fen) else { throw EngineError.invalidPosition(fen) }

        let request = SearchRequest(
            fen: game.fen, sideToMove: game.sideToMove, depth: depth, strength: strength,
            lineCount: max(1, lineCount), priority: priority,
            isShared: sharesResult && priority.canShareResults)
        if let finished = remembered(request) { return finished }

        let id = nextSearchID
        nextSearchID += 1
        liveSearchIDs.insert(id)

        // The search runs in its own task, so that cancelling our caller doesn't cut
        // Stockfish off mid-sentence. Cancelling asks Stockfish to stop instead.
        let search = Task {
            try await self.search(id: id, request: request, onRound: onRound)
        }
        let result = await withTaskCancellationHandler {
            await search.result
        } onCancel: {
            Task { await self.cancelSearch(id: id) }
        }
        liveSearchIDs.remove(id)
        try Task.checkCancellation()
        return try result.get()
    }

    // MARK: - One search

    /// Everything about one search, checked and ready to send.
    private struct SearchRequest {
        let fen: String
        let sideToMove: Side
        let depth: Int
        let strength: EngineStrength
        let lineCount: Int
        let priority: SearchPriority
        /// Whether it reuses and remembers finished searches.
        let isShared: Bool

        var cacheKey: SearchCache.Key {
            SearchCache.Key(fen: fen, depth: depth, lineCount: lineCount, strength: strength)
        }
    }

    /// A finished search that `request` can reuse, if it shares and there is one.
    private func remembered(_ request: SearchRequest) -> EngineAnalysis? {
        request.isShared ? finishedSearches.analysis(for: request.cacheKey) : nil
    }

    /// Waits for a turn, then searches. If the bot interrupts it, it waits for another
    /// turn and starts over.
    private func search(
        id: Int, request: SearchRequest, onRound: @Sendable (EngineAnalysis) -> Void
    ) async throws -> EngineAnalysis {
        // `while true` with `continue` to go round again; `defer` runs at the end of
        // each time round, so the turn is always handed on.
        while true {
            // Another search of the same position may answer this one while it waits.
            // Then it never held the turn, so it has no turn to hand on.
            if let shared = await waitForTurn(id: id, request: request) { return shared }
            defer { finishTurn() }
            // Cancelled while waiting: skip it.
            guard liveSearchIDs.contains(id) else { throw CancellationError() }
            // The same search may have finished while this one waited: the eval bar
            // and the grader often ask about the same position at the same time.
            if let finished = remembered(request) { return finished }
            // The bot arrived just as this search got its turn: let it go first.
            if let waiting = waitingSearches.nextPriority, waiting.interrupts(request.priority) {
                continue
            }

            currentSearch = (id, request.priority)
            isCurrentSearchInterrupted = false
            defer { currentSearch = nil }

            let analysis = try await send(request, id: id, onRound: onRound)
            // Stopped to make way for the bot before finishing: go back in line.
            if isCurrentSearchInterrupted, (analysis?.depth ?? 0) < request.depth,
                liveSearchIDs.contains(id)
            {
                continue
            }
            guard let analysis else { throw EngineError.noEvaluation }
            if request.isShared {
                finishedSearches.remember(analysis, for: request.cacheKey)
                answerWaitingSearches(for: request)
            }
            return analysis
        }
    }

    /// Sends one search to Stockfish and reads its answer. Nil if Stockfish never
    /// gave a score.
    private func send(
        _ request: SearchRequest, id: Int, onRound: @Sendable (EngineAnalysis) -> Void
    ) async throws -> EngineAnalysis? {
        let sideToMove = request.sideToMove
        searchesSent += 1
        // Every search sets the strength and line count it wants, so the last
        // search's settings never carry over.
        for command in Self.strengthCommands(for: request.strength) {
            connection.send(command)
        }
        connection.send(.setoption(name: "MultiPV", value: "\(request.lineCount)"))
        connection.send(.position(fen: request.fen))
        connection.send(.go(depth: request.depth))
        let watchdog = startWatchdog(for: id)
        defer { watchdog.cancel() }

        var deepest: (score: EngineScore, depth: Int)?
        var bestMove: String?
        var linesByDepth: [Int: [Int: CandidateMove]] = [:]
        searching: while let response = await nextResponse() {
            switch response {
            case .info(let info):
                if let score = Self.engineScore(from: info), let infoDepth = info.depth,
                    infoDepth >= (deepest?.depth ?? 0)
                {
                    deepest = (score, infoDepth)
                    onRound(
                        EngineAnalysis(
                            evaluation: Evaluation(engineScore: score, sideToMove: sideToMove),
                            bestMove: info.pv?.first, depth: infoDepth))
                }
                if let line = Self.candidateLine(from: info) {
                    linesByDepth[line.depth, default: [:]][line.rank] = CandidateMove(
                        move: line.move,
                        evaluation: Evaluation(engineScore: line.score, sideToMove: sideToMove))
                }
            case .bestmove(let move, _):
                // "(none)" means no legal moves. A move that isn't complete means the
                // line was cut in two; then we have no move rather than a wrong one.
                bestMove = Self.isCompleteMove(move) ? move : nil
                break searching
            case .readyok:
                // Only the watchdog asks "isready" mid-search, when Stockfish's
                // "bestmove" line went missing. Go with what we have.
                if unansweredReadyChecks == 0 { break searching }
            case .id, .uciok:
                continue
            }
        }
        // If the watchdog asked "isready", collect the answer now so it can't
        // confuse the next search.
        if unansweredReadyChecks > 0 { await waitUntilReady() }

        guard let deepest else { return nil }
        return EngineAnalysis(
            evaluation: Evaluation(engineScore: deepest.score, sideToMove: sideToMove),
            bestMove: bestMove,
            depth: deepest.depth,
            candidates: Self.mostCompleteDeepestLines(linesByDepth))
    }

    /// The UCI commands that set Stockfish's strength for the next search.
    static func strengthCommands(for strength: EngineStrength) -> [StockfishConnection.Command] {
        switch strength {
        case .full:
            return [.setoption(name: "UCI_LimitStrength", value: "false")]
        case .limited(let rating):
            let supported = min(
                max(rating, EngineStrength.lowestRating), EngineStrength.highestRating)
            return [
                .setoption(name: "UCI_LimitStrength", value: "true"),
                .setoption(name: "UCI_Elo", value: "\(supported)"),
            ]
        }
    }

    /// Reads a score out of one of Stockfish's "info" lines, if it has an exact one.
    ///
    /// Stockfish ends every scored line with "pv" and its planned moves, after the score.
    /// A line cut short (see `StockfishConnection`) can lose the end of its score, like
    /// "cp 7" from "cp 735", so a line without "pv" isn't trusted. The one exception is
    /// depth 0, which Stockfish sends with no moves when the game is already over.
    ///
    /// At reduced strength, Stockfish quietly looks at its top four moves and reports
    /// each one ("multipv 2", "multipv 3", …). Only the top line scores the position.
    static func engineScore(from info: EngineResponse.Info) -> EngineScore? {
        guard let score = info.score, score.lowerbound != true, score.upperbound != true,
            info.pv?.isEmpty == false || info.depth == 0,
            (info.multipv ?? 1) == 1
        else {
            return nil
        }
        if let mate = score.mate { return .mate(mate) }
        if let centipawns = score.cp { return .centipawns(Int(centipawns.rounded())) }
        return nil
    }

    /// Reads one of Stockfish's top lines out of an "info" line: its rank ("multipv 2"
    /// is second best), its first move, and its score. Nil unless the line is complete
    /// and exact, for the same reasons as `engineScore(from:)`.
    static func candidateLine(from info: EngineResponse.Info)
        -> (rank: Int, depth: Int, move: String, score: EngineScore)?
    {
        guard let score = info.score, score.lowerbound != true, score.upperbound != true,
            let depth = info.depth, let move = info.pv?.first, isCompleteMove(move)
        else {
            return nil
        }
        let rank = info.multipv ?? 1
        if let mate = score.mate { return (rank, depth, move, .mate(mate)) }
        if let centipawns = score.cp {
            return (rank, depth, move, .centipawns(Int(centipawns.rounded())))
        }
        return nil
    }

    /// Picks which round's top lines to trust, best first.
    ///
    /// Stockfish reports every line for one depth, then every line for the next. A
    /// search stopped early can leave the deepest round with only some of its lines,
    /// so this takes the deepest round that has as many lines as any round had.
    static func mostCompleteDeepestLines(_ linesByDepth: [Int: [Int: CandidateMove]])
        -> [CandidateMove]
    {
        let mostLines = linesByDepth.values.map(\.count).max() ?? 0
        let chosen = linesByDepth.filter { $0.value.count == mostLines }.max { $0.key < $1.key }
        guard let lines = chosen?.value else { return [] }
        return lines.sorted { $0.key < $1.key }.map(\.value)
    }

    /// True for a move written the way engines write them: "e2e4", or "e7e8q" for a
    /// promotion.
    static func isCompleteMove(_ move: String) -> Bool {
        let characters = Array(move)
        guard characters.count == 4 || characters.count == 5 else { return false }
        let files: Set<Character> = ["a", "b", "c", "d", "e", "f", "g", "h"]
        let ranks: Set<Character> = ["1", "2", "3", "4", "5", "6", "7", "8"]
        let promotions: Set<Character> = ["q", "r", "b", "n"]
        return files.contains(characters[0]) && ranks.contains(characters[1])
            && files.contains(characters[2]) && ranks.contains(characters[3])
            && (characters.count == 4 || promotions.contains(characters[4]))
    }

    private func cancelSearch(id: Int) {
        // Already finished: nothing to do.
        guard liveSearchIDs.remove(id) != nil else { return }
        // Running: stop it. Otherwise it's waiting, and it'll be skipped when its turn comes.
        if currentSearch?.id == id {
            connection.send(.stop)
        }
    }

    /// If a search runs too long, tells Stockfish to stop and answer. If its answer
    /// still doesn't arrive (a line can occasionally get lost), "isready" makes it
    /// say "readyok", which ends the search with what we have.
    private func startWatchdog(for id: Int) -> Task<Void, Never> {
        let limit = searchTimeLimit
        return Task {
            do {
                try await Task.sleep(for: limit)
                guard self.currentSearch?.id == id else { return }
                self.connection.send(.stop)
                try await Task.sleep(for: .seconds(2))
                guard self.currentSearch?.id == id else { return }
                self.sendReadyCheck()
            } catch {
                // Cancelled because the search finished in time.
            }
        }
    }

    // MARK: - Taking turns

    /// A search waiting in line.
    private struct WaitingSearch {
        /// Wakes the search. Resumed with nil to give it the turn, or with an answer
        /// another search found for the same position.
        let wake: CheckedContinuation<EngineAnalysis?, Never>
        /// What it would share an answer by, or nil if it doesn't share.
        let cacheKey: SearchCache.Key?
    }

    /// Waits for this search's turn: at once if nothing is searching, or else when the
    /// searches ahead of it in the queue have finished.
    ///
    /// - returns: nil when it's this search's turn. Or, for a search that shares, the
    ///   answer another search of the same position found while this one waited; then
    ///   it doesn't get a turn.
    ///
    /// A bot search that has to wait for a running grade or eval bar search asks it to
    /// stop. It stops the way a cancelled search does: Stockfish answers "bestmove" with
    /// what it has, and the interrupted search sees why and goes back in line.
    private func waitForTurn(id: Int, request: SearchRequest) async -> EngineAnalysis? {
        guard isSearching else {
            isSearching = true
            return nil
        }
        if let currentSearch, request.priority.interrupts(currentSearch.priority),
            !isCurrentSearchInterrupted
        {
            isCurrentSearchInterrupted = true
            connection.send(.stop)
        }
        // A continuation is a way to wake this task later: `finishTurn` or
        // `answerWaitingSearches` calls `resume`.
        return await withCheckedContinuation {
            waitingSearches.add(
                WaitingSearch(wake: $0, cacheKey: request.isShared ? request.cacheKey : nil),
                priority: request.priority, order: id)
        }
    }

    private func finishTurn() {
        if let next = waitingSearches.removeNext() {
            // Hand the turn straight to the next search in line.
            next.wake.resume(returning: nil)
        } else {
            isSearching = false
        }
    }

    /// Hands the remembered answer for `request`'s position to every search waiting for
    /// the same one, so they finish now instead of waiting for their turn.
    private func answerWaitingSearches(for request: SearchRequest) {
        guard let answer = remembered(request) else { return }
        let key = request.cacheKey
        for waiting in waitingSearches.removeAll(where: { $0.cacheKey == key }) {
            waiting.wake.resume(returning: answer)
        }
    }

    // MARK: - Reading Stockfish's answers

    /// The next thing Stockfish said.
    ///
    /// Only called from inside the actor, and never from a task that might be cancelled:
    /// cancelling a task that's waiting on an `AsyncStream` closes the stream for good.
    private func nextResponse() async -> EngineResponse? {
        // Swift doesn't let an actor change a stored property across an `await`, so read
        // through a copy. Copies of a stream iterator share the same stream.
        var iterator = responses
        let response = await iterator.next(isolation: self)
        responses = iterator
        if response == .readyok {
            unansweredReadyChecks = max(0, unansweredReadyChecks - 1)
        }
        return response
    }

    /// Asks Stockfish "isready?". It answers "readyok" once it has finished everything
    /// sent before, so counting the questions matches each answer to its question.
    private func sendReadyCheck() {
        unansweredReadyChecks += 1
        connection.send(.isready)
    }

    /// Sends "isready" and skips everything until every ready check has been answered.
    ///
    /// - returns: false if Stockfish's answers stopped coming before that.
    @discardableResult
    private func waitUntilReady() async -> Bool {
        sendReadyCheck()
        while unansweredReadyChecks > 0 {
            guard await nextResponse() != nil else { return false }
        }
        return true
    }
}

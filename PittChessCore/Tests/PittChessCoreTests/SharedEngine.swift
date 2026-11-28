import PittChessCore

/// One Stockfish for every test file: only one can run per process (see
/// `StockfishEngine`). Any test that needs a running engine uses this one.
private let sharedEngine = StockfishEngine()

/// The shared Stockfish, started and ready.
func startedEngine() async throws -> StockfishEngine {
    await MainRunLoop.keepRunning()
    try await sharedEngine.start()
    return sharedEngine
}

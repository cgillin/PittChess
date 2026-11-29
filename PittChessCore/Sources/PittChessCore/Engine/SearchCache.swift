/// Finished searches, so a position searched once isn't searched again with the same
/// settings. This is how the eval bar and the grader share one search of a position.
struct SearchCache {
    /// Everything that changes Stockfish's answer. Only a search that matches all of it
    /// can reuse a remembered one.
    ///
    /// `Hashable` lets the key be used to look things up in a dictionary.
    struct Key: Hashable {
        let fen: String
        let depth: Int
        let lineCount: Int
        let strength: EngineStrength
    }

    /// Most searches remembered. A game is rarely more than 200 positions, so this
    /// covers several games; when it's full, it starts over.
    static let limit = 1_000

    private var analyses: [Key: EngineAnalysis] = [:]

    func analysis(for key: Key) -> EngineAnalysis? {
        analyses[key]
    }

    /// Remembers `analysis`, unless it stopped short of the depth it was asked for
    /// (cancelled, or stopped by the watchdog). Then the next asker searches again.
    mutating func remember(_ analysis: EngineAnalysis, for key: Key) {
        guard analysis.depth >= key.depth else { return }
        if analyses.count >= Self.limit {
            analyses.removeAll()
        }
        analyses[key] = analysis
    }
}

/// The searches waiting for Stockfish, in the order they'll get it: highest priority
/// first, and first come, first served within a priority.
///
/// `Waiter` is a generic placeholder (like `T` in Java or C#): the engine stores the
/// thing that wakes a waiting search, and tests store plain names.
struct SearchQueue<Waiter> {
    private struct Entry {
        let waiter: Waiter
        let priority: SearchPriority
        let order: Int
    }

    private var entries: [Entry] = []

    var isEmpty: Bool { entries.isEmpty }
    var count: Int { entries.count }

    /// The priority of the search that would go next, or nil if none is waiting.
    var nextPriority: SearchPriority? {
        nextIndex.map { entries[$0].priority }
    }

    /// Adds a waiting search.
    ///
    /// - parameter order: when it was asked for; lower goes first among equal priorities.
    ///   A search sent back to wait keeps its original order, so it keeps its place.
    mutating func add(_ waiter: Waiter, priority: SearchPriority, order: Int) {
        entries.append(Entry(waiter: waiter, priority: priority, order: order))
    }

    /// Takes out the search that goes next, or nil if none is waiting.
    mutating func removeNext() -> Waiter? {
        guard let index = nextIndex else { return nil }
        return entries.remove(at: index).waiter
    }

    /// Takes out every waiting search that `matches`, in the order they were added.
    mutating func removeAll(where matches: (Waiter) -> Bool) -> [Waiter] {
        let removed = entries.filter { matches($0.waiter) }.map(\.waiter)
        entries.removeAll { matches($0.waiter) }
        return removed
    }

    /// Where the next search is. The queue is only ever a few searches long, so looking
    /// through all of them is quick.
    private var nextIndex: Int? {
        entries.indices.min { first, second in
            let (a, b) = (entries[first], entries[second])
            return a.priority != b.priority ? a.priority > b.priority : a.order < b.order
        }
    }
}

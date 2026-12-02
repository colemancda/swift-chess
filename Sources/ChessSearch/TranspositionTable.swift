/// Remembers searched positions by Zobrist key: the best move found, the score and how deep the
/// search went. It saves repeating work when the same position is reached by different move
/// orders, and between iterations of the search it puts the previous best move first.
struct TranspositionTable {

    enum Bound: UInt8 {
        /// The score is exact.
        case exact = 1
        /// The search failed high: the true score is at least this.
        case lower
        /// The search failed low: the true score is at most this.
        case upper
    }

    struct Entry {
        var key: UInt64 = 0
        var move: UInt16 = 0
        var score: Int16 = 0
        var depth: Int8 = -1
        var bound: UInt8 = 0
    }

    private var entries: [Entry]
    private let mask: Int

    /// A table of `1 << log2Count` entries of 16 bytes.
    init(log2Count: Int) {
        entries = Array(repeating: Entry(), count: 1 << log2Count)
        mask = (1 << log2Count) - 1
    }

    func probe(_ key: UInt64) -> Entry? {
        let entry = entries[Int(truncatingIfNeeded: key) & mask]
        return entry.key == key && entry.bound != 0 ? entry : nil
    }

    /// Stores a result, keeping a deeper one for the same position unless this one is exact.
    mutating func store(_ key: UInt64, move: UInt16, score: Int, depth: Int, bound: Bound) {
        let index = Int(truncatingIfNeeded: key) & mask
        let old = entries[index]
        if old.key == key, Int(old.depth) > depth, bound != .exact {
            return
        }
        entries[index] = Entry(
            key: key,
            move: move != 0 ? move : (old.key == key ? old.move : 0),
            score: Int16(clamping: score),
            depth: Int8(clamping: depth),
            bound: bound.rawValue
        )
    }
}

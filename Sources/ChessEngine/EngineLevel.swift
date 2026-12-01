/// The engine's strength, as the position of Chess's "Faster ↔ Stronger" slider.
///
/// Levels 1 to 10 limit the search to that many plies; 11 and 12 search 20 and 30 plies.
/// The mapping and the approximate thinking times follow Apple's Chess (MBCEngine.mm,
/// `movesForTime:` and `secondsForTime:`).
public struct EngineLevel: RawRepresentable, Hashable, Comparable, Sendable, Codable {

    public let rawValue: Int

    /// The slider's range.
    public static let range = 1...12

    public static let fastest = EngineLevel(clamping: range.lowerBound)
    public static let strongest = EngineLevel(clamping: range.upperBound)

    /// The level Chess starts with.
    public static let `default` = EngineLevel(clamping: 5)

    public init?(rawValue: Int) {
        guard Self.range.contains(rawValue) else { return nil }
        self.rawValue = rawValue
    }

    public init(clamping value: Int) {
        self.rawValue = min(max(value, Self.range.lowerBound), Self.range.upperBound)
    }

    /// The search depth in plies, sent as `sd`.
    public var searchDepth: Int {
        switch rawValue {
        case ...10: rawValue
        case 11: 20
        default: 30
        }
    }

    /// The approximate thinking time Chess shows for this level, in seconds; 0 for the fast
    /// levels where it shows none.
    public var approximateSeconds: Int {
        switch rawValue {
        case 5...12: 2 << (rawValue - 5)
        default: 0
        }
    }

    public static func < (lhs: EngineLevel, rhs: EngineLevel) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

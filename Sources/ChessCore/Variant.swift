/// The rule sets Apple's Chess offers. The raw values are the names Chess saves and xboard engines use.
public enum Variant: String, Hashable, Sendable, Codable, CaseIterable {
    case normal
    case crazyhouse
    case suicide
    case losers

    /// Whether ChessCore implements this variant's rules. All four are supported.
    public var isSupported: Bool {
        true
    }

    /// Reads a PGN `Variant` tag or Chess's saved name, accepting common aliases.
    public init?(name: String) {
        switch name.lowercased() {
        case "normal", "standard", "chess": self = .normal
        case "crazyhouse", "zh": self = .crazyhouse
        case "suicide", "giveaway": self = .suicide
        case "losers", "loser": self = .losers
        default: return nil
        }
    }
}

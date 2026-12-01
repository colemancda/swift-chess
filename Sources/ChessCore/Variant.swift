/// The rule sets Apple's Chess offers. The raw values are the names Chess saves and xboard engines use.
public enum Variant: String, Hashable, Sendable, Codable, CaseIterable {
    case normal
    case crazyhouse
    case suicide
    case losers

    /// Whether ChessCore implements this variant's rules yet. Only standard chess does so far.
    public var isSupported: Bool {
        self == .normal
    }
}

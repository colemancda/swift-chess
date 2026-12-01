import ChessCore

/// Who plays each side, as Chess's new-game sheet offers: Human vs Computer, Computer vs Human,
/// Human vs Human, or Computer vs Computer.
public struct Players: Hashable, Sendable, Codable {

    public var white: PlayerKind
    public var black: PlayerKind

    public init(white: PlayerKind, black: PlayerKind) {
        self.white = white
        self.black = black
    }

    public static let humanVsEngine = Players(white: .human, black: .engine)
    public static let engineVsHuman = Players(white: .engine, black: .human)
    public static let humanVsHuman = Players(white: .human, black: .human)
    public static let engineVsEngine = Players(white: .engine, black: .engine)

    /// Who plays `color`.
    public subscript(color: PieceColor) -> PlayerKind {
        color == .white ? white : black
    }

    /// Whether the engine plays either side.
    public var usesEngine: Bool {
        white == .engine || black == .engine
    }

    /// Whether a person plays either side.
    public var hasHuman: Bool {
        white == .human || black == .human
    }
}

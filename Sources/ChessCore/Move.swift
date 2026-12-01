/// A move: a piece moving from one square to another, or, in Crazyhouse, a piece dropped from hand.
public enum Move: Hashable, Sendable {

    /// A piece moving between squares. Castling is the king's two-square move; `promotion` is set
    /// when a pawn reaches the last rank.
    case move(from: Square, to: Square, promotion: PieceKind? = nil)

    /// A piece dropped from hand onto an empty square.
    case drop(PieceKind, at: Square)

    /// The square the move starts from; `nil` for a drop.
    public var from: Square? {
        switch self {
        case let .move(from, _, _): from
        case .drop: nil
        }
    }

    /// The square the move ends on.
    public var to: Square {
        switch self {
        case let .move(_, to, _): to
        case let .drop(_, at): at
        }
    }

    /// The piece a pawn promotes to, if any.
    public var promotion: PieceKind? {
        switch self {
        case let .move(_, _, promotion): promotion
        case .drop: nil
        }
    }

    /// The move in the coordinate notation xboard engines use: "e2e4", "e7e8q" or "P@e4".
    public var coordinate: String {
        switch self {
        case let .move(from, to, promotion):
            let suffix = promotion.map { String($0.letter).lowercased() } ?? ""
            return from.name + to.name + suffix
        case let .drop(kind, at):
            return "\(kind.letter)@\(at.name)"
        }
    }

    /// Reads coordinate notation. Promotion and drop letters may be in either case, as Apple's Chess
    /// wrote uppercase letters for white.
    public init?<S: StringProtocol>(coordinate: S) {
        let text = Array(coordinate.trimmingWhitespace())
        if text.count == 4, text[1] == "@" {
            guard let kind = PieceKind(letter: text[0]), let at = Square(String(text[2...3])) else {
                return nil
            }
            self = .drop(kind, at: at)
            return
        }
        guard text.count == 4 || text.count == 5,
              let from = Square(String(text[0...1])),
              let to = Square(String(text[2...3])) else {
            return nil
        }
        var promotion: PieceKind?
        if text.count == 5 {
            guard let kind = PieceKind(letter: text[4]), PieceKind.promotions.contains(kind) || kind == .king else {
                return nil
            }
            promotion = kind
        }
        self = .move(from: from, to: to, promotion: promotion)
    }
}

extension Move: CustomStringConvertible {

    public var description: String {
        coordinate
    }
}

extension Move: Codable {

    public init(from decoder: any Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let move = Move(coordinate: text) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Invalid move \(text)"))
        }
        self = move
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(coordinate)
    }
}

extension StringProtocol {

    func trimmingWhitespace() -> Substring {
        let characters = self[...]
        guard let start = characters.firstIndex(where: { !$0.isWhitespace }),
              let end = characters.lastIndex(where: { !$0.isWhitespace }) else {
            return ""
        }
        return Substring(characters[start...end])
    }
}

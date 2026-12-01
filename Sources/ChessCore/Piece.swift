/// One of the two sides in a game.
public enum PieceColor: UInt8, Hashable, Sendable, Codable, CaseIterable {
    case white = 0
    case black = 1

    /// The other side.
    public var opposite: PieceColor {
        self == .white ? .black : .white
    }
}

/// The kind of a chess piece, in the order Apple's Chess numbers them.
public enum PieceKind: UInt8, Hashable, Sendable, Codable, CaseIterable {
    case king = 1
    case queen
    case bishop
    case knight
    case rook
    case pawn

    /// The pieces a pawn can promote to, strongest first.
    public static let promotions: [PieceKind] = [.queen, .rook, .bishop, .knight]

    /// The uppercase letter used for this piece in SAN and FEN.
    public var letter: Character {
        switch self {
        case .king: "K"
        case .queen: "Q"
        case .bishop: "B"
        case .knight: "N"
        case .rook: "R"
        case .pawn: "P"
        }
    }

    /// Reads a piece letter in either case.
    public init?(letter: Character) {
        switch letter.uppercased() {
        case "K": self = .king
        case "Q": self = .queen
        case "B": self = .bishop
        case "N": self = .knight
        case "R": self = .rook
        case "P": self = .pawn
        default: return nil
        }
    }
}

/// A piece of one color and kind.
public struct Piece: Hashable, Sendable, Codable, CustomStringConvertible {

    public var color: PieceColor
    public var kind: PieceKind

    public init(_ color: PieceColor, _ kind: PieceKind) {
        self.color = color
        self.kind = kind
    }

    /// The FEN character: uppercase for white, lowercase for black.
    public var fenCharacter: Character {
        let letter = kind.letter
        return color == .white ? letter : Character(letter.lowercased())
    }

    /// Reads a FEN character: uppercase for white, lowercase for black.
    public init?(fenCharacter: Character) {
        guard let kind = PieceKind(letter: fenCharacter) else { return nil }
        self.init(fenCharacter.isUppercase ? .white : .black, kind)
    }

    public var description: String {
        String(fenCharacter)
    }

    /// The compact code stored on the board: the kind, plus 8 for black, as in Apple's Chess.
    var code: UInt8 {
        color.rawValue << 3 | kind.rawValue
    }

    init?(code: UInt8) {
        guard let kind = PieceKind(rawValue: code & 7) else { return nil }
        self.init(code & 8 == 0 ? .white : .black, kind)
    }
}

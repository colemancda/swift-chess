/// A square on the board, numbered as in Apple's Chess: a1 is 0, h1 is 7, a8 is 56 and h8 is 63.
public struct Square: RawRepresentable, Hashable, Comparable, Sendable, CustomStringConvertible {

    public let rawValue: UInt8

    public init?(rawValue: UInt8) {
        guard rawValue < 64 else { return nil }
        self.rawValue = rawValue
    }

    /// A square from a zero-based file (a = 0) and rank (1 = 0).
    public init?(file: Int, rank: Int) {
        guard (0..<8).contains(file), (0..<8).contains(rank) else { return nil }
        self.rawValue = UInt8(rank << 3 | file)
    }

    /// A square from its name, such as "e4".
    public init?<S: StringProtocol>(_ name: S) {
        let characters = Array(name)
        guard characters.count == 2,
              let fileValue = characters[0].asciiValue,
              let rankValue = characters[1].asciiValue,
              let fileBase = Character("a").asciiValue,
              let rankBase = Character("1").asciiValue,
              fileValue >= fileBase, rankValue >= rankBase else {
            return nil
        }
        self.init(file: Int(fileValue - fileBase), rank: Int(rankValue - rankBase))
    }

    init(index: Int) {
        self.rawValue = UInt8(index)
    }

    /// The zero-based file: 0 for a, 7 for h.
    public var file: Int {
        Int(rawValue & 7)
    }

    /// The zero-based rank: 0 for rank 1, 7 for rank 8.
    public var rank: Int {
        Int(rawValue >> 3)
    }

    var index: Int {
        Int(rawValue)
    }

    /// The file letter, "a" to "h".
    public var fileLetter: Character {
        Character(UnicodeScalar(UInt8(97 + file)))
    }

    /// The rank digit, "1" to "8".
    public var rankDigit: Character {
        Character(UnicodeScalar(UInt8(49 + rank)))
    }

    /// The square's name, such as "e4".
    public var name: String {
        String([fileLetter, rankDigit])
    }

    public var description: String {
        name
    }

    /// Whether the square is light, as h1 is.
    public var isLight: Bool {
        (file + rank) % 2 == 1
    }

    /// The square this many files and ranks away, if it is on the board.
    public func offset(files: Int, ranks: Int) -> Square? {
        Square(file: file + files, rank: rank + ranks)
    }

    /// All 64 squares, from a1 to h8.
    public static let all: [Square] = (0..<64).map(Square.init(index:))

    public static func < (lhs: Square, rhs: Square) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

extension Square: Codable {

    public init(from decoder: any Decoder) throws {
        let name = try decoder.singleValueContainer().decode(String.self)
        guard let square = Square(name) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Invalid square \(name)"))
        }
        self = square
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(name)
    }
}

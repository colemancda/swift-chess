/// Which castling moves are still allowed.
public struct CastlingRights: OptionSet, Hashable, Sendable {

    public let rawValue: UInt8

    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }

    public static let whiteKingside = CastlingRights(rawValue: 1)
    public static let whiteQueenside = CastlingRights(rawValue: 2)
    public static let blackKingside = CastlingRights(rawValue: 4)
    public static let blackQueenside = CastlingRights(rawValue: 8)

    public static let all: CastlingRights = [.whiteKingside, .whiteQueenside, .blackKingside, .blackQueenside]

    public static func kingside(_ color: PieceColor) -> CastlingRights {
        color == .white ? .whiteKingside : .blackKingside
    }

    public static func queenside(_ color: PieceColor) -> CastlingRights {
        color == .white ? .whiteQueenside : .blackQueenside
    }

    public static func both(_ color: PieceColor) -> CastlingRights {
        [kingside(color), queenside(color)]
    }
}

/// A chess position: the pieces, the side to move, castling and en passant rights, and the move counters.
///
/// It is a small value type with no heap storage, so copying a position to try a move is cheap.
public struct Position: Hashable, Sendable {

    var board = Board()

    /// The side to move.
    public var sideToMove: PieceColor = .white

    /// The castling moves still allowed.
    public var castlingRights: CastlingRights = []

    /// The square a pawn passed over on the previous move, which an enemy pawn may capture onto.
    public var enPassantSquare: Square?

    /// Half-moves since the last capture or pawn move, for the fifty-move rule.
    public var halfmoveClock = 0

    /// The number of the current full move, starting at 1 and increasing after Black moves.
    public var fullmoveNumber = 1

    /// An empty board with White to move.
    public init() {}

    /// The standard starting position.
    public static let standard: Position = {
        var position = Position()
        let backRank: [PieceKind] = [.rook, .knight, .bishop, .queen, .king, .bishop, .knight, .rook]
        for file in 0..<8 {
            position.board[file] = Piece(.white, backRank[file]).code
            position.board[8 + file] = Piece(.white, .pawn).code
            position.board[48 + file] = Piece(.black, .pawn).code
            position.board[56 + file] = Piece(.black, backRank[file]).code
        }
        position.castlingRights = .all
        return position
    }()

    /// The piece on a square, if any.
    public subscript(square: Square) -> Piece? {
        get { Piece(code: board[square.index]) }
        set { board[square.index] = newValue?.code ?? 0 }
    }

    /// Every piece on the board with its square, from a1 to h8.
    public var pieces: [(square: Square, piece: Piece)] {
        Square.all.compactMap { square in
            self[square].map { (square, $0) }
        }
    }

    /// The square of the king of `color`, if it is on the board.
    public func kingSquare(of color: PieceColor) -> Square? {
        let king = Piece(color, .king).code
        for index in 0..<64 where board[index] == king {
            return Square(index: index)
        }
        return nil
    }
}

/// The 64 squares packed into eight 64-bit words, one byte per square holding a piece code.
///
/// Fixed-size storage keeps `Position` free of heap allocations, which matters when
/// move generation copies a position for every move it tries.
struct Board: Hashable, Sendable {

    private var rank1: UInt64 = 0
    private var rank2: UInt64 = 0
    private var rank3: UInt64 = 0
    private var rank4: UInt64 = 0
    private var rank5: UInt64 = 0
    private var rank6: UInt64 = 0
    private var rank7: UInt64 = 0
    private var rank8: UInt64 = 0

    subscript(index: Int) -> UInt8 {
        get {
            UInt8(truncatingIfNeeded: word(index >> 3) >> UInt64((index & 7) << 3))
        }
        set {
            let shift = UInt64((index & 7) << 3)
            let rank = index >> 3
            let value = (word(rank) & ~(0xFF << shift)) | (UInt64(newValue) << shift)
            setWord(rank, value)
        }
    }

    private func word(_ rank: Int) -> UInt64 {
        switch rank {
        case 0: rank1
        case 1: rank2
        case 2: rank3
        case 3: rank4
        case 4: rank5
        case 5: rank6
        case 6: rank7
        default: rank8
        }
    }

    private mutating func setWord(_ rank: Int, _ value: UInt64) {
        switch rank {
        case 0: rank1 = value
        case 1: rank2 = value
        case 2: rank3 = value
        case 3: rank4 = value
        case 4: rank5 = value
        case 5: rank6 = value
        case 6: rank7 = value
        default: rank8 = value
        }
    }
}

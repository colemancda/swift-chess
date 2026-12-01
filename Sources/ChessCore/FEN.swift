// Forsyth–Edwards Notation, the position format Apple's Chess saves as "Position" and xboard
// engines read with "setboard".

extension Position {

    /// The FEN of the standard starting position.
    public static let standardFEN = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"

    /// Reads a position from FEN. The two move counters may be left out.
    ///
    /// Castling rights whose king or rook is not on its home square are dropped, as Apple's Chess
    /// does, so a sloppy FEN can't allow an impossible castle.
    ///
    /// For Crazyhouse the pieces in hand follow the board in brackets, as in
    /// `rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR[Nn] w KQkq - 0 1`, and `~` after a piece marks
    /// it as promoted.
    public init(fen: String, variant: Variant = .normal) throws(ChessError) {
        let fields = fen.split(whereSeparator: \.isWhitespace)
        guard fields.count >= 4, fields.count <= 6 else {
            throw .invalidFEN("expected 4 to 6 fields, found \(fields.count)")
        }
        self.init()
        self.variant = variant

        var placement = fields[0]
        if let open = placement.firstIndex(of: "[") {
            guard placement.last == "]" else {
                throw .invalidFEN("unclosed pieces in hand")
            }
            let holdings = placement[placement.index(after: open)..<placement.index(before: placement.endIndex)]
            for character in holdings {
                guard let piece = Piece(fenCharacter: character), piece.kind != .king else {
                    throw .invalidFEN("unexpected piece in hand \(character)")
                }
                hand[piece] += 1
            }
            placement = placement[..<open]
        }

        let ranks = placement.split(separator: "/", omittingEmptySubsequences: false)
        guard ranks.count == 8 else {
            throw .invalidFEN("expected 8 ranks, found \(ranks.count)")
        }
        for (offset, rankText) in ranks.enumerated() {
            let rank = 7 - offset
            var file = 0
            for character in rankText {
                if let empty = character.wholeNumberValue, (1...8).contains(empty) {
                    file += empty
                } else if character == "~" {
                    guard file > 0 else {
                        throw .invalidFEN("~ must follow a piece")
                    }
                    promoted |= 1 << UInt64(rank << 3 | (file - 1))
                } else if let piece = Piece(fenCharacter: character) {
                    guard file < 8 else {
                        throw .invalidFEN("rank \(rank + 1) has more than 8 squares")
                    }
                    board[rank << 3 | file] = piece.code
                    file += 1
                } else {
                    throw .invalidFEN("unexpected character \(character) in rank \(rank + 1)")
                }
            }
            guard file == 8 else {
                throw .invalidFEN("rank \(rank + 1) has \(file) squares")
            }
        }
        // In Suicide the king is an ordinary piece: there may be none, or several.
        if variant != .suicide {
            for color in PieceColor.allCases {
                let kings = Square.all.filter { self[$0] == Piece(color, .king) }.count
                guard kings == 1 else {
                    throw .invalidFEN("\(color) has \(kings) kings")
                }
            }
        }

        switch fields[1] {
        case "w": sideToMove = .white
        case "b": sideToMove = .black
        default: throw .invalidFEN("side to move must be w or b")
        }

        if fields[2] != "-" {
            for character in fields[2] {
                switch character {
                case "K": castlingRights.insert(.whiteKingside)
                case "Q": castlingRights.insert(.whiteQueenside)
                case "k": castlingRights.insert(.blackKingside)
                case "q": castlingRights.insert(.blackQueenside)
                default: throw .invalidFEN("unexpected castling flag \(character)")
                }
            }
        }
        removeImpossibleCastlingRights()
        setVariant(variant)

        if fields[3] != "-" {
            guard let square = Square(fields[3]), square.rank == 2 || square.rank == 5 else {
                throw .invalidFEN("invalid en passant square \(fields[3])")
            }
            enPassantSquare = square
        }

        if fields.count > 4 {
            guard let clock = Int(fields[4]), clock >= 0 else {
                throw .invalidFEN("invalid halfmove clock \(fields[4])")
            }
            halfmoveClock = clock
        }
        if fields.count > 5 {
            guard let number = Int(fields[5]), number >= 1 else {
                throw .invalidFEN("invalid fullmove number \(fields[5])")
            }
            fullmoveNumber = number
        }

        if variant != .suicide, let opponentKing = kingSquare(of: sideToMove.opposite) {
            guard !isAttacked(opponentKing, by: sideToMove) else {
                throw .invalidFEN("the side not to move is in check")
            }
        }
    }

    /// The position in FEN.
    public var fen: String {
        var text = ""
        for rank in (0..<8).reversed() {
            var empty = 0
            for file in 0..<8 {
                if let piece = Piece(code: board[rank << 3 | file]) {
                    if empty > 0 {
                        text += String(empty)
                        empty = 0
                    }
                    text.append(piece.fenCharacter)
                    if promoted & (1 << UInt64(rank << 3 | file)) != 0 {
                        text += "~"
                    }
                } else {
                    empty += 1
                }
            }
            if empty > 0 {
                text += String(empty)
            }
            if rank > 0 {
                text += "/"
            }
        }
        if variant == .crazyhouse {
            text += "["
            for color in PieceColor.allCases {
                for kind in [PieceKind.queen, .rook, .bishop, .knight, .pawn] {
                    let piece = Piece(color, kind)
                    text += String(repeating: piece.fenCharacter, count: hand[piece])
                }
            }
            text += "]"
        }
        text += sideToMove == .white ? " w " : " b "

        var castling = ""
        if castlingRights.contains(.whiteKingside) { castling += "K" }
        if castlingRights.contains(.whiteQueenside) { castling += "Q" }
        if castlingRights.contains(.blackKingside) { castling += "k" }
        if castlingRights.contains(.blackQueenside) { castling += "q" }
        text += castling.isEmpty ? "-" : castling

        text += " " + (enPassantSquare?.name ?? "-")
        text += " \(halfmoveClock) \(fullmoveNumber)"
        return text
    }

    private mutating func removeImpossibleCastlingRights() {
        for color in PieceColor.allCases {
            let base = color == .white ? 0 : 56
            guard board[base + 4] == Piece(color, .king).code else {
                castlingRights.subtract(.both(color))
                continue
            }
            let rook = Piece(color, .rook).code
            if board[base + 7] != rook {
                castlingRights.remove(.kingside(color))
            }
            if board[base] != rook {
                castlingRights.remove(.queenside(color))
            }
        }
    }
}

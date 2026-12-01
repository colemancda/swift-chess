// Zobrist hashing: a 64-bit key for a position, for engines' transposition tables and repetition
// checks. Each feature of the position has a fixed random number, and the key is the XOR of the
// numbers of the features present. The numbers come from a fixed-seed SplitMix64 generator, so a
// position's key is the same in every run and on every platform.

extension Position {

    /// A 64-bit hash of everything that decides the moves from here: the pieces, the side to
    /// move, castling rights, the en passant square, and in Crazyhouse the pieces in hand and
    /// which pieces were promoted. The move counters don't count.
    ///
    /// Two different positions can share a key, rarely; engines accept that risk.
    public var zobristKey: UInt64 {
        var key: UInt64 = 0
        for index in 0..<64 {
            let code = board[index]
            if code != 0 {
                key ^= Zobrist.pieces[Int(code) << 6 | index]
            }
        }
        if sideToMove == .black {
            key ^= Zobrist.blackToMove
        }
        key ^= Zobrist.castling[Int(castlingRights.rawValue & 0xF)]
        if let square = enPassantSquare {
            key ^= Zobrist.enPassantFile[square.file]
        }
        if variant == .crazyhouse {
            for color in PieceColor.allCases {
                for (offset, kind) in Hand.kinds.enumerated() {
                    let count = hand[Piece(color, kind)]
                    if count > 0 {
                        key ^= Zobrist.hand[(Int(color.rawValue) * Hand.kinds.count + offset) * 32 + min(count, 31)]
                    }
                }
            }
            if promoted != 0 {
                key ^= Zobrist.mix(promoted)
            }
        }
        return key
    }
}

/// The random numbers behind `Position.zobristKey`.
enum Zobrist {

    /// One number per piece code (0–15) and square, indexed by `code << 6 | square`.
    static let pieces: [UInt64] = numbers(16 * 64, stream: 1)
    static let blackToMove: UInt64 = numbers(1, stream: 2)[0]
    /// One number per combination of the four castling rights.
    static let castling: [UInt64] = numbers(16, stream: 3)
    static let enPassantFile: [UInt64] = numbers(8, stream: 4)
    /// One number per color, droppable kind and count from 0 to 31.
    static let hand: [UInt64] = numbers(2 * 5 * 32, stream: 5)

    /// SplitMix64's output function, also used to fold the promoted-squares mask into the key.
    static func mix(_ value: UInt64) -> UInt64 {
        var z = value &+ 0x9E37_79B9_7F4A_7C15
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    private static func numbers(_ count: Int, stream: UInt64) -> [UInt64] {
        var state = stream &* 0x2545_F491_4F6C_DD1D
        return (0..<count).map { _ in
            state &+= 0x9E37_79B9_7F4A_7C15
            return mix(state)
        }
    }
}

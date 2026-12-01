// Legal move generation for standard chess and Chess's three variants.
//
// Apple's Chess (MBCMoveGenerator.mm) generates pseudo-legal moves for move disambiguation and
// leaves legality to the engine. This generator is complete instead: castling checks attacked
// squares, en passant needs a pawn to capture, and every move is filtered for king safety, so that
// ChessCore can validate moves itself. Perft tests check it against published node counts.
//
// Variants, as sjeng and Chess play them:
// - Crazyhouse: captured pieces change sides and can be dropped on any empty square (pawns not on
//   the first or last rank). A captured promoted piece is held as a pawn.
// - Suicide: captures are compulsory, the king is an ordinary piece that can be captured or
//   promoted to, and there is no castling and no check.
// - Losers: normal chess rules, but captures are compulsory.

extension Position {

    private static let knightSteps = [(1, 2), (2, 1), (2, -1), (1, -2), (-1, -2), (-2, -1), (-2, 1), (-1, 2)]
    private static let kingSteps = [(1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, -1), (-1, 1)]
    private static let straightDirections = [(1, 0), (-1, 0), (0, 1), (0, -1)]
    private static let diagonalDirections = [(1, 1), (1, -1), (-1, -1), (-1, 1)]

    // MARK: Attacks

    /// Whether any piece of `color` attacks `square`.
    public func isAttacked(_ square: Square, by color: PieceColor) -> Bool {
        // A pawn of `color` attacks diagonally forward, so it stands one rank behind the square.
        let pawn = Piece(color, .pawn).code
        let pawnRank = color == .white ? -1 : 1
        for files in [-1, 1] {
            if let source = square.offset(files: files, ranks: pawnRank), board[source.index] == pawn {
                return true
            }
        }
        let knight = Piece(color, .knight).code
        for (files, ranks) in Self.knightSteps {
            if let source = square.offset(files: files, ranks: ranks), board[source.index] == knight {
                return true
            }
        }
        let king = Piece(color, .king).code
        for (files, ranks) in Self.kingSteps {
            if let source = square.offset(files: files, ranks: ranks), board[source.index] == king {
                return true
            }
        }
        let queen = Piece(color, .queen).code
        if isAttackedAlongLines(square, directions: Self.straightDirections, by: Piece(color, .rook).code, or: queen) {
            return true
        }
        return isAttackedAlongLines(square, directions: Self.diagonalDirections, by: Piece(color, .bishop).code, or: queen)
    }

    private func isAttackedAlongLines(_ square: Square, directions: [(Int, Int)], by slider: UInt8, or queen: UInt8) -> Bool {
        for (files, ranks) in directions {
            var current = square
            while let next = current.offset(files: files, ranks: ranks) {
                let code = board[next.index]
                if code != 0 {
                    if code == slider || code == queen {
                        return true
                    }
                    break
                }
                current = next
            }
        }
        return false
    }

    /// Whether the side to move is in check. Never in Suicide, which has no check.
    public var isCheck: Bool {
        guard variant != .suicide, let king = kingSquare(of: sideToMove) else { return false }
        return isAttacked(king, by: sideToMove.opposite)
    }

    // MARK: Legal moves

    /// Every legal move for the side to move.
    public func legalMoves() -> [Move] {
        var moves = [Move]()
        moves.reserveCapacity(48)
        if variant == .suicide {
            forEachPseudoLegalMove { moves.append($0) }
        } else {
            let king = kingSquare(of: sideToMove)
            forEachPseudoLegalMove { move in
                if leavesKingSafe(move, kingSquare: king) {
                    moves.append(move)
                }
            }
        }
        if variant == .suicide || variant == .losers {
            let captures = moves.filter(isCapture)
            if !captures.isEmpty {
                return captures
            }
        }
        return moves
    }

    /// Whether a move captures a piece, including en passant.
    public func isCapture(_ move: Move) -> Bool {
        guard case let .move(from, to, _) = move else { return false }
        if board[to.index] != 0 {
            return true
        }
        return to == enPassantSquare && from.file != to.file && self[from]?.kind == .pawn
    }

    /// The legal moves of the piece on `square`.
    public func legalMoves(from square: Square) -> [Move] {
        legalMoves().filter { $0.from == square }
    }

    /// Whether `move` is legal for the side to move.
    public func isLegal(_ move: Move) -> Bool {
        legalMoves().contains(move)
    }

    /// Whether moving the piece on `from` to `to` is a legal pawn move that needs a promotion piece.
    public func needsPromotion(from: Square, to: Square) -> Bool {
        isLegal(.move(from: from, to: to, promotion: .queen))
    }

    /// Whether the side to move is checkmated.
    public var isCheckmate: Bool {
        isCheck && legalMoves().isEmpty
    }

    /// Whether the side to move has no legal move and is not in check.
    public var isStalemate: Bool {
        !isCheck && legalMoves().isEmpty
    }

    /// The position after a legal move.
    public func applying(_ move: Move) throws(ChessError) -> Position {
        guard isLegal(move) else {
            throw .illegalMove(move)
        }
        return applyingUnchecked(move)
    }

    /// Plays a legal move.
    public mutating func play(_ move: Move) throws(ChessError) {
        self = try applying(move)
    }

    /// Counts the leaf nodes of the legal move tree to `depth`, for testing move generation.
    public func perft(_ depth: Int) -> Int {
        guard depth > 0 else { return 1 }
        let moves = legalMoves()
        guard depth > 1 else { return moves.count }
        var nodes = 0
        for move in moves {
            nodes += applyingUnchecked(move).perft(depth - 1)
        }
        return nodes
    }

    private func leavesKingSafe(_ move: Move, kingSquare: Square?) -> Bool {
        let next = applyingUnchecked(move)
        let king: Square?
        if let from = move.from, board[from.index] == Piece(sideToMove, .king).code {
            king = move.to
        } else {
            king = kingSquare
        }
        guard let king else { return true }
        return !next.isAttacked(king, by: sideToMove.opposite)
    }

    // MARK: Pseudo-legal moves

    private func forEachPseudoLegalMove(_ body: (Move) -> Void) {
        let us = sideToMove
        for index in 0..<64 {
            guard let piece = Piece(code: board[index]), piece.color == us else { continue }
            let from = Square(index: index)
            switch piece.kind {
            case .pawn:
                pawnMoves(from: from, body)
            case .knight:
                steps(from: from, Self.knightSteps, body)
            case .bishop:
                slides(from: from, Self.diagonalDirections, body)
            case .rook:
                slides(from: from, Self.straightDirections, body)
            case .queen:
                slides(from: from, Self.straightDirections, body)
                slides(from: from, Self.diagonalDirections, body)
            case .king:
                steps(from: from, Self.kingSteps, body)
                if variant != .suicide {
                    castlingMoves(from: from, body)
                }
            }
        }
        if variant == .crazyhouse {
            dropMoves(body)
        }
    }

    private func dropMoves(_ body: (Move) -> Void) {
        for kind in Hand.kinds where hand[Piece(sideToMove, kind)] > 0 {
            for index in 0..<64 where board[index] == 0 {
                let square = Square(index: index)
                if kind == .pawn, square.rank == 0 || square.rank == 7 {
                    continue
                }
                body(.drop(kind, at: square))
            }
        }
    }

    private func isEnemy(_ code: UInt8) -> Bool {
        code != 0 && (code & 8 == 0 ? PieceColor.white : .black) != sideToMove
    }

    private func steps(from: Square, _ steps: [(Int, Int)], _ body: (Move) -> Void) {
        for (files, ranks) in steps {
            guard let to = from.offset(files: files, ranks: ranks) else { continue }
            let code = board[to.index]
            if code == 0 || isEnemy(code) {
                body(.move(from: from, to: to))
            }
        }
    }

    private func slides(from: Square, _ directions: [(Int, Int)], _ body: (Move) -> Void) {
        for (files, ranks) in directions {
            var current = from
            while let to = current.offset(files: files, ranks: ranks) {
                let code = board[to.index]
                if code == 0 {
                    body(.move(from: from, to: to))
                } else {
                    if isEnemy(code) {
                        body(.move(from: from, to: to))
                    }
                    break
                }
                current = to
            }
        }
    }

    private func pawnMoves(from: Square, _ body: (Move) -> Void) {
        let forward = sideToMove == .white ? 1 : -1
        let startRank = sideToMove == .white ? 1 : 6
        let lastRank = sideToMove == .white ? 7 : 0

        let promotions = variant == .suicide ? PieceKind.promotions + [.king] : PieceKind.promotions

        func add(_ to: Square) {
            if to.rank == lastRank {
                for kind in promotions {
                    body(.move(from: from, to: to, promotion: kind))
                }
            } else {
                body(.move(from: from, to: to))
            }
        }

        if let one = from.offset(files: 0, ranks: forward), board[one.index] == 0 {
            add(one)
            if from.rank == startRank, let two = from.offset(files: 0, ranks: 2 * forward), board[two.index] == 0 {
                add(two)
            }
        }
        let enemyPawn = Piece(sideToMove.opposite, .pawn).code
        for files in [-1, 1] {
            guard let to = from.offset(files: files, ranks: forward) else { continue }
            if isEnemy(board[to.index]) {
                add(to)
            } else if to == enPassantSquare,
                      let passed = Square(file: to.file, rank: from.rank),
                      board[passed.index] == enemyPawn {
                body(.move(from: from, to: to))
            }
        }
    }

    private func castlingMoves(from: Square, _ body: (Move) -> Void) {
        let us = sideToMove
        let them = us.opposite
        let rank = us == .white ? 0 : 7
        guard from.file == 4, from.rank == rank, !castlingRights.isDisjoint(with: .both(us)) else { return }
        let rook = Piece(us, .rook).code

        func square(_ file: Int) -> Square {
            Square(index: rank << 3 | file)
        }

        func isEmpty(_ files: [Int]) -> Bool {
            files.allSatisfy { board[square($0).index] == 0 }
        }

        func isSafe(_ files: [Int]) -> Bool {
            files.allSatisfy { !isAttacked(square($0), by: them) }
        }

        if castlingRights.contains(.kingside(us)),
           board[square(7).index] == rook,
           isEmpty([5, 6]),
           isSafe([4, 5, 6]) {
            body(.move(from: from, to: square(6)))
        }
        if castlingRights.contains(.queenside(us)),
           board[square(0).index] == rook,
           isEmpty([1, 2, 3]),
           isSafe([4, 3, 2]) {
            body(.move(from: from, to: square(2)))
        }
    }

    // MARK: Making moves

    /// The position after a move taken from `legalMoves()`, without checking it again. Engines
    /// use it in their search, where the check would repeat the move generation. Any other move
    /// gives a position the rules don't allow.
    public func applyingUnchecked(_ move: Move) -> Position {
        var next = self
        next.applyUnchecked(move)
        return next
    }

    /// Plays a move without checking it, updating castling rights, en passant and the clocks.
    mutating func applyUnchecked(_ move: Move) {
        let us = sideToMove
        switch move {
        case let .move(from, to, promotion):
            let code = board[from.index]
            let kind = PieceKind(rawValue: code & 7)
            var isCapture = board[to.index] != 0
            if variant == .crazyhouse, let captured = Piece(code: board[to.index]) {
                let held = isPromoted(to) ? .pawn : captured.kind
                hand[Piece(us, held)] += 1
            }
            board[from.index] = 0
            if kind == .pawn, to == enPassantSquare, from.file != to.file, !isCapture,
               let passed = Square(file: to.file, rank: from.rank) {
                board[passed.index] = 0
                isCapture = true
                if variant == .crazyhouse {
                    hand[Piece(us, .pawn)] += 1
                }
            }
            if variant == .crazyhouse {
                let fromBit: UInt64 = 1 << UInt64(from.index)
                let toBit: UInt64 = 1 << UInt64(to.index)
                let wasPromoted = promoted & fromBit != 0
                promoted &= ~(fromBit | toBit)
                if wasPromoted || promotion != nil {
                    promoted |= toBit
                }
            }
            if kind == .king, abs(to.file - from.file) == 2 {
                let base = from.rank << 3
                let (rookFrom, rookTo) = to.file == 6 ? (7, 5) : (0, 3)
                board[base | rookTo] = board[base | rookFrom]
                board[base | rookFrom] = 0
            }
            board[to.index] = promotion.map { Piece(us, $0).code } ?? code
            if kind == .king {
                castlingRights.subtract(.both(us))
            }
            removeCastlingRights(touching: from)
            removeCastlingRights(touching: to)
            if kind == .pawn, abs(to.rank - from.rank) == 2 {
                enPassantSquare = Square(file: from.file, rank: (from.rank + to.rank) / 2)
            } else {
                enPassantSquare = nil
            }
            halfmoveClock = kind == .pawn || isCapture ? 0 : halfmoveClock + 1
        case let .drop(kind, at):
            board[at.index] = Piece(us, kind).code
            hand[Piece(us, kind)] -= 1
            enPassantSquare = nil
            halfmoveClock = kind == .pawn ? 0 : halfmoveClock + 1
        }
        if us == .black {
            fullmoveNumber += 1
        }
        sideToMove = us.opposite
    }

    /// A rook leaving or being captured on its home square ends castling on that side.
    private mutating func removeCastlingRights(touching square: Square) {
        switch square.index {
        case 0: castlingRights.remove(.whiteQueenside)
        case 7: castlingRights.remove(.whiteKingside)
        case 56: castlingRights.remove(.blackQueenside)
        case 63: castlingRights.remove(.blackKingside)
        default: break
        }
    }
}

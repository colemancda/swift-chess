import ChessCore

/// Search scores, in centipawns from the side to move.
enum Score {
    /// A win right now. A mate found `n` plies from the root scores `mate - n`, so nearer
    /// mates score higher.
    static let mate = 30_000
    /// Above any score a position can have.
    static let infinity = 32_000
    /// Scores beyond this are wins or losses, not evaluations.
    static let mateBound = mate - 1_000

    static func isDecisive(_ score: Int) -> Bool {
        abs(score) > mateBound
    }
}

/// How each variant ends, as scores for the search. They follow ChessCore's `Game.outcome`.
enum Rules {

    /// The score of a position the rules have already decided before any move is made, or `nil`
    /// if the game goes on. Losers and Suicide are decided by piece counts, and every variant by
    /// the fifty-move rule.
    static func decidedScore(_ position: Position, ply: Int) -> Int? {
        let us = position.sideToMove
        switch position.variant {
        case .losers:
            // Being reduced to a bare king wins.
            if position.pieceCount(us) == 1 { return Score.mate - ply }
            if position.pieceCount(us.opposite) == 1 { return -(Score.mate - ply) }
        case .suicide:
            if position.pieceCount(us) == 0 { return Score.mate - ply }
            if position.pieceCount(us.opposite) == 0 { return -(Score.mate - ply) }
        case .normal, .crazyhouse:
            break
        }
        return position.halfmoveClock >= 100 ? 0 : nil
    }

    /// The score when the side to move has no legal move.
    static func noMovesScore(_ position: Position, inCheck: Bool, ply: Int) -> Int {
        switch position.variant {
        case .normal, .crazyhouse:
            // Checkmate loses; stalemate draws.
            return inCheck ? -(Score.mate - ply) : 0
        case .losers:
            // Whether mated or stalemated, the side with no move wins.
            return Score.mate - ply
        case .suicide:
            // The side with fewer pieces wins; equal counts draw.
            let ours = position.pieceCount(position.sideToMove)
            let theirs = position.pieceCount(position.sideToMove.opposite)
            if ours == theirs { return 0 }
            return ours < theirs ? Score.mate - ply : -(Score.mate - ply)
        }
    }
}

extension Move {

    /// The move in 16 bits, for the transposition table and killer moves: the from square, the
    /// to square and the promotion piece, or for a drop a flag, the square and the piece.
    /// No legal move packs to 0, so 0 means "no move".
    var packed: UInt16 {
        switch self {
        case let .move(from, to, promotion):
            UInt16(from.rawValue) | UInt16(to.rawValue) << 6 | UInt16(promotion?.rawValue ?? 0) << 12
        case let .drop(kind, at):
            0x8000 | UInt16(at.rawValue) << 6 | UInt16(kind.rawValue) << 12
        }
    }

    /// An index into the history table: from and to squares, or the dropped piece and square.
    var historyIndex: Int {
        switch self {
        case let .move(from, to, _): Int(from.rawValue) << 6 | Int(to.rawValue)
        case let .drop(kind, at): 4096 + Int(kind.rawValue) << 6 | Int(at.rawValue)
        }
    }

    static let historyCount = 4096 + 8 * 64
}

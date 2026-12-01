/// The result of a game as written in PGN.
public enum GameResult: String, Hashable, Sendable, Codable, CaseIterable {
    case whiteWins = "1-0"
    case blackWins = "0-1"
    case draw = "1/2-1/2"
    case undecided = "*"

    /// The win for `color`.
    public static func win(for color: PieceColor) -> GameResult {
        color == .white ? .whiteWins : .blackWins
    }
}

/// Why a game ended by the rules, without either player acting.
public enum Outcome: Hashable, Sendable {
    /// The side to move is checkmated; `winner` gave the mate.
    case checkmate(winner: PieceColor)
    /// The side to move has no legal move and is not in check.
    case stalemate
    /// Neither side has enough material to checkmate.
    case insufficientMaterial
    /// Fifty moves by each side without a capture or pawn move.
    case fiftyMoveRule
    /// The same position has occurred three times with the same side to move.
    case threefoldRepetition
    /// Losers and Suicide: `winner` has lost all its pieces (all but the king in Losers).
    case lostAllPieces(winner: PieceColor)
    /// Losers and Suicide: the game ended without a legal move and the rules give `winner` the
    /// game: the stalemated side in Losers, the side with fewer pieces in Suicide.
    case stalemateWin(winner: PieceColor)

    /// The PGN result this outcome gives.
    public var result: GameResult {
        switch self {
        case let .checkmate(winner), let .lostAllPieces(winner), let .stalemateWin(winner): .win(for: winner)
        default: .draw
        }
    }
}

extension Position {

    /// Whether neither side can possibly checkmate: king against king, king and one minor piece
    /// against king, or kings and bishops that all stand on squares of one color.
    public var hasInsufficientMaterial: Bool {
        var minors = [(square: Square, kind: PieceKind)]()
        for (square, piece) in pieces where piece.kind != .king {
            switch piece.kind {
            case .bishop, .knight:
                minors.append((square, piece.kind))
            default:
                return false
            }
        }
        if minors.count <= 1 {
            return true
        }
        let bishops = minors.filter { $0.kind == .bishop }
        guard bishops.count == minors.count else { return false }
        return Set(bishops.map(\.square.isLight)).count == 1
    }

    /// The position as compared for repetition: the en passant square only counts when an
    /// en passant capture is actually legal, and the move counters don't count.
    var repetitionKey: Position {
        var key = self
        key.halfmoveClock = 0
        key.fullmoveNumber = 1
        if let square = enPassantSquare {
            let canCapture = legalMoves().contains { move in
                guard case let .move(from, to, _) = move else { return false }
                return to == square && self[from]?.kind == .pawn
            }
            if !canCapture {
                key.enPassantSquare = nil
            }
        }
        return key
    }
}

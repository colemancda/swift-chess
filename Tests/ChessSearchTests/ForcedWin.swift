import ChessCore

/// A brute-force solver, independent of the engine: whether the side to move can force a win
/// within a number of its own moves, judging every position by ChessCore's `Game.outcome`. A
/// win counts when it comes with the attacker's move or with the defender's reply to it, as it
/// does in Suicide and Losers when the defender has to capture the last piece. The
/// tests use it to prove that a puzzle's answer is what they say it is.
enum ForcedWin {

    /// The fewest moves the side to move needs to force a win, if it can within `limit`.
    static func moves(_ position: Position, limit: Int) -> Int? {
        (1...limit).first { forces(position, within: $0) }
    }

    static func forces(_ position: Position, within moves: Int) -> Bool {
        let attacker = position.sideToMove
        for move in position.legalMoves() {
            let next = position.applyingUnchecked(move)
            switch winner(next) {
            case .some(.some(attacker)):
                return true
            case .some:
                continue
            case .none:
                // In Suicide and Losers the win can come with the defender's forced reply, so
                // the replies count even when no move of the attacker's is left.
                if defenceFails(next, attacker: attacker, moves: moves - 1) {
                    return true
                }
            }
        }
        return false
    }

    private static func defenceFails(_ position: Position, attacker: PieceColor, moves: Int) -> Bool {
        for defence in position.legalMoves() {
            let next = position.applyingUnchecked(defence)
            switch winner(next) {
            case .some(.some(attacker)):
                continue
            case .some:
                return false
            case .none:
                if moves == 0 || !forces(next, within: moves) {
                    return false
                }
            }
        }
        return true
    }

    /// `nil` while the game goes on; `.some(nil)` for a draw; otherwise the winner.
    private static func winner(_ position: Position) -> PieceColor?? {
        guard let outcome = try? Game(startPosition: position, variant: position.variant).outcome else {
            return nil
        }
        switch outcome.result {
        case .whiteWins: return .some(.white)
        case .blackWins: return .some(.black)
        default: return .some(nil)
        }
    }
}

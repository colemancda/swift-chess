import ChessCore
import Testing
@testable import ChessSearch

/// Positions with a known answer, set up for these tests, in every variant. Each forced win is
/// first proved by `ForcedWin`, a brute-force solver that uses only ChessCore's rules, so the
/// test doesn't take the engine's word for what the answer is.
struct PuzzleTests {

    struct Puzzle: CustomTestStringConvertible, Sendable {
        let name: String
        let fen: String
        var variant = Variant.normal
        /// Pieces White holds in Crazyhouse.
        var hand: [PieceKind] = []
        /// The number of moves the side to move needs to force a win.
        let winIn: Int

        var testDescription: String { name }

        func position() throws -> Position {
            var position = try Position(fen: fen, variant: variant)
            for kind in hand {
                let piece = Piece(.white, kind)
                position.setCountInHand(piece, position.countInHand(piece) + 1)
            }
            return position
        }
    }

    static let forcedWins: [Puzzle] = [
        Puzzle(name: "Back-rank mate in 1", fen: "6k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 0 1", winIn: 1),
        Puzzle(name: "Rook ladder, mate in 2", fen: "7k/8/8/8/8/8/8/RR4K1 w - - 0 1", winIn: 2),
        Puzzle(name: "Two rooks from the side, mate in 3", fen: "8/8/7k/8/8/8/1R6/R3K3 w - - 0 1", winIn: 3),
        Puzzle(name: "Crazyhouse: rook drop on the back rank, mate in 1", fen: "6k1/5ppp/8/8/8/8/8/6K1 w - - 0 1", variant: .crazyhouse, hand: [.rook], winIn: 1),
        Puzzle(name: "Crazyhouse: knight and rook in hand, mate in 1", fen: "7k/6pp/8/8/8/8/8/6K1 w - - 0 1", variant: .crazyhouse, hand: [.knight, .rook], winIn: 1),
        Puzzle(name: "Suicide: give away the last piece", fen: "8/8/8/8/8/8/1p6/R7 w - - 0 1", variant: .suicide, winIn: 1),
        Puzzle(name: "Suicide: two rooks to lose, in 2", fen: "8/8/8/8/8/1p6/8/R1R5 w - - 0 1", variant: .suicide, winIn: 2),
        Puzzle(name: "Suicide: a rook to lose against a pawn, in 2", fen: "8/8/8/2p5/8/8/8/R7 w - - 0 1", variant: .suicide, winIn: 2),
        Puzzle(name: "Losers: give away the knight", fen: "1r5k/8/8/8/8/8/8/N6K w - - 0 1", variant: .losers, winIn: 1),
        Puzzle(name: "Losers: give away both knights, in 2", fen: "1r5k/8/8/8/8/8/8/NN5K w - - 0 1", variant: .losers, winIn: 2),
    ]

    @Test(arguments: forcedWins)
    func findsTheForcedWin(_ puzzle: Puzzle) async throws {
        let position = try puzzle.position()
        // The answer, proved by brute force: a win in exactly this many moves.
        let proved = await onOwnThread { ForcedWin.moves(position, limit: puzzle.winIn) }
        #expect(proved == puzzle.winIn)

        // Bounded by depth alone, so a slow machine finds the same mate.
        let limits = SearchLimits(depth: 2 * puzzle.winIn + 2, time: Self.noTimeLimit)
        let report = try #require(await onOwnThread { Searcher(limits: limits).search(position) })
        #expect(report.isMate && report.score > 0)
        // The shortest win: a win in n moves comes with the nth move, 2n - 1 plies away, or in
        // Suicide and Losers with the forced reply to it, 2n plies away.
        #expect((2 * puzzle.winIn - 1 ... 2 * puzzle.winIn).contains(Score.mate - report.score))
        // And the engine's first move keeps the win just as close.
        let next = position.applyingUnchecked(report.bestMove)
        if puzzle.winIn > 1 {
            let stillLoses = await onOwnThread { Self.opponentLoses(next, within: puzzle.winIn - 1) }
            #expect(stillLoses)
        }
    }

    /// Long enough that only the depth limit ends a search, however slow the machine.
    private static let noTimeLimit = Duration.seconds(3600)

    /// Whether every reply in `position` still lets the side that just moved win within `moves`.
    private static func opponentLoses(_ position: Position, within moves: Int) -> Bool {
        position.legalMoves().allSatisfy { reply in
            let next = position.applyingUnchecked(reply)
            let outcome = try? Game(startPosition: next, variant: next.variant).outcome
            if let outcome {
                return outcome.result == .win(for: position.sideToMove.opposite)
            }
            return ForcedWin.forces(next, within: moves)
        }
    }

    // MARK: Tactics

    struct Tactic: CustomTestStringConvertible, Sendable {
        let name: String
        let fen: String
        /// The moves that win: the engine must play one of them, and be ahead by `gain`
        /// centipawns or more. Empty when the point is only to avoid a blunder.
        var answers: [String] = []
        var gain = 0
        /// A blunder the engine must not play.
        var blunder: String?

        var testDescription: String { name }
    }

    static let tactics: [Tactic] = [
        Tactic(name: "Take the hanging queen", fen: "4k3/8/8/3q4/8/8/3R4/4K3 w - - 0 1", answers: ["d2d5"], gain: 400),
        Tactic(name: "Knight fork of king and rook, with a pawn left to win with", fen: "r3k3/8/8/1N6/8/8/7P/4K3 w - - 0 1", answers: ["b5c7"], gain: 150),
        Tactic(name: "Bishop skewers king and rook", fen: "6r1/8/8/3k4/8/1P6/4B2K/8 w - - 0 1", answers: ["e2c4"], gain: 200),
        Tactic(name: "Win the pinned knight", fen: "4k3/8/2n5/1B6/3P4/8/8/4K3 w - - 0 1", answers: ["d4d5", "b5c6"], gain: 200),
        Tactic(name: "Don't take a defended pawn with the queen", fen: "4k3/8/4p3/3p4/8/8/8/3QK3 w - - 0 1", blunder: "d1d5"),
    ]

    @Test(arguments: tactics)
    func playsTheTactic(_ tactic: Tactic) async throws {
        let position = try Position(fen: tactic.fen)
        let limits = SearchLimits(depth: 6, time: Self.noTimeLimit)
        let report = try #require(await onOwnThread { Searcher(limits: limits).search(position) })
        if !tactic.answers.isEmpty {
            #expect(tactic.answers.contains(report.bestMove.coordinate))
            #expect(report.score >= tactic.gain)
        }
        if let blunder = tactic.blunder {
            #expect(report.bestMove.coordinate != blunder)
            #expect(report.score > 0)
        }
    }
}

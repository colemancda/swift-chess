import Foundation
import Testing
@testable import ChessCore

struct GameTests {

    private func game(_ sans: [String], from fen: String = Position.standardFEN) throws -> Game {
        var game = try Game(startPosition: Position(fen: fen))
        for san in sans {
            try game.play(san: san)
        }
        return game
    }

    @Test func foolsMateIsCheckmate() throws {
        let game = try game(["f3", "e5", "g4", "Qh4#"])
        #expect(game.outcome == .checkmate(winner: .black))
        #expect(game.result == .blackWins)
        #expect(game.isOver)
        #expect(game.sanMoves == ["f3", "e5", "g4", "Qh4#"])
    }

    @Test func noMovesAfterTheGameEnds() throws {
        var game = try game(["f3", "e5", "g4", "Qh4#"])
        #expect(throws: ChessError.self) {
            try game.play(san: "a3")
        }
    }

    @Test func stalemate() throws {
        let game = try game(["Qb6"], from: "k7/2Q5/8/8/8/8/8/K7 w - - 0 1")
        #expect(game.outcome == .stalemate)
        #expect(game.result == .draw)
    }

    @Test(arguments: [
        ("4k3/8/8/8/8/8/8/4K3 w - - 0 1", true),
        ("4k3/8/8/8/8/8/8/4KN2 w - - 0 1", true),
        ("4k3/8/8/8/8/8/8/2B1KB2 w - - 0 1", false),
        ("2b1k3/8/8/8/8/8/8/4KB2 w - - 0 1", true),
        ("1b2k3/8/8/8/8/8/8/4KB2 w - - 0 1", false),
        ("4k3/8/8/8/8/8/8/4KNN1 w - - 0 1", false),
        ("4k3/8/8/8/8/8/4P3/4K3 w - - 0 1", false),
    ])
    func insufficientMaterial(_ fen: String, _ expected: Bool) throws {
        #expect(try Position(fen: fen).hasInsufficientMaterial == expected)
    }

    @Test func threefoldRepetition() throws {
        let shuffle = ["Nf3", "Nf6", "Ng1", "Ng8"]
        let twice = try game(shuffle)
        #expect(twice.outcome == nil)
        let thrice = try game(shuffle + shuffle)
        #expect(thrice.outcome == .threefoldRepetition)
        #expect(thrice.result == .draw)
    }

    @Test func fiftyMoveRule() throws {
        let game = try game(["Kf1"], from: "4k3/8/8/8/8/8/R7/4K3 w - - 99 80")
        #expect(game.outcome == .fiftyMoveRule)
    }

    @Test func undo() throws {
        var game = try game(["f3", "e5", "g4", "Qh4#"])
        let undidOne = game.undo()
        #expect(undidOne)
        #expect(game.result == .undecided)
        #expect(game.moves.count == 3)
        let undidTwo = game.undo(2)
        #expect(undidTwo)
        #expect(game.position.fen == "rnbqkbnr/pppppppp/8/8/8/5P2/PPPPP1PP/RNBQKBNR b KQkq - 0 1")
        let undidTooMany = game.undo(5)
        #expect(!undidTooMany)
        #expect(game.moves.count == 1)
    }

    @Test func rejectsIllegalMove() throws {
        var game = try Game()
        #expect(throws: ChessError.illegalMove(Move(coordinate: "e2e5")!)) {
            try game.play(Move(coordinate: "e2e5")!)
        }
        #expect(game.moves.isEmpty)
    }

    @Test func variantGamesStartFromTheStandardPosition() throws {
        for variant in Variant.allCases {
            let game = try Game(variant: variant)
            #expect(game.position.variant == variant)
            #expect(game.position.castlingRights == (variant == .suicide ? [] : .all))
        }
    }

    @Test func codableRoundTrip() throws {
        var original = try game(["e4", "e5", "Nf3", "Nc6"])
        original.info = GameInfo(event: "Club night", city: "Lima", country: "Peru", white: "Ana", black: "Ben")
        original.result = .draw
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(Game.self, from: data)
        #expect(decoded == original)
    }

    @Test func enPassantOnlyCountsForRepetitionWhenLegal() throws {
        // After 1. e4 the FEN names e3, but no black pawn can capture there.
        let position = try Position.standard.applying(Move(coordinate: "e2e4")!)
        #expect(position.enPassantSquare == Square("e3"))
        #expect(position.repetitionKey.enPassantSquare == nil)
    }
}

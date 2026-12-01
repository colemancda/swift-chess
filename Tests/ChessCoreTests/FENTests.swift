import Testing
@testable import ChessCore

struct FENTests {

    @Test(arguments: [
        Position.standardFEN,
        "r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1",
        "rnbqkbnr/pp1ppppp/8/2p5/4P3/8/PPPP1PPP/RNBQKBNR w KQkq c6 0 2",
        "8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 b - - 12 40",
    ])
    func roundTrip(_ fen: String) throws {
        #expect(try Position(fen: fen).fen == fen)
    }

    @Test func standardPositionMatchesFEN() throws {
        #expect(Position.standard == (try Position(fen: Position.standardFEN)))
        #expect(Position.standard.fen == Position.standardFEN)
    }

    @Test func countersAreOptional() throws {
        let position = try Position(fen: "4k3/8/8/8/8/8/8/4K3 w - -")
        #expect(position.halfmoveClock == 0)
        #expect(position.fullmoveNumber == 1)
    }

    @Test func impossibleCastlingRightsAreDropped() throws {
        // The h1 rook is missing, so White can't castle kingside.
        let position = try Position(fen: "r3k2r/8/8/8/8/8/8/R3K3 w KQkq - 0 1")
        #expect(position.castlingRights == [.whiteQueenside, .blackKingside, .blackQueenside])
    }

    @Test(arguments: [
        "",
        "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP w KQkq - 0 1",
        "rnbqkbnr/pppppppp/9/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1",
        "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR x KQkq - 0 1",
        "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq e4 0 1",
        "rnbqqbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1",
        "4k3/8/8/8/8/8/8/4K3 w - - 0 1 extra",
        "4k3/4Q3/8/8/8/8/8/4K3 w - - 0 1",
        "8/8/8/8/8/8/8/4K3 w - - 0 1",
    ])
    func rejectsInvalidFEN(_ fen: String) {
        #expect(throws: ChessError.self) {
            try Position(fen: fen)
        }
    }
}

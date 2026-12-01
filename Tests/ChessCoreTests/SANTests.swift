import Testing
@testable import ChessCore

struct SANTests {

    private func move(_ coordinate: String) -> Move {
        Move(coordinate: coordinate)!
    }

    @Test func pawnAndPieceMoves() {
        let position = Position.standard
        #expect(position.san(for: move("e2e4")) == "e4")
        #expect(position.san(for: move("g1f3")) == "Nf3")
    }

    @Test func captures() throws {
        let position = try Position(fen: "rnbqkbnr/ppp1pppp/8/3p4/4P3/8/PPPP1PPP/RNBQKBNR w KQkq d6 0 2")
        #expect(position.san(for: move("e4d5")) == "exd5")
        let bishop = try Position(fen: "4k3/8/8/3p4/8/8/6B1/4K3 w - - 0 1")
        #expect(bishop.san(for: move("g2d5")) == "Bxd5")
    }

    @Test func disambiguation() throws {
        // Knights on b1 and f3 can both reach d2; knights on b1 and b3 share a file.
        let byFile = try Position(fen: "4k3/8/8/8/8/5N2/8/1N2K3 w - - 0 1")
        #expect(byFile.san(for: move("b1d2")) == "Nbd2")
        let byRank = try Position(fen: "4k3/8/8/8/8/1N6/8/1N2K3 w - - 0 1")
        #expect(byRank.san(for: move("b1d2")) == "N1d2")
        // Queens on a1, a3 and c1 can all reach b2: a1 shares a file with a3 and a rank with c1.
        let queens = try Position(fen: "8/8/8/7k/8/Q7/8/Q1Q4K w - - 0 1")
        #expect(queens.san(for: move("a1b2")) == "Qa1b2")
        #expect(queens.san(for: move("a3b2")) == "Q3b2")
        #expect(queens.san(for: move("c1b2")) == "Qcb2")
    }

    @Test func castling() throws {
        let position = try Position(fen: "r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1")
        #expect(position.san(for: move("e1g1")) == "O-O")
        #expect(position.san(for: move("e1c1")) == "O-O-O")
    }

    @Test func promotionCheckAndMate() throws {
        let promotion = try Position(fen: "8/4P3/8/8/8/8/k7/4K3 w - - 0 1")
        #expect(promotion.san(for: move("e7e8q")) == "e8=Q")
        let check = try Position(fen: "4k3/8/8/8/8/8/8/R3K3 w - - 0 1")
        #expect(check.san(for: move("a1a8")) == "Ra8+")
        let mate = try Position(fen: "6k1/5ppp/8/8/8/8/8/R5K1 w - - 0 1")
        #expect(mate.san(for: move("a1a8")) == "Ra8#")
    }

    @Test func enPassant() throws {
        let position = try Position(fen: "4k3/8/8/3pP3/8/8/8/4K3 w - d6 0 1")
        #expect(position.san(for: move("e5d6")) == "exd6")
        #expect(try position.move(fromSAN: "exd6") == move("e5d6"))
    }

    @Test(arguments: [
        ("e4", "e2e4"),
        ("Nf3", "g1f3"),
        ("Nf3+", "g1f3"),
        ("Nf3!?", "g1f3"),
    ])
    func parsesFromStart(_ san: String, _ coordinate: String) throws {
        #expect(try Position.standard.move(fromSAN: san) == move(coordinate))
    }

    @Test func parsesVariations() throws {
        let castle = try Position(fen: "r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1")
        #expect(try castle.move(fromSAN: "0-0") == move("e1g1"))
        #expect(try castle.move(fromSAN: "O-O-O") == move("e1c1"))
        let promotion = try Position(fen: "3r4/4P3/8/8/8/8/k7/4K3 w - - 0 1")
        #expect(try promotion.move(fromSAN: "e8Q") == move("e7e8q"))
        #expect(try promotion.move(fromSAN: "exd8=N") == move("e7d8n"))
        let knights = try Position(fen: "4k3/8/8/8/8/5N2/8/1N2K3 w - - 0 1")
        #expect(try knights.move(fromSAN: "Nbd2") == move("b1d2"))
        #expect(try knights.move(fromSAN: "Nb1d2") == move("b1d2"))
    }

    @Test func rejectsBadSAN() throws {
        #expect(throws: ChessError.invalidSAN("e5")) {
            try Position.standard.move(fromSAN: "e5")
        }
        let knights = try Position(fen: "4k3/8/8/8/8/5N2/8/1N2K3 w - - 0 1")
        #expect(throws: ChessError.ambiguousSAN("Nd2")) {
            try knights.move(fromSAN: "Nd2")
        }
    }

    @Test func roundTripsEveryLegalMove() throws {
        for fen in [
            Position.standardFEN,
            "r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1",
            "r3k2r/Pppp1ppp/1b3nbN/nP6/BBP1P3/q4N2/Pp1P2PP/R2Q1RK1 w kq - 0 1",
        ] {
            let position = try Position(fen: fen)
            for legal in position.legalMoves() {
                #expect(try position.move(fromSAN: position.san(for: legal)) == legal)
            }
        }
    }
}

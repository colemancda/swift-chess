import Testing
@testable import ChessCore

struct VariantTests {

    private func move(_ coordinate: String) -> Move {
        Move(coordinate: coordinate)!
    }

    private func game(_ variant: Variant, _ sans: [String], fen: String? = nil) throws -> Game {
        let start = try fen.map { try Position(fen: $0, variant: variant) } ?? .start(variant)
        var game = try Game(startPosition: start, variant: variant)
        for san in sans {
            try game.play(san: san)
        }
        return game
    }

    // MARK: Perft

    /// Suicide plays like antichess: published counts for the start position.
    @Test func suicidePerft() {
        let position = Position.start(.suicide)
        #expect([1, 2, 3, 4].map(position.perft) == [20, 400, 8_067, 153_299])
    }

    /// No piece can be dropped until one is captured, so the first plies match chess.
    @Test func crazyhousePerftMatchesChessEarly() {
        let position = Position.start(.crazyhouse)
        #expect([1, 2, 3, 4].map(position.perft) == [20, 400, 8_902, 197_281])
    }

    // MARK: Crazyhouse

    @Test func capturedPiecesChangeSidesAndCanBeDropped() throws {
        let game = try game(.crazyhouse, ["e4", "d5", "exd5"])
        let position = game.position
        #expect(position.countInHand(Piece(.white, .pawn)) == 1)
        try #require(position.sideToMove == .black)
        #expect(!position.legalMoves().contains { if case .drop = $0 { true } else { false } })

        let next = try self.game(.crazyhouse, ["e4", "d5", "exd5", "Nf6"]).position
        let drops = next.legalMoves().filter { if case .drop = $0 { true } else { false } }
        #expect(drops.contains(.drop(.pawn, at: Square("e5")!)))
        #expect(!drops.contains { $0.to.rank == 0 || $0.to.rank == 7 }, "pawns are never dropped on the first or last rank")
        #expect(drops.allSatisfy { next[$0.to] == nil })
    }

    @Test func dropsComeFromHand() throws {
        var game = try game(.crazyhouse, ["e4", "d5", "exd5", "Nf6"])
        try game.play(san: "P@e5")
        #expect(game.position.countInHand(Piece(.white, .pawn)) == 0)
        #expect(game.position[Square("e5")!] == Piece(.white, .pawn))
        #expect(throws: ChessError.self) { try game.play(.drop(.queen, at: Square("a6")!)) }
    }

    @Test func capturedPromotedPiecesGoBackAsPawns() throws {
        // White's queen on b8 was promoted; when Black takes it, Black holds a pawn.
        let start = try Position(fen: "rQ~4k1/8/8/8/8/8/8/4K3 b - - 0 1", variant: .crazyhouse)
        #expect(start.isPromoted(Square("b8")!))
        let after = try start.applying(move("a8b8"))
        #expect(after.countInHand(Piece(.black, .pawn)) == 1)
        #expect(after.countInHand(Piece(.black, .queen)) == 0)
        #expect(!after.isPromoted(Square("b8")!))
    }

    @Test func promotionIsRemembered() throws {
        let start = try Position(fen: "4k3/1P6/8/8/8/8/8/4K3 w - - 0 1", variant: .crazyhouse)
        let after = try start.applying(move("b7b8q"))
        #expect(after.isPromoted(Square("b8")!))
        #expect(after.fen.hasPrefix("1Q~2k3/"))
    }

    @Test func dropCanMate() throws {
        // A rook dropped on the back rank mates the king boxed in by its own pawns.
        let start = try Position(fen: "6k1/5ppp/8/8/8/8/8/K7[R] w - - 0 1", variant: .crazyhouse)
        var game = try Game(startPosition: start, variant: .crazyhouse)
        try game.play(san: "R@e8")
        #expect(game.outcome == .checkmate(winner: .white))
        #expect(game.sanMoves == ["R@e8#"])
    }

    @Test func fenWithHoldingsRoundTrips() throws {
        let fen = "r1bqkbnr/ppp2ppp/2n5/3pP3/8/8/PPPP1PPP/RNBQKBNR[Pp] w KQkq - 0 4"
        let position = try Position(fen: fen, variant: .crazyhouse)
        #expect(position.countInHand(Piece(.white, .pawn)) == 1)
        #expect(position.countInHand(Piece(.black, .pawn)) == 1)
        #expect(position.fen == fen)
    }

    @Test func crazyhouseHasNoInsufficientMaterialDraw() throws {
        let start = try Position(fen: "4k3/8/8/8/8/8/8/4K3[Q] w - - 0 1", variant: .crazyhouse)
        let game = try Game(startPosition: start, variant: .crazyhouse)
        #expect(game.outcome == nil)
    }

    // MARK: Suicide

    @Test func suicideCapturesAreCompulsory() throws {
        let position = try game(.suicide, ["e4", "d5"]).position
        #expect(position.legalMoves() == [move("e4d5")])
    }

    @Test func suicideKingIsAnOrdinaryPiece() throws {
        // White's king can be captured, may walk into attack, and doesn't castle.
        let position = try Position(fen: "4k3/8/8/8/8/8/3q4/R3K2R w KQ - 0 1", variant: .suicide)
        #expect(position.castlingRights.isEmpty)
        #expect(!position.isCheck)
        #expect(position.legalMoves() == [move("e1d2")], "the only capture")
        let black = try Position(fen: "4k3/8/8/8/8/8/3q4/4K3 b - - 0 1", variant: .suicide)
        #expect(black.legalMoves().contains(move("d2e1")), "the king can be taken")
    }

    @Test func suicidePawnsCanPromoteToKings() throws {
        let position = try Position(fen: "8/1P6/8/8/8/8/8/7k w - - 0 1", variant: .suicide)
        #expect(position.legalMoves().contains(move("b7b8k")))
        #expect(position.san(for: move("b7b8k")) == "b8=K")
    }

    @Test func suicideLosingEveryPieceWins() throws {
        // Black must take White's last piece, and White, left with nothing, wins.
        let empty = try game(.suicide, ["Qxh1"], fen: "8/8/8/8/8/8/8/q6Q b - - 0 1")
        #expect(empty.outcome == .lostAllPieces(winner: .white))
        #expect(empty.result == .whiteWins)
    }

    @Test func suicideStalemateGoesToFewerPieces() throws {
        // White's pawn is blocked and has nothing to capture; White has fewer pieces and wins.
        let position = try Position(fen: "8/8/8/8/p7/P7/8/7r w - - 0 1", variant: .suicide)
        let game = try Game(startPosition: position, variant: .suicide)
        #expect(position.legalMoves().isEmpty)
        #expect(game.outcome == .stalemateWin(winner: .white))
    }

    // MARK: Losers

    @Test func losersCapturesAreCompulsoryButKingsStaySafe() throws {
        let position = try game(.losers, ["e4", "d5"]).position
        #expect(position.legalMoves() == [move("e4d5")])
        // A capture that would leave the king in check isn't allowed, so the king must step out.
        let pinned = try Position(fen: "4k3/4r3/8/8/8/3p4/4N3/4K3 w - - 0 1", variant: .losers)
        #expect(!pinned.legalMoves().contains(move("e2d4")))
        #expect(!pinned.legalMoves().contains { pinned.isCapture($0) && $0.from == Square("e2") })
    }

    @Test func losersBareKingWins() throws {
        let game = try game(.losers, ["Qxa1"], fen: "4k3/8/8/8/8/8/K7/Q6q b - - 0 1")
        #expect(game.outcome == .lostAllPieces(winner: .white))
    }

    @Test func losersMatedSideWins() throws {
        let game = try game(.losers, ["Ra8#"], fen: "6k1/5ppp/8/8/8/8/8/R5K1 w - - 0 1")
        #expect(game.outcome == .checkmate(winner: .black))
        #expect(game.result == .blackWins)
    }
}

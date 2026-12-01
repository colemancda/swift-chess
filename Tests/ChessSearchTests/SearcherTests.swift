import ChessCore
import Testing
@testable import ChessSearch

/// The search on positions with a known answer. The positions were set up for these tests.
struct SearcherTests {

    private func search(_ fen: String, variant: Variant = .normal, depth: Int, hand: [Piece] = []) throws -> SearchReport {
        var position = try Position(fen: fen, variant: variant)
        for piece in hand {
            position.setCountInHand(piece, position.countInHand(piece) + 1)
        }
        let searcher = Searcher(limits: SearchLimits(depth: depth, time: .seconds(60)))
        return try #require(searcher.search(position))
    }

    private func move(_ coordinate: String) -> Move {
        Move(coordinate: coordinate)!
    }

    // MARK: Mates

    @Test func backRankMateInOne() throws {
        let report = try search("6k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 0 1", depth: 2)
        #expect(report.bestMove == move("d1d8"))
        #expect(report.isMate && report.score > 0)
    }

    @Test func queenTakesF7MateInOne() throws {
        let report = try search("r1bqkb1r/pppp1ppp/2n2n2/4p2Q/2B1P3/8/PPPP1PPP/RNB1K1NR w KQkq - 4 4", depth: 2)
        #expect(report.bestMove == move("h5f7"))
    }

    /// Two rooks: one shuts the king on the back rank (Ra7 or Rb7), the other mates.
    @Test func rookLadderMateInTwo() throws {
        let start = try Position(fen: "7k/8/8/8/8/8/R7/1R4K1 w - - 0 1")
        let report = try search(start.fen, depth: 4)
        #expect(report.isMate && report.score > 0)
        // Play it out: the line the search expects ends in checkmate after three plies.
        #expect(report.principalVariation.count >= 3)
        var position = start
        for move in report.principalVariation.prefix(3) {
            try position.play(move)
        }
        #expect(position.isCheckmate)
    }

    @Test func seesItIsMated() throws {
        // Black to move, and White mates next move whatever Black does.
        let report = try search("7k/R7/8/2p5/8/8/8/1R4K1 b - - 0 1", depth: 3)
        #expect(report.isMate && report.score < 0)
    }

    @Test func avoidsStalemateWhenWinning() throws {
        // Qb6 or Qc7 would stalemate the king on a8; White should keep winning instead.
        let report = try search("k7/8/1K6/8/8/8/8/2Q5 w - - 0 1", depth: 3)
        let after = try Position(fen: "k7/8/1K6/8/8/8/8/2Q5 w - - 0 1").applying(report.bestMove)
        #expect(!after.isStalemate)
        #expect(report.score > 500)
    }

    // MARK: Tactics

    @Test func takesAHangingQueen() throws {
        let report = try search("4k3/8/8/3q4/8/8/3R4/4K3 w - - 0 1", depth: 3)
        #expect(report.bestMove == move("d2d5"))
    }

    @Test func knightForkWinsTheRook() throws {
        let report = try search("r3k3/8/8/1N6/8/8/8/4K3 w - - 0 1", depth: 4)
        #expect(report.bestMove == move("b5c7"))
    }

    /// Black is winning, but both of White's king moves repeat earlier positions of the game,
    /// so the search scores the position as a draw.
    @Test func repetitionIsADraw() throws {
        let position = try Position(fen: "8/7r/8/8/8/2k5/8/K7 w - - 10 60")
        let alone = try #require(Searcher(limits: SearchLimits(depth: 3, time: .seconds(10))).search(position))
        #expect(alone.score < -300)

        let afterKa2 = try position.applying(move("a1a2")).zobristKey
        let afterKb1 = try position.applying(move("a1b1")).zobristKey
        // Positions two and four plies back have the same side to move as the root's children.
        let searcher = Searcher(limits: SearchLimits(depth: 3, time: .seconds(10)), gameKeys: [0, afterKb1, 0, afterKa2])
        let report = try #require(searcher.search(position))
        #expect(report.score == 0)
    }

    // MARK: Variants

    /// Suicide: giving away the last piece wins. Rc1 forces bxc1, and White has nothing left.
    @Test func suicideGivesAwayTheLastPiece() throws {
        let report = try search("8/8/8/8/8/8/1p6/R7 w - - 0 1", variant: .suicide, depth: 3)
        #expect(report.bestMove == move("a1c1"))
        #expect(report.isMate && report.score > 0)
    }

    /// Losers: being left with a bare king wins. Nb3 forces Rxb3.
    @Test func losersGivesAwayTheKnight() throws {
        let report = try search("1r5k/8/8/8/8/8/8/N6K w - - 0 1", variant: .losers, depth: 3)
        #expect(report.bestMove == move("a1b3"))
        #expect(report.isMate && report.score > 0)
    }

    /// Crazyhouse: a queen in hand mates by dropping next to the king.
    @Test func crazyhouseDropMate() throws {
        let start = try Position(fen: "k7/8/1K6/8/8/8/8/8 w - - 0 1", variant: .crazyhouse)
        let report = try search(start.fen, variant: .crazyhouse, depth: 2, hand: [Piece(.white, .queen)])
        guard case let .drop(kind, _) = report.bestMove else {
            Issue.record("Expected a drop, got \(report.bestMove)")
            return
        }
        #expect(kind == .queen)
        var position = start
        position.setCountInHand(Piece(.white, .queen), 1)
        #expect(try position.applying(report.bestMove).isCheckmate)
    }

    @Test(arguments: Variant.allCases)
    func playsLegalGames(_ variant: Variant) throws {
        var game = try Game(variant: variant)
        for ply in 0..<40 where !game.isOver {
            let searcher = Searcher(limits: SearchLimits(depth: 2, time: .seconds(5), noise: 20, seed: UInt64(ply)))
            let report = try #require(searcher.search(game.position))
            try game.play(report.bestMove)
        }
        #expect(game.moves.count > 0)
    }

    // MARK: Limits

    @Test func stopsWhenSignalled() throws {
        let signal = StopSignal()
        signal.stop()
        let searcher = Searcher(limits: SearchLimits(depth: 30, time: .seconds(60)), signal: signal)
        let report = try #require(searcher.search(.standard))
        #expect(Position.standard.isLegal(report.bestMove))
    }

    @Test func honoursTheTimeLimit() throws {
        let clock = ContinuousClock()
        let started = clock.now
        let searcher = Searcher(limits: SearchLimits(depth: 30, time: .milliseconds(300)))
        let report = try #require(searcher.search(.standard))
        #expect(clock.now - started < .seconds(2))
        #expect(report.depth >= 1)
    }

    @Test func reportsEachIteration() throws {
        var depths = [Int]()
        let searcher = Searcher(limits: SearchLimits(depth: 4, time: .seconds(30))) { depths.append($0.depth) }
        _ = searcher.search(.standard)
        #expect(depths == [1, 2, 3, 4])
    }

    @Test func noMoveNoResult() throws {
        let mated = try Position(fen: "R5k1/5ppp/8/8/8/8/8/6K1 b - - 0 1")
        #expect(Searcher(limits: SearchLimits(depth: 3, time: .seconds(5))).search(mated) == nil)
    }
}

/// ChessCore's Zobrist keys, which the search depends on.
struct ZobristTests {

    @Test func samePositionSameKey() throws {
        var byKnights = Position.standard
        for move in ["g1f3", "g8f6", "f3g1", "f6g8"] {
            try byKnights.play(Move(coordinate: move)!)
        }
        #expect(byKnights.zobristKey == Position.standard.zobristKey)
    }

    @Test func sideCastlingAndEnPassantChangeTheKey() throws {
        let start = Position.standard.zobristKey
        var blackToMove = Position.standard
        blackToMove.sideToMove = .black
        #expect(blackToMove.zobristKey != start)
        var noCastling = Position.standard
        noCastling.castlingRights = []
        #expect(noCastling.zobristKey != start)
        let withEnPassant = try Position(fen: "rnbqkbnr/pppp1ppp/8/8/3Pp3/8/PPP1PPPP/RNBQKBNR b KQkq d3 0 2")
        var without = withEnPassant
        without.enPassantSquare = nil
        #expect(withEnPassant.zobristKey != without.zobristKey)
    }

    @Test func piecesInHandChangeTheKey() throws {
        let board = try Position(fen: "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1", variant: .crazyhouse)
        var holding = board
        holding.setCountInHand(Piece(.white, .knight), 1)
        var holdingTwo = board
        holdingTwo.setCountInHand(Piece(.white, .knight), 2)
        #expect(Set([board.zobristKey, holding.zobristKey, holdingTwo.zobristKey]).count == 3)
    }

    @Test func movesCountersDontChangeTheKey() throws {
        var later = Position.standard
        later.halfmoveClock = 7
        later.fullmoveNumber = 12
        #expect(later.zobristKey == Position.standard.zobristKey)
    }
}

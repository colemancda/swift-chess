import Testing
@testable import ChessCore

struct PGNTests {

    @Test func writesApplesTagLayout() throws {
        var game = try Game()
        for san in ["e4", "e5", "Nf3", "Nc6", "Bb5"] {
            try game.play(san: san)
        }
        game.info = GameInfo(
            event: "Casual Game",
            city: "Cupertino",
            country: "USA",
            date: "2026.11.30",
            time: "21:00:00",
            white: "Miller, Alsey",
            black: "Engine"
        )
        let text = PGN.string(for: game, additionalTags: [("BlackType", "program")])
        #expect(text == """
            [Event "Casual Game"]
            [Site "Cupertino, USA"]
            [Date "2026.11.30"]
            [Round "-"]
            [White "Miller, Alsey"]
            [Black "Engine"]
            [Result "*"]
            [Time "21:00:00"]
            [BlackType "program"]

            1. e4 e5 2. Nf3 Nc6 3. Bb5 *

            """)
    }

    @Test func writesSetUpForCustomStart() throws {
        var game = try Game(startPosition: Position(fen: "4k3/8/8/8/8/8/4P3/4K3 b - - 0 30"))
        try game.play(san: "Kd7")
        let text = PGN.string(for: game)
        #expect(text.contains("[SetUp \"1\"]\n[FEN \"4k3/8/8/8/8/8/4P3/4K3 b - - 0 30\"]\n"))
        #expect(text.hasSuffix("\n30... Kd7 *\n"))
        #expect(text.contains("[Event \"?\"]\n[Site \"?\"]\n[Date \"????.??.??\"]"))
    }

    /// Morphy's "Opera Game" (Paris, 1858), long enough to wrap and ending in mate.
    static let operaGame = """
        1. e4 e5 2. Nf3 d6 3. d4 Bg4 4. dxe5 Bxf3 5. Qxf3 dxe5 6. Bc4 Nf6 7. Qb3 Qe7
        8. Nc3 c6 9. Bg5 b5 10. Nxb5 cxb5 11. Bxb5+ Nbd7 12. O-O-O Rd8 13. Rxd7 Rxd7
        14. Rd1 Qe6 15. Bxd7+ Nxd7 16. Qb8+ Nxb8 17. Rd8# 1-0
        """

    @Test func wrapsLongMovetextAndEndsInMate() throws {
        let game = try PGN.game(from: Self.operaGame)
        #expect(game.moves.count == 33)
        #expect(game.outcome == .checkmate(winner: .white))
        #expect(game.result == .whiteWins)
        let text = PGN.string(for: game)
        let movetext = text.split(separator: "\n").drop { $0.hasPrefix("[") }
        #expect(movetext.count > 1)
        #expect(movetext.allSatisfy { $0.count <= 79 })
        #expect(text.hasSuffix("Qb8+ Nxb8 17. Rd8# 1-0\n"))
        #expect(try PGN.game(from: text) == game)
    }

    @Test func roundTrip() throws {
        var game = try Game()
        for san in ["d4", "d5", "c4", "e6", "Nc3", "Nf6", "Bg5", "Be7", "e3", "O-O"] {
            try game.play(san: san)
        }
        game.info = GameInfo(event: "Test", city: "Lima", country: "Peru", date: "2026.11.30", white: "A", black: "B")
        game.result = .draw
        let read = try PGN.game(from: PGN.string(for: game))
        #expect(read == game)
    }

    @Test func readsCommentsVariationsAndGlyphs() throws {
        let text = """
            [Event "Annotated"]
            [Site "Havana, Cuba"]
            [Result "1-0"]
            [WhiteType: "program"]

            1. e4 {King's pawn} e5 2. Nf3 $1 Nc6 (2... d6 3. d4 {Philidor} (3. Bc4)) 3. Bb5 a6!?
            ; a line comment
            4. Ba4 Nf6 5. 0-0 1-0
            """
        let game = try PGN.game(from: text)
        #expect(game.sanMoves == ["e4", "e5", "Nf3", "Nc6", "Bb5", "a6", "Ba4", "Nf6", "O-O"])
        #expect(game.result == .whiteWins)
        #expect(game.info.event == "Annotated")
        #expect(game.info.city == "Havana")
        #expect(game.info.country == "Cuba")
    }

    @Test func readsMoveNumbersJoinedToMoves() throws {
        let game = try PGN.game(from: "1.e4 e5 2.Nf3 *")
        #expect(game.sanMoves == ["e4", "e5", "Nf3"])
        #expect(game.result == .undecided)
    }

    @Test func readsOnlyTheFirstGame() throws {
        let text = """
            [Event "One"]

            1. e4 *

            [Event "Two"]

            1. d4 *
            """
        let game = try PGN.game(from: text)
        #expect(game.info.event == "One")
        #expect(game.sanMoves == ["e4"])
    }

    @Test func reportsIllegalMoves() {
        #expect(throws: ChessError.self) {
            try PGN.game(from: "1. e4 e5 2. Ke3 *")
        }
    }

    @Test func readsAndWritesVariants() throws {
        let text = "[Variant \"crazyhouse\"]\n\n1. e4 d5 2. exd5 Nf6 3. P@e5 *"
        let game = try PGN.game(from: text)
        #expect(game.variant == .crazyhouse)
        #expect(game.sanMoves.last == "P@e5")
        let written = PGN.string(for: game)
        #expect(written.contains("[Variant \"crazyhouse\"]"))
        #expect(!written.contains("[FEN"))
        #expect(try PGN.game(from: written) == game)
    }

    @Test func rejectsUnknownVariant() {
        #expect(throws: ChessError.self) {
            try PGN.game(from: "[Variant \"bughouse\"]\n\n1. e4 *")
        }
    }
}

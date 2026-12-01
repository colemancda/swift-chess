import Foundation
import Testing
@testable import ChessCore

struct GameFileTests {

    @Test func jsonRoundTrip() throws {
        var game = try Game()
        try game.play(san: "e4")
        try game.play(san: "c5")
        game.info.white = "Ana"
        let file = GameFile(game: game, white: .human, black: .engine, engineLevel: 5)
        let read = try GameFile(data: file.data())
        #expect(read == file)
        #expect(read.version == GameFile.currentVersion)
    }

    @Test func pgnRoundTripKeepsPlayerKinds() throws {
        var game = try Game()
        try game.play(san: "d4")
        let file = GameFile(game: game, white: .engine, black: .human)
        let text = file.pgn()
        #expect(text.contains("[WhiteType \"program\"]"))
        #expect(!text.contains("BlackType"))
        let read = try GameFile(pgn: text)
        #expect(read.white == .engine && read.black == .human)
        #expect(read.game.moves == game.moves)
    }

    @Test func readsChessAppEngineTags() throws {
        let read = try GameFile(pgn: "[BlackType: \"program\"]\n\n1. e4 *")
        #expect(read.white == .human && read.black == .engine)
    }

    @Test func rejectsNewerVersion() throws {
        var file = GameFile(game: try Game())
        file.version = GameFile.currentVersion + 1
        let data = try JSONEncoder().encode(file)
        #expect(throws: ChessError.self) {
            try GameFile(data: data)
        }
    }

    @Test func rejectsIllegalMovesInJSON() throws {
        let json = """
            {"version":1,"white":"human","black":"engine",
             "game":{"variant":"normal","startPosition":"\(Position.standardFEN)",
                     "moves":["e2e4","e2e4"],"info":{"event":"","city":"","country":"","date":"","time":"","white":"","black":""},
                     "result":"*"}}
            """
        #expect(throws: ChessError.self) {
            try GameFile(data: Data(json.utf8))
        }
    }

    /// A property list shaped like the ones Apple's Chess saves: engine moves, one per line, with
    /// uppercase promotion letters for White, and its own player and level keys.
    @Test func importsChessAppGameWithMoves() throws {
        let plist = chessAppPlist([
            "Variant": "normal",
            "WhiteType": "human",
            "BlackType": "program",
            "White": "Alsey Miller",
            "Black": "Computer",
            "Event": "Casual Game",
            "City": "Cupertino",
            "Country": "USA",
            "StartDate": "2026.11.30",
            "StartTime": "21:00:00",
            "Result": "*",
            "Position": "ignored when there are moves",
            "Holding": "[] []",
            "Moves": "e2e4\ne7e5\ng1f3\nb8c6\nf1b5\na7a6\n",
            "MBCSearchTime": 7,
        ])
        let file = try GameFile(chessAppGame: plist)
        #expect(file.game.sanMoves == ["e4", "e5", "Nf3", "Nc6", "Bb5", "a6"])
        #expect(file.white == .human)
        #expect(file.black == .engine)
        #expect(file.engineLevel == 7)
        #expect(file.game.info.event == "Casual Game")
        #expect(file.game.info.city == "Cupertino")
        #expect(file.game.info.white == "Alsey Miller")
        #expect(file.game.result == .undecided)
    }

    @Test func importsChessAppPromotion() throws {
        let plist = chessAppPlist([
            "Variant": "normal",
            "Position": "",
            "Moves": "",
        ])
        let start = try GameFile(chessAppGame: plist)
        #expect(start.game.position == .standard)

        let promotion = chessAppPlist([
            "Position": "4k3/1P6/8/8/8/8/8/4K3 w - - 0 1",
            "Moves": "",
            "Result": "1-0",
        ])
        var file = try GameFile(chessAppGame: promotion)
        #expect(file.game.startPosition.fen == "4k3/1P6/8/8/8/8/8/4K3 w - - 0 1")
        #expect(file.game.result == .whiteWins)
        file.game.result = .undecided
        try file.game.play(Move(coordinate: "b7b8Q")!)
        #expect(file.game.lastMove == .move(from: Square("b7")!, to: Square("b8")!, promotion: .queen))
    }

    @Test func importsChessAppVariant() throws {
        let plist = chessAppPlist(["Variant": "crazyhouse", "Moves": "e2e4\nd7d5\ne4d5\ng8f6\n"])
        let file = try GameFile(chessAppGame: plist)
        #expect(file.game.variant == .crazyhouse)
        #expect(file.game.position.countInHand(Piece(.white, .pawn)) == 1)
    }

    @Test func rejectsUnknownChessAppVariantByFallingBackToNormal() throws {
        let file = try GameFile(chessAppGame: chessAppPlist(["Variant": "bughouse", "Moves": ""]))
        #expect(file.game.variant == .normal)
    }

    @Test func rejectsNonPropertyList() {
        #expect(throws: ChessError.self) {
            try GameFile(chessAppGame: Data("not a plist".utf8))
        }
    }

    private func chessAppPlist(_ dictionary: [String: Any]) -> Data {
        try! PropertyListSerialization.data(fromPropertyList: dictionary, format: .xml, options: 0)
    }
}

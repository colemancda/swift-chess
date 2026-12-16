import ChessCore
import Foundation
import Testing
@testable import ChessEngine

struct EngineEventTests {

    private func move(_ coordinate: String) -> Move {
        Move(coordinate: coordinate)!
    }

    @Test(arguments: [
        ("move e2e4", EngineEvent.move(Move(coordinate: "e2e4")!)),
        ("move e7e8q", .move(Move(coordinate: "e7e8q")!)),
        ("move P@e4", .move(.drop(.pawn, at: Square("e4")!))),
        ("ponder d7d5", .ponder(Move(coordinate: "d7d5")!)),
        ("Legal move: e2e4", .legalMove(Move(coordinate: "e2e4")!)),
        ("Illegal move: e2e5", .illegalMove("e2e5")),
        ("Illegal move (in check): e1e2", .illegalMove("(in check): e1e2")),
        ("pong 42", .pong(42)),
        ("tellics set 1 Sjeng 11.2 (2001-9-28/255)", .newGame),
        ("1-0 {White mates}", .result(.whiteWins, reason: "White mates")),
        ("0-1 {Black mates}", .result(.blackWins, reason: "Black mates")),
        ("1/2-1/2 {Fifty move rule}", .result(.draw, reason: "Fifty move rule")),
        ("tellics whisper d4 +0.25 Nf6 Nc3 e5 n: 794", .evaluation(depth: 4, score: 0.25)),
        ("tellics whisper d12 -1.50 Qxd5", .evaluation(depth: 12, score: -1.5)),
        ("tellics whisper", .output("tellics whisper")),
        ("Time for move : 650", .output("Time for move : 650")),
        ("move", .output("move")),
        ("move xyz", .output("move xyz")),
    ])
    func parses(_ line: String, _ expected: EngineEvent) {
        #expect(EngineEvent(line: line) == expected)
    }

    @Test func trimsCarriageReturns() {
        #expect(EngineEvent(line: "move g1f3\r") == .move(move("g1f3")))
    }
}

struct EngineCommandTests {

    @Test(arguments: [
        (EngineCommand.xboard, "xboard\n"),
        (.confirmMoves, "confirm_moves\n"),
        (.new, "new\n"),
        (.variant(.normal), ""),
        (.variant(.crazyhouse), "variant crazyhouse\n"),
        (.force, "force\n"),
        (.go, "go\n"),
        (.move(Move(coordinate: "e7e8q")!), "e7e8q\n"),
        (.move(.drop(.knight, at: Square("f3")!)), "N@f3\n"),
        (.remove, "remove\n"),
        (.undo, "undo\n"),
        (.moveNow, "?"),
        (.searchDepth(6), "sd 6\n"),
        (.setBoard(Position.standardFEN), "setboard \(Position.standardFEN)\n"),
        (.ping(3), "ping 3\n"),
        (.pondering(true), "hard\n"),
        (.pondering(false), "easy\n"),
        (.post, "post\n"),
        (.quit, "quit\n"),
    ])
    func text(_ command: EngineCommand, _ expected: String) {
        #expect(command.text == expected)
    }
}

struct EngineLevelTests {

    @Test func matchesChessSearchDepths() {
        let depths = EngineLevel.range.map { EngineLevel(clamping: $0).searchDepth }
        #expect(depths == [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 20, 30])
    }

    @Test func matchesChessDisplayedSeconds() {
        let seconds = EngineLevel.range.map { EngineLevel(clamping: $0).approximateSeconds }
        #expect(seconds == [0, 0, 0, 0, 2, 4, 8, 16, 32, 64, 128, 256])
    }

    @Test func clampsAndValidates() {
        #expect(EngineLevel(clamping: 0) == .fastest)
        #expect(EngineLevel(clamping: 99) == .strongest)
        #expect(EngineLevel(rawValue: 13) == nil)
        #expect(EngineLevel.default.rawValue == 5)
    }
}

#if os(macOS) || os(Linux)
struct EngineLocatorTests {

    @Test func searchOrder() {
        let candidates = EngineLocator.candidates(
            bundle: .main,
            environment: ["SJENG_PATH": "/opt/sjeng", "PATH": "/usr/local/bin:/usr/bin"]
        ).map(\.path)
        #expect(candidates.first == "/opt/sjeng")
        #expect(candidates.contains { $0.hasSuffix("/Contents/Helpers/sjeng") })
        if let executable = Bundle.main.executableURL {
            #expect(candidates.contains(executable.deletingLastPathComponent().appendingPathComponent("sjeng").path))
        }
        #expect(candidates.suffix(3) == ["/usr/local/bin/sjeng", "/usr/bin/sjeng", "/usr/games/sjeng"])
    }

    @Test func findsExecutableFromEnvironment() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let fake = directory.appendingPathComponent("sjeng")
        try Data("#!/bin/sh\n".utf8).write(to: fake)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fake.path)

        let found = EngineLocator.locate(bundle: .main, environment: ["SJENG_PATH": fake.path, "PATH": ""])
        #expect(found == fake)
    }
}
#endif

#if os(macOS) || os(Linux)
import ChessCore
import ChessEngine
import Foundation
import Testing
@testable import ChessSearch

/// Sends the same commands to sjeng and to SwiftEngine, and checks they answer alike: the same
/// moves accepted and rejected, take-backs and set-up positions handled the same, and a move
/// from each when it is its turn. The moves they choose may differ; their legality may not.
struct SjengParityTests {

    /// What a test compares: the answers to each command, with each engine's own choice of move
    /// replaced by whether it was legal for the side to move.
    private func transcript(_ engine: any EngineConnection) async throws -> [String] {
        let log = EventLog(engine)
        try await engine.start()
        var lines = [String]()
        // The game as the engine should see it: the positions so far, latest last.
        var positions = [Position.standard]
        var pings = 0

        /// Keeps the model in step with a command, as the xboard protocol defines it.
        func model(_ command: EngineCommand) throws {
            switch command {
            case let .move(move) where positions.last!.isLegal(move):
                positions.append(positions.last!.applyingUnchecked(move))
            case .remove:
                positions.removeLast(2)
            case .undo:
                positions.removeLast()
            case let .setBoard(fen):
                positions = [try Position(fen: fen)]
            default:
                break
            }
        }

        /// Sends commands, then a ping, and records the answers up to the pong.
        func send(_ commands: [EngineCommand]) async throws {
            pings += 1
            let ping = pings
            for command in commands {
                try model(command)
            }
            await log.clear()
            await engine.send(commands + [.ping(ping)])
            _ = try await log.next { $0 == .pong(ping) }
            for event in await log.events {
                switch event {
                case let .legalMove(move): lines.append("legal \(move)")
                case .illegalMove: lines.append("illegal")
                case let .pong(number): lines.append("pong \(number)")
                default: break
                }
            }
        }

        /// Sends commands that make the engine move, and records whether its move was legal.
        func awaitEngineMove(after commands: [EngineCommand]) async throws {
            for command in commands {
                try model(command)
            }
            await log.clear()
            await engine.send(commands)
            guard case let .move(move) = try await log.next({ if case .move = $0 { true } else { false } }) else { return }
            let position = positions.last!
            lines.append(position.isLegal(move) ? "engine moved legally" : "engine moved illegally: \(move)")
            positions.append(position.applyingUnchecked(move))
        }

        func move(_ coordinate: String) -> EngineCommand {
            .move(Move(coordinate: coordinate)!)
        }

        await engine.send([.xboard, .confirmMoves, .new, .searchDepth(2), .pondering(false), .force])
        _ = try await log.next { $0 == .newGame }

        // Legal moves, then moves from an empty square, for the wrong side and through pieces.
        try await send([move("e2e4"), move("e7e5")])
        try await send([move("e2e5"), move("d8h4"), move("f1a6"), move("g1f3")])
        // Take back two moves, then one.
        try await send([.remove, move("d2d4"), move("d7d5")])
        try await send([.undo, move("g8f6")])
        // A set-up position with Black to move: a White move is illegal there.
        try await send([.setBoard("r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R b KQkq - 2 3"), move("f1c4"), move("g8f6")])
        // Switching sides in the middle of the game: the engine takes White, then answers Black.
        try await awaitEngineMove(after: [.go])
        let reply = positions.last!.legalMoves()[0]
        try await awaitEngineMove(after: [.move(reply)])
        try await send([.force])
        await engine.stop()
        return lines
    }

    @Test func swiftEngineAnswersLikeSjeng() async throws {
        let sjeng = SjengEngine(configuration: .init(
            executable: try Self.executable(),
            workingDirectory: FileManager.default.temporaryDirectory.appendingPathComponent("SjengParityTests-\(UUID().uuidString)"),
            resources: Self.resources
        ))
        let expected = try await transcript(sjeng)
        let actual = try await transcript(SwiftEngine())
        #expect(actual == expected)
        #expect(expected.contains("illegal") && expected.contains("engine moved legally"))
    }

    // MARK: Engine location

    private final class BundleMarker {}

    static func executable() throws -> URL {
        if let path = ProcessInfo.processInfo.environment[EngineLocator.environmentVariable] {
            return URL(fileURLWithPath: path)
        }
        #if os(macOS)
        let products = Bundle(for: BundleMarker.self).bundleURL.deletingLastPathComponent()
        #else
        let products = Bundle.main.bundleURL
        #endif
        let url = products.appendingPathComponent("sjeng")
        guard FileManager.default.isExecutableFile(atPath: url.path) else {
            throw EngineError.executableNotFound
        }
        return url
    }

    static var resources: [URL] {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return ["normal.opn", "sjeng.rc"].map {
            root.appendingPathComponent("Resources/sjeng").appendingPathComponent($0)
        }
    }
}
#endif

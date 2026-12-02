#if os(macOS) || os(Linux)
import ChessCore
import ChessEngine
import Foundation
import Testing
@testable import ChessGame

/// Plays real games against the sjeng built from the submodule.
@MainActor
struct SjengGameTests {

    private func controller(_ players: Players, level: Int = 2) throws -> GameController {
        let executable = try Self.executable()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("SjengGameTests-\(UUID().uuidString)")
        let controller = GameController(
            file: GameFile(game: try Game(), white: players.white, black: players.black, engineLevel: level)
        ) {
            SjengEngine(configuration: .init(executable: executable, workingDirectory: directory, resources: Self.resources))
        }
        controller.automaticMoveDelay = .zero
        return controller
    }

    /// Plays the first legal move for the person and waits for the engine's answer.
    private func playRound(_ controller: GameController) async throws {
        let before = controller.game.moves.count
        guard let move = controller.game.position.legalMoves().first, case let .move(from, to, _) = move else { return }
        await controller.drop(from: from, to: to)
        if controller.game.position.needsPromotion(from: from, to: to) {
            await controller.completePromotion(.queen)
        }
        try await waitUntil(timeout: .seconds(30)) {
            controller.state == .gameOver
                || (controller.state == .waitingForHuman && controller.game.moves.count == before + 2)
        }
    }

    @Test func personAgainstSjeng() async throws {
        let controller = try controller(.humanVsEngine)
        await controller.start()
        #expect(controller.state == .waitingForHuman)
        for _ in 0..<4 where !controller.game.isOver {
            try await playRound(controller)
        }
        #expect(controller.game.moves.count >= 8 || controller.game.isOver)
        #expect(controller.engineProblem == nil)
        await controller.shutdown()
    }

    @Test func takeBackAgainstSjeng() async throws {
        let controller = try controller(.humanVsEngine)
        await controller.start()
        try await playRound(controller)
        #expect(controller.canTakeBack)
        await controller.takeBack()
        #expect(controller.game.moves.isEmpty)
        try await playRound(controller)
        #expect(controller.game.moves.count == 2)
        #expect(controller.engineProblem == nil)
        await controller.shutdown()
    }

    @Test func sjengAsWhite() async throws {
        let controller = try controller(.engineVsHuman)
        await controller.start()
        try await waitUntil(timeout: .seconds(30)) { controller.state == .waitingForHuman }
        #expect(controller.game.moves.count == 1)
        try await playRound(controller)
        #expect(controller.game.moves.count == 3)
        await controller.shutdown()
    }

    @Test func sjengPlaysBothSides() async throws {
        let controller = try controller(.engineVsEngine, level: 1)
        await controller.start()
        try await waitUntil(timeout: .seconds(60)) {
            controller.game.moves.count >= 16 || controller.game.isOver
        }
        #expect(controller.engineProblem == nil)
        await controller.shutdown()
        #expect(controller.state == .stopped)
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

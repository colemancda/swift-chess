#if os(macOS) || os(Linux)
import ChessCore
import Foundation
import Testing
@testable import ChessEngine

/// Runs the real sjeng, built from the External/sjeng submodule, as the app does.
struct SjengEngineTests {

    static let kiwipete = "r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1"

    @Test func playsOpeningMove() async throws {
        let engine = try TestEngine()
        try await engine.start()
        await engine.send([.new, .searchDepth(2), .go])
        let move = try await engine.next { event in
            if case let .move(move) = event { move } else { nil }
        }
        #expect(Position.standard.isLegal(move))
        await engine.stop()
    }

    @Test func confirmsAndAnswersHumanMove() async throws {
        let engine = try TestEngine()
        try await engine.start()
        let e4 = Move(coordinate: "e2e4")!
        await engine.send([.new, .searchDepth(2), .move(e4)])
        let confirmed = try await engine.next { event in
            if case let .legalMove(move) = event { move } else { nil }
        }
        #expect(confirmed == e4)
        let reply = try await engine.next { event in
            if case let .move(move) = event { move } else { nil }
        }
        #expect(try Position.standard.applying(e4).isLegal(reply))
        await engine.stop()
    }

    @Test func rejectsIllegalMove() async throws {
        let engine = try TestEngine()
        try await engine.start()
        await engine.send([.new, .force, .move(Move(coordinate: "e2e5")!)])
        let detail = try await engine.next { event in
            if case let .illegalMove(detail) = event { detail } else { nil }
        }
        #expect(detail.contains("e2e5"))
        await engine.stop()
    }

    @Test func answersPing() async throws {
        let engine = try TestEngine()
        try await engine.start()
        await engine.send([.new, .ping(7)])
        let number = try await engine.next { event in
            if case let .pong(number) = event { number } else { nil }
        }
        #expect(number == 7)
        await engine.stop()
    }

    /// Plays both sides, sending "go" for each move as Chess does in Computer vs Computer, and
    /// checks every move with ChessCore.
    @Test func playsItselfLegallyForTwentyPlies() async throws {
        let engine = try TestEngine()
        try await engine.start()
        await engine.send([.new, .searchDepth(2)])
        var game = try Game()
        for _ in 0..<20 where !game.isOver {
            await engine.send(.go)
            let move = try await engine.next { event in
                if case let .move(move) = event { move } else { nil }
            }
            try game.play(move)
        }
        #expect(game.moves.count == 20 || game.isOver)
        await engine.stop()
    }

    /// sjeng plays each variant against itself; ChessCore must accept every move it makes, which
    /// checks ChessCore's variant rules against sjeng's. The games usually run to a finish
    /// (mate, or a side losing its pieces), so the variants' endings are checked too. Suicide and
    /// Losers take tens of seconds: sjeng's endgame proof search there ignores the depth limit.
    @Test(arguments: [Variant.crazyhouse, .suicide, .losers])
    func playsVariantsLegally(_ variant: Variant) async throws {
        let engine = try TestEngine()
        try await engine.start()
        await engine.send([.new, .variant(variant), .searchDepth(2)])
        var game = try Game(variant: variant)
        for _ in 0..<80 where !game.isOver {
            await engine.send(.go)
            let event = try await engine.next { event -> EngineEvent? in
                switch event {
                case .move, .result: event
                default: nil
                }
            }
            guard case let .move(move) = event else { break }
            do {
                try game.play(move)
            } catch {
                Issue.record("\(variant): sjeng played \(move), which ChessCore rejects after \(game.sanMoves.joined(separator: " ")) [\(game.position.fen)]")
                break
            }
        }
        #expect(game.moves.count >= 20, "the game got going")
        await engine.stop()
    }

    @Test func moveNowInterruptsDeepSearch() async throws {
        let engine = try TestEngine()
        try await engine.start()
        // Kiwipete is out of book, so the engine has to search, here far deeper than it could finish.
        await engine.send([.new, .setBoard(Self.kiwipete), .searchDepth(30), .go])
        try await engine.next { event in
            if case let .output(text) = event, text.hasPrefix("Time for move") { true } else { nil }
        }
        try await Task.sleep(for: .seconds(1))
        await engine.send(.moveNow)
        let move = try await engine.next(timeout: .seconds(10)) { event in
            if case let .move(move) = event { move } else { nil }
        }
        #expect(try Position(fen: Self.kiwipete).isLegal(move))
        await engine.stop()
    }

    @Test func stopEndsTheProcess() async throws {
        let engine = try TestEngine()
        try await engine.start()
        await engine.stop()
        let status = try await engine.next { event in
            if case let .exited(status) = event { status } else { nil }
        }
        #expect(status == 0)
        #expect(await engine.engine.isRunning == false)
    }

    @Test func startingTwiceFails() async throws {
        let engine = try TestEngine()
        try await engine.start()
        await #expect(throws: EngineError.alreadyStarted) {
            try await engine.engine.start()
        }
        await engine.stop()
    }

    @Test func setsUpWorkingDirectoryAndRestarts() async throws {
        let first = try TestEngine()
        try await first.start()
        let files = try FileManager.default.contentsOfDirectory(atPath: first.directory.path)
        #expect(files.contains("normal.opn"))
        #expect(files.contains("sjeng.rc"))
        await first.send(.new)
        try await first.next { event in
            if case .newGame = event { true } else { nil }
        }
        let lines = await first.log.outputLines
        #expect(!lines.contains("No configuration file!"))
        #expect(!lines.contains("No .OPN opening book found."))
        await first.stop()

        // A second engine in the same directory starts cleanly and plays.
        let second = try TestEngine(directory: first.directory)
        try await second.start()
        await second.send([.new, .searchDepth(2), .go])
        try await second.next { event in
            if case .move = event { true } else { nil }
        }
        await second.stop()
        try? FileManager.default.removeItem(at: first.directory)
    }
}

// MARK: - Helpers

/// An engine running in its own temporary directory, with its events collected for waiting on.
struct TestEngine {

    let engine: SjengEngine
    let log: EventLog
    let directory: URL

    init(directory: URL? = nil) throws {
        let directory = directory ?? FileManager.default.temporaryDirectory
            .appendingPathComponent("SjengEngineTests-\(UUID().uuidString)")
        self.directory = directory
        let configuration = SjengEngine.Configuration(
            executable: try Self.executable(),
            workingDirectory: directory,
            resources: Self.resources
        )
        engine = SjengEngine(configuration: configuration)
        log = EventLog(engine.events)
    }

    func start() async throws {
        try await engine.start()
    }

    func send(_ command: EngineCommand) async {
        await engine.send(command)
    }

    func send(_ commands: [EngineCommand]) async {
        await engine.send(commands)
    }

    func stop() async {
        await engine.stop()
    }

    @discardableResult
    func next<T: Sendable>(
        timeout: Duration = .seconds(30),
        _ match: @Sendable (EngineEvent) -> T?
    ) async throws -> T {
        try await log.next(timeout: timeout, match)
    }

    /// The sjeng that `swift test` built from the submodule, or `SJENG_PATH`.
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

    /// The opening book and configuration the app ships, from the repository.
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

private final class BundleMarker {}

struct EventTimeout: Error, CustomStringConvertible {
    let recent: [EngineEvent]
    var description: String {
        "Timed out waiting for an engine event. Recent events: \(recent)"
    }
}

/// Collects an engine's events so tests can wait for the next one that matches.
actor EventLog {

    private var events = [EngineEvent]()
    private var position = 0
    private var isFinished = false

    init(_ stream: AsyncStream<EngineEvent>) {
        Task { [weak self] in
            for await event in stream {
                await self?.append(event)
            }
            await self?.finish()
        }
    }

    var outputLines: [String] {
        events.compactMap { event in
            if case let .output(text) = event { text } else { nil }
        }
    }

    func next<T: Sendable>(timeout: Duration, _ match: (EngineEvent) -> T?) async throws -> T {
        let deadline = ContinuousClock.now.advanced(by: timeout)
        while true {
            while position < events.count {
                let event = events[position]
                position += 1
                if let value = match(event) {
                    return value
                }
            }
            guard !isFinished, ContinuousClock.now < deadline else {
                throw EventTimeout(recent: Array(events.suffix(10)))
            }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    private func append(_ event: EngineEvent) {
        events.append(event)
    }

    private func finish() {
        isFinished = true
    }
}
#endif

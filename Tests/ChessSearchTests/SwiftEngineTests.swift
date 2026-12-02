import ChessCore
import ChessEngine
import Testing
@testable import ChessGame
@testable import ChessSearch

/// Collects an engine's events and waits for the ones a test expects.
actor EventLog {

    private(set) var events = [EngineEvent]()
    private let engine: any EngineConnection

    init(_ engine: any EngineConnection) {
        self.engine = engine
        Task { await self.listen() }
    }

    private func listen() async {
        for await event in engine.events {
            events.append(event)
        }
    }

    /// Waits until an event at `start` or later matches, and returns it.
    func next(from start: Int = 0, timeout: Duration = .seconds(30), _ matches: @Sendable (EngineEvent) -> Bool) async throws -> EngineEvent {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        var seen = start
        while clock.now < deadline {
            while seen < events.count {
                let event = events[seen]
                seen += 1
                if matches(event) {
                    return event
                }
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw TimedOut()
    }

    func clear() {
        events.removeAll()
    }

    struct TimedOut: Error {}
}

private func isMove(_ event: EngineEvent) -> Bool {
    if case .move = event { true } else { false }
}

/// SwiftEngine answering the engine protocol as sjeng does.
struct SwiftEngineTests {

    private func engine(depth: Int = 2) async -> (SwiftEngine, EventLog) {
        let engine = SwiftEngine()
        let log = EventLog(engine)
        try? await engine.start()
        await engine.send([.xboard, .confirmMoves, .new, .searchDepth(depth), .force])
        return (engine, log)
    }

    @Test func confirmsNewGame() async throws {
        let (engine, log) = await engine()
        _ = try await log.next { $0 == .newGame }
        await engine.stop()
    }

    @Test func confirmsAndAnswersAMove() async throws {
        let (engine, log) = await engine()
        await engine.send([.go])
        // `go` with White to move: the engine now plays White.
        guard case let .move(first) = try await log.next(isMove) else { return }
        #expect(Position.standard.isLegal(first))
        let afterFirst = Position.standard.applyingUnchecked(first)
        let reply = afterFirst.legalMoves()[0]
        // The answer can come at once, so look for events from this point rather than clearing.
        let mark = await log.events.count
        await engine.send([.move(reply)])
        _ = try await log.next(from: mark) { $0 == .legalMove(reply) }
        guard case let .move(second) = try await log.next(from: mark, isMove) else { return }
        #expect(afterFirst.applyingUnchecked(reply).isLegal(second))
        await engine.stop()
    }

    @Test func playsBlackAfterNewWithoutForce() async throws {
        let engine = SwiftEngine()
        let log = EventLog(engine)
        await engine.send([.new, .searchDepth(1), .move(Move(coordinate: "e2e4")!)])
        guard case let .move(reply) = try await log.next(isMove) else { return }
        #expect(try Position.standard.applying(Move(coordinate: "e2e4")!).isLegal(reply))
        await engine.stop()
    }

    @Test func rejectsAnIllegalMove() async throws {
        let (engine, log) = await engine()
        await engine.send([.move(Move(coordinate: "e2e5")!)])
        _ = try await log.next { $0 == .illegalMove("e2e5") }
        await engine.stop()
    }

    @Test func answersPing() async throws {
        let (engine, log) = await engine()
        await engine.send([.ping(7)])
        _ = try await log.next { $0 == .pong(7) }
        await engine.stop()
    }

    @Test func sendsEvaluationsAndAPonderMove() async throws {
        let (engine, log) = await engine(depth: 3)
        await engine.send([.go])
        _ = try await log.next { if case .evaluation = $0 { true } else { false } }
        guard case let .move(move) = try await log.next(isMove) else { return }
        guard case let .ponder(expected) = try await log.next({ if case .ponder = $0 { true } else { false } }) else { return }
        #expect(Position.standard.applyingUnchecked(move).isLegal(expected))
        await engine.stop()
    }

    @Test func moveNowInterruptsADeepSearch() async throws {
        let (engine, log) = await engine(depth: 30)
        await engine.send([.go])
        try await Task.sleep(for: .milliseconds(200))
        let clock = ContinuousClock()
        let asked = clock.now
        await engine.send([.moveNow])
        _ = try await log.next(timeout: .seconds(2), isMove)
        // The search checks for a stop every 1,024 positions, and stops within 100 ms in the
        // app. Tests run in parallel in a debug build, with other tests' searches on threads of
        // their own, so a CI runner with few cores can take a few times longer. A depth-30
        // search left to run would take far longer than a second.
        #expect(clock.now - asked < .seconds(1))
        await engine.stop()
    }

    @Test func forceStopsThinkingWithoutMoving() async throws {
        let (engine, log) = await engine(depth: 30)
        await engine.send([.go])
        try await Task.sleep(for: .milliseconds(100))
        await engine.send([.force, .ping(1)])
        _ = try await log.next { $0 == .pong(1) }
        try await Task.sleep(for: .milliseconds(300))
        #expect(await !log.events.contains(where: isMove))
        await engine.stop()
    }

    @Test func takesBackMoves() async throws {
        let (engine, log) = await engine()
        let moves = ["e2e4", "e7e5", "g1f3"].map { Move(coordinate: $0)! }
        await engine.send(moves.map(EngineCommand.move))
        await engine.send([.remove])
        // After taking back two moves, White's e4 stands and Black's e5 is legal again.
        await engine.send([.move(moves[1])])
        _ = try await log.next { $0 == .legalMove(moves[1]) }
        await engine.send([.undo, .undo, .move(Move(coordinate: "d2d4")!)])
        _ = try await log.next { $0 == .legalMove(Move(coordinate: "d2d4")!) }
        await engine.stop()
    }

    @Test func setsUpAPosition() async throws {
        let (engine, log) = await engine()
        await engine.send([.setBoard("6k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 0 1"), .go])
        _ = try await log.next { $0 == .move(Move(coordinate: "d1d8")!) }
        await engine.stop()
    }

    @Test func playsVariants() async throws {
        for variant in Variant.allCases {
            let engine = SwiftEngine()
            let log = EventLog(engine)
            await engine.send([.new, .variant(variant), .searchDepth(2), .force, .go])
            guard case let .move(move) = try await log.next(isMove) else { return }
            #expect(Position.start(variant).isLegal(move), "\(variant)")
            await engine.stop()
        }
    }

    @Test func stopEndsTheEvents() async throws {
        let (engine, log) = await engine()
        await engine.stop()
        _ = try await log.next { $0 == .exited(0) }
        await engine.send([.ping(2)])
        try await Task.sleep(for: .milliseconds(100))
        #expect(await !log.events.contains(.pong(2)))
    }

    @Test func strengthFollowsChessLevels() {
        // Chess's thinking times, at least a second.
        #expect(SwiftEngine.limits(forDepth: 1).time == .seconds(1))
        #expect(SwiftEngine.limits(forDepth: 5).time == .seconds(2))
        #expect(SwiftEngine.limits(forDepth: 10).time == .seconds(64))
        #expect(SwiftEngine.limits(forDepth: 30).time == .seconds(256))
        // Each level searches at least as deep as the one below, with no more noise.
        let levels = EngineLevel.range.map { SwiftEngine.limits(forDepth: EngineLevel(clamping: $0).searchDepth) }
        for (lower, higher) in zip(levels, levels.dropFirst()) {
            #expect(higher.depth > lower.depth || (higher.depth == lower.depth && higher.noise < lower.noise))
        }
        #expect(levels[0].noise > 0)
        #expect(levels[11].noise == 0)
    }
}

/// Whole games through `GameController`, as the iOS app will play them.
@MainActor
struct SwiftEngineGameTests {

    private func controller(_ players: Players, level: Int = 2, variant: Variant = .normal) throws -> GameController {
        let controller = GameController(
            file: GameFile(game: try Game(variant: variant), white: players.white, black: players.black, engineLevel: level)
        ) {
            SwiftEngine()
        }
        controller.automaticMoveDelay = .zero
        return controller
    }

    private func waitUntil(timeout: Duration, _ condition: () -> Bool) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while !condition() {
            guard clock.now < deadline else { throw EventLog.TimedOut() }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    /// Plays the first legal move for the person and waits for the engine's answer.
    private func playRound(_ controller: GameController) async throws {
        let before = controller.game.moves.count
        guard let move = controller.game.position.legalMoves().first else { return }
        switch move {
        case let .move(from, to, _):
            await controller.drop(from: from, to: to)
            if controller.game.position.needsPromotion(from: from, to: to) {
                await controller.completePromotion(.queen)
            }
        case .drop:
            return
        }
        try await waitUntil(timeout: .seconds(30)) {
            controller.state == .gameOver
                || (controller.state == .waitingForHuman && controller.game.moves.count == before + 2)
        }
    }

    @Test func personAgainstTheSwiftEngine() async throws {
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

    @Test func takeBackAgainstTheSwiftEngine() async throws {
        let controller = try controller(.humanVsEngine)
        await controller.start()
        try await playRound(controller)
        await controller.takeBack()
        #expect(controller.game.moves.isEmpty)
        try await playRound(controller)
        #expect(controller.game.moves.count == 2)
        #expect(controller.engineProblem == nil)
        await controller.shutdown()
    }

    @Test func swiftEngineAsWhite() async throws {
        let controller = try controller(.engineVsHuman)
        await controller.start()
        try await waitUntil(timeout: .seconds(30)) { controller.state == .waitingForHuman }
        #expect(controller.game.moves.count == 1)
        // The expected reply comes as a ponder event just after the move.
        try await waitUntil(timeout: .seconds(5)) { controller.hint != nil }
        await controller.shutdown()
    }

    @Test(arguments: Variant.allCases)
    func swiftEnginePlaysBothSides(_ variant: Variant) async throws {
        let controller = try controller(.engineVsEngine, level: 1, variant: variant)
        await controller.start()
        try await waitUntil(timeout: .seconds(60)) {
            controller.game.moves.count >= 20 || controller.game.isOver
        }
        #expect(controller.engineProblem == nil)
        await controller.shutdown()
    }
}

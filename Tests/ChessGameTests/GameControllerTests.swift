import ChessCore
import ChessEngine
import Testing
@testable import ChessGame

@MainActor
struct GameControllerTests {

    /// The engines a controller creates, kept by reference so tests see later ones too.
    private final class EngineLog {
        var engines = [FakeEngine]()
    }

    /// A controller with a fake engine and display.
    @MainActor
    private struct Setup {
        let controller: GameController
        let display = FakeDisplay()
        let log = EngineLog()

        var engines: [FakeEngine] { log.engines }
        var engine: FakeEngine { log.engines[log.engines.count - 1] }

        init(_ players: Players, fen: String?, confirmsNewGame: Bool) throws {
            let game = try fen.map { try Game(startPosition: Position(fen: $0)) } ?? Game()
            let file = GameFile(game: game, white: players.white, black: players.black, engineLevel: 3)
            let log = self.log
            controller = GameController(file: file) {
                let engine = FakeEngine(confirmsNewGame: confirmsNewGame)
                log.engines.append(engine)
                return engine
            }
            controller.automaticMoveDelay = .zero
            controller.display = display
        }
    }

    private func setup(_ players: Players, fen: String? = nil, confirmsNewGame: Bool = true) async throws -> Setup {
        let setup = try Setup(players, fen: fen, confirmsNewGame: confirmsNewGame)
        await setup.controller.start()
        return setup
    }

    // MARK: Human vs engine

    @Test func humanAgainstEngine() async throws {
        let s = try await setup(.humanVsEngine)
        let controller = s.controller
        #expect(controller.state == .waitingForHuman)
        let opening = await s.engine.sent
        #expect(opening.contains(.new) && opening.contains(.searchDepth(3)) && opening.contains(.force))
        #expect(!opening.contains(.go), "the engine waits for White")

        await controller.select(sq("e2"))
        #expect(s.display.selectedSquare == sq("e2"))
        #expect(s.display.targetSquares == [sq("e3"), sq("e4")])
        await controller.select(sq("e4"))
        #expect(s.display.animatedMoves == [Move("e2e4")])
        #expect(await s.engine.sent.suffix(2) == [.move(Move("e2e4")), .go])
        #expect(controller.state == .engineThinking)

        await s.engine.emit(.move(Move("e7e5")))
        try await waitUntil { controller.state == .waitingForHuman }
        #expect(controller.game.moves == [Move("e2e4"), Move("e7e5")])
        #expect(s.display.lastMove == Move("e7e5"))

        // From now on the engine answers by itself: no second "go".
        await controller.drop(from: sq("g1"), to: sq("f3"))
        #expect(await s.engine.sent.last == .move(Move("g1f3")))
        #expect(await s.engine.count(of: .go) == 1)
    }

    @Test func engineAsWhiteMovesFirst() async throws {
        let s = try await setup(.engineVsHuman)
        #expect(s.controller.state == .engineThinking)
        #expect(await s.engine.sent.last == .go)
        await s.engine.emit(.move(Move("d2d4")))
        try await waitUntil { s.controller.state == .waitingForHuman }
        #expect(s.controller.game.moves == [Move("d2d4")])
    }

    @Test func ignoresEngineMovesUntilItConfirmsTheNewGame() async throws {
        let s = try await setup(.engineVsHuman, confirmsNewGame: false)
        await s.engine.emit(.move(Move("d2d4")))
        await s.engine.emit(.output("noise"))
        try await Task.sleep(for: .milliseconds(50))
        #expect(s.controller.game.moves.isEmpty)
    }

    @Test func illegalEngineMoveResynchronises() async throws {
        let s = try await setup(.engineVsHuman)
        await s.engine.emit(.move(Move("e2e5")))
        try await waitUntil { await s.engine.count(of: .new) == 2 }
        #expect(s.controller.game.moves.isEmpty)
        #expect(s.controller.engineProblem != nil)
        #expect(s.controller.state == .engineThinking)
    }

    @Test func hintComesFromPondering() async throws {
        let s = try await setup(.humanVsEngine)
        await s.controller.drop(from: sq("e2"), to: sq("e4"))
        await s.engine.emit(.ponder(Move("d7d5")))
        await s.engine.emit(.move(Move("e7e5")))
        await s.engine.emit(.ponder(Move("g1f3")))
        try await waitUntil { s.controller.hint == Move("g1f3") }
        #expect(s.display.hintMove == nil)
        s.controller.showHint()
        #expect(s.display.hintMove == Move("g1f3"))
        await s.controller.drop(from: sq("b1"), to: sq("c3"))
        #expect(s.controller.hint == nil)
        #expect(s.display.hintMove == nil)
    }

    @Test func takeBackAgainstEngineUndoesBothMoves() async throws {
        let s = try await setup(.humanVsEngine)
        #expect(!s.controller.canTakeBack)
        await s.controller.drop(from: sq("e2"), to: sq("e4"))
        await s.engine.emit(.move(Move("e7e5")))
        try await waitUntil { s.controller.state == .waitingForHuman }
        #expect(s.controller.canTakeBack)
        await s.controller.takeBack()
        #expect(s.controller.game.moves.isEmpty)
        #expect(await s.engine.count(of: .new) == 2)
        #expect(s.display.shownPositions.last == .standard)
        await s.controller.drop(from: sq("d2"), to: sq("d4"))
        #expect(await s.engine.sent.suffix(2) == [.move(Move("d2d4")), .go])
    }

    @Test func engineAsWhiteCannotTakeBackItsFirstMove() async throws {
        let s = try await setup(.engineVsHuman)
        await s.engine.emit(.move(Move("e2e4")))
        try await waitUntil { s.controller.state == .waitingForHuman }
        #expect(!s.controller.canTakeBack)
    }

    @Test func offeringADrawFollowsTheEnginesEvaluation() async throws {
        let s = try await setup(.humanVsEngine)
        await s.controller.drop(from: sq("e2"), to: sq("e4"))
        await s.engine.emit(.evaluation(depth: 4, score: 0.5))
        await s.engine.emit(.move(Move("e7e5")))
        try await waitUntil { s.controller.state == .waitingForHuman }
        #expect(await s.controller.offerDraw() == false)
        #expect(!s.controller.game.isOver)

        await s.controller.drop(from: sq("g1"), to: sq("f3"))
        await s.engine.emit(.evaluation(depth: 4, score: -0.2))
        await s.engine.emit(.move(Move("b8c6")))
        try await waitUntil { s.controller.state == .waitingForHuman && s.controller.engineScore == -0.2 }
        #expect(await s.controller.offerDraw())
        #expect(s.controller.game.result == .draw)
        #expect(s.controller.state == .gameOver)
    }

    @Test func resigningGivesTheEngineTheWin() async throws {
        let s = try await setup(.humanVsEngine)
        await s.controller.resign()
        #expect(s.controller.game.result == .blackWins)
        #expect(s.controller.state == .gameOver)
    }

    @Test func engineResultEndsTheGame() async throws {
        let s = try await setup(.humanVsEngine)
        await s.engine.emit(.result(.draw, reason: "Draw by repetition"))
        try await waitUntil { s.controller.state == .gameOver }
        #expect(s.controller.game.result == .draw)
    }

    @Test func restartsACrashedEngine() async throws {
        let s = try await setup(.engineVsHuman)
        await s.engine.crash()
        try await waitUntil { s.engines.count == 2 }
        try await waitUntil { await s.engine.sent.last == .go }
        #expect(s.controller.engineProblem != nil)
    }

    // MARK: Two people, two engines

    @Test func peopleTakeTurnsWithoutAnEngine() async throws {
        let s = try await setup(.humanVsHuman)
        #expect(s.engines.isEmpty)
        await s.controller.drop(from: sq("e2"), to: sq("e4"))
        await s.controller.drop(from: sq("e7"), to: sq("e5"))
        #expect(s.controller.game.moves.count == 2)
        await s.controller.takeBack()
        #expect(s.controller.game.moves == [Move("e2e4")])
    }

    @Test func foolsMateEndsTheGame() async throws {
        let s = try await setup(.humanVsHuman)
        for (from, to) in [("f2", "f3"), ("e7", "e5"), ("g2", "g4"), ("d8", "h4")] {
            await s.controller.drop(from: sq(from), to: sq(to))
        }
        #expect(s.controller.state == .gameOver)
        #expect(s.controller.game.result == .blackWins)
        #expect(s.display.checkSquare == sq("e1"))
    }

    @Test func enginePlaysBothSides() async throws {
        let s = try await setup(.engineVsEngine)
        #expect(await s.engine.count(of: .go) == 1)
        await s.engine.emit(.move(Move("e2e4")))
        try await waitUntil { await s.engine.count(of: .go) == 2 }
        await s.engine.emit(.move(Move("e7e5")))
        try await waitUntil { await s.engine.count(of: .go) == 3 }
        #expect(s.controller.game.moves.count == 2)
        #expect(!s.controller.canTakeBack)
    }

    @Test func newGameStartsTheEngineWhenNeeded() async throws {
        let s = try await setup(.humanVsHuman)
        await s.controller.newGame(players: .engineVsHuman)
        #expect(s.engines.count == 1)
        #expect(await s.engine.sent.last == .go)
        await s.controller.newGame(players: .humanVsHuman)
        #expect(await s.engine.isStopped)
    }

    // MARK: Input

    @Test func promotionWaitsForAChoice() async throws {
        let s = try await setup(.humanVsHuman, fen: "4k3/1P6/8/8/8/8/8/4K3 w - - 0 1")
        await s.controller.drop(from: sq("b7"), to: sq("b8"))
        #expect(s.controller.pendingPromotion == GameController.PendingPromotion(from: sq("b7"), to: sq("b8")))
        await s.controller.select(sq("e1"))
        #expect(s.controller.selectedSquare == nil, "other input waits for the choice")
        await s.controller.completePromotion(.knight)
        #expect(s.controller.game.lastMove == Move("b7b8n"))
    }

    @Test func cancelledPromotionPutsThePawnBack() async throws {
        let s = try await setup(.humanVsHuman, fen: "4k3/1P6/8/8/8/8/8/4K3 w - - 0 1")
        await s.controller.drop(from: sq("b7"), to: sq("b8"))
        let shown = s.display.shownPositions.count
        await s.controller.completePromotion(nil)
        #expect(s.controller.game.moves.isEmpty)
        #expect(s.display.shownPositions.count == shown + 1)
    }

    @Test func rejectsMovesForTheWrongSideAndIllegalDrops() async throws {
        let s = try await setup(.humanVsEngine)
        await s.controller.drop(from: sq("e7"), to: sq("e5"))
        await s.controller.drop(from: sq("e2"), to: sq("e5"))
        #expect(s.controller.game.moves.isEmpty)
        #expect(s.display.animatedMoves.isEmpty)
        await s.controller.select(sq("e7"))
        #expect(s.controller.selectedSquare == nil)
    }

    @Test func dropsPiecesFromHandInCrazyhouse() async throws {
        let s = try await setup(.humanVsHuman)
        await s.controller.newGame(players: .humanVsHuman, variant: .crazyhouse)
        #expect(s.controller.game.variant == .crazyhouse)
        for (from, to) in [("e2", "e4"), ("d7", "d5"), ("e4", "d5"), ("g8", "f6")] {
            await s.controller.drop(from: sq(from), to: sq(to))
        }
        #expect(s.controller.game.position.countInHand(Piece(.white, .pawn)) == 1)

        await s.controller.selectInHand(.pawn)
        #expect(s.display.selectedInHand == Piece(.white, .pawn))
        #expect(s.display.targetSquares.contains(sq("e5")))
        #expect(!s.display.targetSquares.contains(sq("e8")))
        await s.controller.select(sq("e5"))
        #expect(s.controller.game.lastMove == .drop(.pawn, at: sq("e5")))
        #expect(s.display.selectedInHand == nil)

        // Black has nothing in hand to pick; a drag of an absent piece changes nothing.
        await s.controller.selectInHand(.queen)
        #expect(s.controller.selectedInHand == nil)
        await s.controller.dropFromHand(.queen, at: sq("a6"))
        #expect(s.controller.game.moves.count == 5)
    }

    @Test func newGameInAVariantTellsTheEngine() async throws {
        let s = try await setup(.humanVsEngine)
        await s.controller.newGame(players: .humanVsEngine, variant: .suicide)
        #expect(await s.engine.sent.contains(.variant(.suicide)))
        #expect(s.controller.game.position.castlingRights.isEmpty)
    }

    @Test func setsGameInfo() async throws {
        let s = try await setup(.humanVsHuman)
        s.controller.setInfo(GameInfo(event: "Club", white: "Ana", black: "Ben"))
        #expect(s.controller.file.game.info.event == "Club")
        #expect(s.controller.file.game.info.black == "Ben")
    }

    @Test func savesItsSettings() async throws {
        let s = try await setup(.engineVsHuman)
        await s.controller.setLevel(EngineLevel(clamping: 7))
        #expect(await s.engine.sent.last == .searchDepth(7))
        let file = s.controller.file
        #expect(file.white == .engine && file.black == .human && file.engineLevel == 7)
    }
}

import ChessCore
import ChessEngine
import Observation

/// Runs a game between people and the engine, the job Apple Chess spreads over MBCPlayer,
/// MBCInteractivePlayer, MBCEngine and MBCController.
///
/// ChessCore is the referee: every move, from a person or the engine, is checked before it is
/// played, and the engine is resynchronised if it ever disagrees. The board on screen is driven
/// through `GameDisplay`; the engine through `EngineConnection`.
///
/// Engine protocol, as Chess uses it: after `new` the engine stays in `force` mode, and `go` is
/// sent when it is the engine's turn. From then on the engine keeps playing that color and answers
/// each move it receives by itself, so `go` is only sent again when it must switch sides, as in
/// Computer vs Computer.
@MainActor
@Observable
public final class GameController {

    public enum State: Hashable, Sendable {
        /// Not started, or shut down.
        case stopped
        /// A person is to move.
        case waitingForHuman
        /// The engine is to move.
        case engineThinking
        /// A move is being animated.
        case animating
        /// The game has a result.
        case gameOver
    }

    /// A pawn move waiting for the player to choose the piece it promotes to.
    public struct PendingPromotion: Hashable, Sendable {
        public let from: Square
        public let to: Square
    }

    public private(set) var game: Game
    public private(set) var players: Players
    public private(set) var level: EngineLevel
    public private(set) var state: State = .stopped

    /// The reply the engine expects from the person to move, from its pondering, as Chess's hint.
    public private(set) var hint: Move?

    /// Whether the hint is shown on the board.
    public private(set) var isShowingHint = false

    public private(set) var pendingPromotion: PendingPromotion?
    public private(set) var selectedSquare: Square?

    /// Crazyhouse: the kind of piece picked from the hand of the side to move, to drop.
    public private(set) var selectedInHand: PieceKind?

    /// The engine's last evaluation, in pawns from its own side.
    public private(set) var engineScore: Double?

    /// A description of the last engine problem, if any.
    public private(set) var engineProblem: String?

    /// The board on screen. Setting it shows the current game.
    @ObservationIgnored public weak var display: (any GameDisplay)? {
        didSet { refreshDisplay(showingPosition: true) }
    }

    /// The pause before the engine moves after its own move, so Computer vs Computer can be
    /// watched. Chess waits 4 seconds.
    @ObservationIgnored public var automaticMoveDelay: Duration = .seconds(1)

    @ObservationIgnored private let makeEngine: @MainActor () throws -> any EngineConnection
    @ObservationIgnored private var engine: (any EngineConnection)?
    /// The color the engine is playing on its own, or `nil` in force mode.
    @ObservationIgnored private var engineColor: PieceColor?
    /// Engine events are dropped until it confirms the `new` sent by the last resync, as Chess does.
    @ObservationIgnored private var waitingForNewGame = false
    /// Changes whenever the game is replaced or rewound, to cancel pending engine turns.
    @ObservationIgnored private var revision = 0
    /// Changes with each engine launch, so events from a replaced engine are ignored.
    @ObservationIgnored private var session = 0
    @ObservationIgnored private var isShuttingDown = false
    @ObservationIgnored private var restarts = 0

    /// - Parameter makeEngine: Creates an engine whenever one is needed: when the game starts with
    ///   an engine player, and again if the engine process ends unexpectedly.
    public init(file: GameFile, makeEngine: @escaping @MainActor () throws -> any EngineConnection) {
        self.game = file.game
        self.players = Players(white: file.white, black: file.black)
        self.level = EngineLevel(clamping: file.engineLevel ?? EngineLevel.default.rawValue)
        self.makeEngine = makeEngine
    }

    /// The game and settings, to save.
    public var file: GameFile {
        GameFile(game: game, white: players.white, black: players.black, engineLevel: level.rawValue)
    }

    // MARK: Lifecycle

    /// Starts play: launches the engine if a side needs it and lets whoever is to move begin.
    public func start() async {
        isShuttingDown = false
        refreshDisplay(showingPosition: true)
        if players.usesEngine {
            await connectEngine()
        }
        await continuePlay(afterEngineMove: false)
    }

    /// Starts a new game, keeping the engine running if it is still needed.
    public func newGame(
        players: Players,
        level: EngineLevel? = nil,
        variant: Variant = .normal,
        startPosition: Position? = nil
    ) async {
        guard let fresh = try? Game(startPosition: startPosition ?? .start(variant), variant: variant) else { return }
        revision += 1
        game = fresh
        self.players = players
        if let level {
            self.level = level
        }
        clearTurnState()
        engineScore = nil
        refreshDisplay(showingPosition: true)
        if players.usesEngine {
            if engine == nil {
                await connectEngine()
            } else {
                await synchronizeEngine()
            }
        } else {
            await disconnectEngine()
        }
        await continuePlay(afterEngineMove: false)
    }

    /// Stops the engine. Call when the game's window closes.
    public func shutdown() async {
        isShuttingDown = true
        revision += 1
        state = .stopped
        await disconnectEngine()
    }

    /// Replaces the game's details: event, place, players' names and start time.
    public func setInfo(_ info: GameInfo) {
        game.info = info
    }

    /// Changes the engine's strength.
    public func setLevel(_ level: EngineLevel) async {
        self.level = level
        await engine?.send([.searchDepth(level.searchDepth)])
    }

    // MARK: Moves by people

    /// A click on a square: selects a piece of the side to move, moves the selected piece to a
    /// legal target, or clears the selection.
    public func select(_ square: Square) async {
        guard state == .waitingForHuman, pendingPromotion == nil else { return }
        let position = game.position
        if let kind = selectedInHand {
            selectedInHand = nil
            if dropTargets(for: kind).contains(square) {
                await play(.drop(kind, at: square))
                return
            }
        }
        if let selected = selectedSquare, targets(from: selected).contains(square) {
            await humanMove(from: selected, to: square)
        } else if let piece = position[square], piece.color == position.sideToMove, square != selectedSquare {
            selectedSquare = square
            refreshDisplay()
        } else {
            selectedSquare = nil
            refreshDisplay()
        }
    }

    /// A piece dragged from one square to another. An illegal drop puts the piece back.
    public func drop(from: Square, to: Square) async {
        guard state == .waitingForHuman, pendingPromotion == nil,
              game.position[from]?.color == game.position.sideToMove else {
            display?.showPosition(game.position)
            return
        }
        await humanMove(from: from, to: to)
    }

    /// Crazyhouse: picks a piece from the hand of the side to move, or puts it back if it was
    /// already picked. A click on a square then drops it there.
    public func selectInHand(_ kind: PieceKind) async {
        guard state == .waitingForHuman, pendingPromotion == nil,
              game.position.countInHand(Piece(game.position.sideToMove, kind)) > 0 else { return }
        selectedSquare = nil
        selectedInHand = selectedInHand == kind ? nil : kind
        refreshDisplay()
    }

    /// Crazyhouse: a piece dragged from hand onto a square. An illegal drop changes nothing.
    public func dropFromHand(_ kind: PieceKind, at square: Square) async {
        guard state == .waitingForHuman, pendingPromotion == nil else {
            refreshDisplay(showingPosition: true)
            return
        }
        await play(.drop(kind, at: square))
    }

    /// The squares a piece from hand can be dropped on.
    public func dropTargets(for kind: PieceKind) -> Set<Square> {
        Set(game.position.legalMoves().compactMap { move in
            if case let .drop(dropped, at) = move, dropped == kind { at } else { nil }
        })
    }

    /// Finishes a promotion with the chosen piece, or cancels it with `nil`.
    public func completePromotion(_ kind: PieceKind?) async {
        guard let pending = pendingPromotion else { return }
        pendingPromotion = nil
        guard let kind else {
            refreshDisplay(showingPosition: true)
            return
        }
        await play(.move(from: pending.from, to: pending.to, promotion: kind))
    }

    /// The squares the piece on `square` can move to.
    public func targets(from square: Square) -> Set<Square> {
        Set(game.position.legalMoves(from: square).map(\.to))
    }

    private func humanMove(from: Square, to: Square) async {
        if game.position.needsPromotion(from: from, to: to) {
            selectedSquare = nil
            pendingPromotion = PendingPromotion(from: from, to: to)
            refreshDisplay()
            return
        }
        await play(.move(from: from, to: to))
    }

    private func play(_ move: Move) async {
        guard state == .waitingForHuman, game.position.isLegal(move) else {
            refreshDisplay(showingPosition: true)
            return
        }
        clearTurnState()
        state = .animating
        refreshDisplay()
        await display?.animateMove(move)
        try? game.play(move)
        await engine?.send([.move(move)])
        await continuePlay(afterEngineMove: false)
    }

    // MARK: Take back, hints, resigning, draws

    /// Whether a person can take back their last move.
    public var canTakeBack: Bool {
        (state == .waitingForHuman || state == .gameOver) && pendingPromotion == nil && takeBackCount > 0
    }

    /// Takes back moves until a person is to move again: one move between two people, the
    /// engine's reply and the person's move against the engine.
    public func takeBack() async {
        guard canTakeBack else { return }
        let count = takeBackCount
        revision += 1
        game.undo(count)
        clearTurnState()
        refreshDisplay(showingPosition: true)
        await synchronizeEngine()
        await continuePlay(afterEngineMove: false)
    }

    /// The number of moves to take back to reach the last position with a person to move.
    private var takeBackCount: Int {
        guard players.hasHuman else { return 0 }
        var count = 1
        while count <= game.moves.count {
            let position = game.positions[game.moves.count - count]
            if players[position.sideToMove] == .human {
                return count
            }
            count += 1
        }
        return 0
    }

    /// Shows the engine's expected reply as a hint, if it has one.
    public func showHint() {
        guard hint != nil, state == .waitingForHuman else { return }
        isShowingHint = true
        refreshDisplay()
    }

    /// The person to move, or the only person playing, resigns.
    public func resign() async {
        guard !game.isOver, players.hasHuman, state != .animating else { return }
        let toMove = game.position.sideToMove
        let loser = players[toMove] == .human ? toMove : toMove.opposite
        game.result = .win(for: loser.opposite)
        await endPlay()
    }

    /// Offers a draw. A person always accepts. sjeng has no draw command, so on its behalf the
    /// offer is accepted when its last evaluation shows it isn't ahead. Returns whether the game
    /// ended in a draw.
    @discardableResult
    public func offerDraw() async -> Bool {
        guard !game.isOver, state == .waitingForHuman else { return false }
        if players.usesEngine, (engineScore ?? 0) > 0 {
            return false
        }
        game.result = .draw
        await endPlay()
        return true
    }

    private func endPlay() async {
        clearTurnState()
        if engineColor != nil {
            await engine?.send([.force])
            engineColor = nil
        }
        updateState()
    }

    // MARK: Turns

    /// After a move or a reset: updates the state and starts the engine thinking if it's its turn.
    private func continuePlay(afterEngineMove: Bool) async {
        updateState()
        guard let engine, !isShuttingDown else { return }
        if game.isOver {
            if engineColor != nil {
                await engine.send([.force])
                engineColor = nil
            }
            return
        }
        let side = game.position.sideToMove
        guard players[side] == .engine, engineColor != side else { return }
        if afterEngineMove, automaticMoveDelay > .zero {
            let revisionBefore = revision
            try? await Task.sleep(for: automaticMoveDelay)
            guard revision == revisionBefore, !isShuttingDown, state == .engineThinking else { return }
        }
        await engine.send([.go])
        engineColor = side
    }

    private func updateState() {
        if isShuttingDown {
            state = .stopped
        } else if game.isOver {
            state = .gameOver
        } else if players[game.position.sideToMove] == .engine {
            state = .engineThinking
        } else {
            state = .waitingForHuman
        }
        refreshDisplay()
    }

    private func clearTurnState() {
        selectedSquare = nil
        selectedInHand = nil
        pendingPromotion = nil
        hint = nil
        isShowingHint = false
    }

    // MARK: Engine

    private func connectEngine() async {
        do {
            let engine = try makeEngine()
            session += 1
            listen(to: engine, session: session)
            try await engine.start()
            self.engine = engine
            engineProblem = nil
            await synchronizeEngine()
        } catch {
            engineProblem = "The engine could not start: \(error)"
        }
    }

    private func disconnectEngine() async {
        guard let engine else { return }
        self.engine = nil
        engineColor = nil
        session += 1
        await engine.stop()
    }

    /// Puts the engine's board in step with the game: a new game, the settings, then every move
    /// in force mode.
    private func synchronizeEngine() async {
        guard let engine else { return }
        waitingForNewGame = true
        engineColor = nil
        var commands: [EngineCommand] = [
            .moveNow,
            .new,
            .variant(game.variant),
            .searchDepth(level.searchDepth),
            .pondering(true),
            .post,
            .force,
        ]
        if game.startPosition != .standard {
            commands.append(.setBoard(game.startPosition.fen))
        }
        commands += game.moves.map(EngineCommand.move)
        await engine.send(commands)
    }

    private func listen(to engine: any EngineConnection, session: Int) {
        let events = engine.events
        Task { [weak self] in
            for await event in events {
                await self?.handle(event, session: session)
            }
        }
    }

    private func handle(_ event: EngineEvent, session: Int) async {
        guard session == self.session else { return }
        if case let .exited(status) = event {
            await engineExited(status: status)
            return
        }
        if case .newGame = event {
            waitingForNewGame = false
            return
        }
        guard !waitingForNewGame else { return }
        switch event {
        case let .move(move):
            await engineMoved(move)
        case let .ponder(move):
            // While a person is to move, the engine ponders on the reply it expects.
            if state == .waitingForHuman, game.position.isLegal(move) {
                hint = move
            }
        case let .evaluation(_, score):
            engineScore = score
        case let .illegalMove(detail):
            engineProblem = "The engine rejected a move (\(detail)); resynchronising"
            await synchronizeEngine()
            await continuePlay(afterEngineMove: false)
        case let .result(result, _):
            if !game.isOver, result != .undecided {
                game.result = result
                await endPlay()
            }
        default:
            break
        }
    }

    private func engineMoved(_ move: Move) async {
        guard state == .engineThinking, players[game.position.sideToMove] == .engine else { return }
        guard game.position.isLegal(move) else {
            engineProblem = "The engine played an illegal move (\(move)); resynchronising"
            await synchronizeEngine()
            await continuePlay(afterEngineMove: false)
            return
        }
        clearTurnState()
        state = .animating
        refreshDisplay()
        await display?.animateMove(move)
        try? game.play(move)
        await continuePlay(afterEngineMove: true)
    }

    private func engineExited(status: Int32?) async {
        engine = nil
        engineColor = nil
        guard !isShuttingDown else { return }
        guard restarts < 3, players.usesEngine else {
            engineProblem = "The engine stopped (status \(status.map(String.init) ?? "unknown"))"
            return
        }
        restarts += 1
        await connectEngine()
        if engine != nil {
            engineProblem = "The engine stopped and was restarted"
        }
        await continuePlay(afterEngineMove: false)
    }

    // MARK: Display

    private func refreshDisplay(showingPosition: Bool = false) {
        guard let display else { return }
        if showingPosition {
            display.showPosition(game.position)
        }
        let position = game.position
        display.selectedSquare = selectedSquare
        display.selectedInHand = selectedInHand.map { Piece(position.sideToMove, $0) }
        if let kind = selectedInHand {
            display.targetSquares = dropTargets(for: kind)
        } else {
            display.targetSquares = selectedSquare.map(targets(from:)) ?? []
        }
        display.lastMove = game.lastMove
        display.hintMove = isShowingHint ? hint : nil
        display.checkSquare = position.isCheck ? position.kingSquare(of: position.sideToMove) : nil
    }
}

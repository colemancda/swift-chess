import ChessCore
import ChessEngine
import Dispatch

/// A chess engine written in Swift, running in the app's own process, for platforms where sjeng
/// can't run as a separate program, such as iOS.
///
/// It takes the same `EngineCommand`s that `GameController` sends sjeng and answers with the same
/// `EngineEvent`s, so the game can't tell the two apart:
/// - `new` starts a standard game with the engine playing Black and answers `newGame`; `force`
///   stops it playing either side, and `go` makes it play the side to move from then on.
/// - Each `move` is answered with `legalMove` or `illegalMove` once `confirmMoves` was sent, and
///   if the engine plays the side now to move, it starts thinking.
/// - After thinking it sends `evaluation`s, then its `move`, then a `ponder` with the reply it
///   expects, which the game shows as a hint.
/// - `searchDepth` sets the depth; the thinking time follows from it as in Apple's Chess (see
///   `timeLimit(forDepth:)`). `moveNow` plays the best move found so far.
///
/// The search runs on a Dispatch queue, so the actor keeps answering commands while it thinks.
public actor SwiftEngine: EngineConnection {

    public nonisolated let events: AsyncStream<EngineEvent>
    private let continuation: AsyncStream<EngineEvent>.Continuation

    private var position = Position.standard
    /// The positions before `position`, oldest first, for take-backs and repetitions.
    private var earlierPositions = [Position]()
    /// The side the engine plays, or `nil` in force mode.
    private var engineSide: PieceColor? = .black
    private var depthLimit = EngineLevel.default.searchDepth
    private var confirmsMoves = false
    private var isStopped = false

    private var searchNumber = 0
    private var runningSearch: (number: Int, signal: StopSignal)?

    public init() {
        (events, continuation) = AsyncStream.makeStream(of: EngineEvent.self)
    }

    /// Nothing to launch: the engine is ready once made.
    public func start() async throws {}

    public func send(_ commands: [EngineCommand]) async {
        for command in commands where !isStopped {
            handle(command)
        }
    }

    public func stop() async {
        shutDown()
    }

    // MARK: Commands

    private func handle(_ command: EngineCommand) {
        switch command {
        case .xboard, .pondering, .post:
            break
        case .confirmMoves:
            confirmsMoves = true
        case .new:
            cancelSearch()
            reset(to: .standard)
            engineSide = .black
            continuation.yield(.newGame)
        case let .variant(variant):
            cancelSearch()
            reset(to: .start(variant))
        case .force:
            cancelSearch()
            engineSide = nil
        case .go:
            cancelSearch()
            engineSide = position.sideToMove
            startSearch()
        case let .move(move):
            cancelSearch()
            guard position.isLegal(move) else {
                continuation.yield(.illegalMove(move.coordinate))
                return
            }
            earlierPositions.append(position)
            position = position.applyingUnchecked(move)
            if confirmsMoves {
                continuation.yield(.legalMove(move))
            }
            if engineSide == position.sideToMove {
                startSearch()
            }
        case .remove:
            cancelSearch()
            takeBack(2)
        case .undo:
            cancelSearch()
            takeBack(1)
        case .moveNow:
            runningSearch?.signal.stop()
        case let .searchDepth(depth):
            depthLimit = max(1, depth)
        case let .setBoard(fen):
            cancelSearch()
            if let board = try? Position(fen: fen, variant: position.variant) {
                reset(to: board)
            } else {
                continuation.yield(.output("Illegal position: \(fen)"))
            }
        case let .ping(number):
            continuation.yield(.pong(number))
        case .quit:
            shutDown()
        }
    }

    private func reset(to start: Position) {
        position = start
        earlierPositions = []
    }

    private func takeBack(_ count: Int) {
        guard earlierPositions.count >= count else { return }
        position = earlierPositions[earlierPositions.count - count]
        earlierPositions.removeLast(count)
    }

    private func shutDown() {
        guard !isStopped else { return }
        isStopped = true
        cancelSearch()
        continuation.yield(.exited(0))
        continuation.finish()
    }

    // MARK: Thinking

    private func cancelSearch() {
        runningSearch?.signal.cancel()
        runningSearch = nil
    }

    private func startSearch() {
        searchNumber += 1
        let number = searchNumber
        let signal = StopSignal()
        runningSearch = (number, signal)

        let root = position
        let gameKeys = earlierPositions.map(\.zobristKey)
        let limits = SearchLimits(
            depth: depthLimit,
            time: Self.timeLimit(forDepth: depthLimit),
            noise: Self.noise(forDepth: depthLimit),
            seed: UInt64.random(in: .min ... .max)
        )
        let continuation = self.continuation
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let searcher = Searcher(limits: limits, signal: signal, gameKeys: gameKeys) { report in
                guard !signal.isCancelled else { return }
                // Like sjeng's whispers: pawns, from the engine's side; a mate as ±(1000 - plies).
                let score = report.isMate
                    ? (report.score > 0 ? 1 : -1) * (1000 - Double(Score.mate - abs(report.score)))
                    : Double(report.score) / 100
                continuation.yield(.evaluation(depth: report.depth, score: score))
            }
            let report = searcher.search(root)
            Task {
                await self?.finishSearch(number, report: report)
            }
        }
    }

    private func finishSearch(_ number: Int, report: SearchReport?) {
        guard runningSearch?.number == number else { return }
        runningSearch = nil
        guard let report, engineSide == position.sideToMove, !isStopped else { return }
        earlierPositions.append(position)
        position = position.applyingUnchecked(report.bestMove)
        continuation.yield(.move(report.bestMove))
        if report.principalVariation.count > 1 {
            continuation.yield(.ponder(report.principalVariation[1]))
        }
    }

    // MARK: Strength

    /// The thinking time for a search depth. The game sends a depth for its strength level
    /// (`EngineLevel.searchDepth`); the time is the one Apple's Chess shows for that level, and
    /// at least a second, so that the deeper levels end even when the depth is out of reach.
    public static func timeLimit(forDepth depth: Int) -> Duration {
        .seconds(max(level(forDepth: depth).approximateSeconds, 1))
    }

    /// Evaluation noise for the weakest levels, which search 1 to 4 plies.
    public static func noise(forDepth depth: Int) -> Int {
        switch depth {
        case ...1: 80
        case 2: 60
        case 3: 40
        case 4: 20
        default: 0
        }
    }

    private static func level(forDepth depth: Int) -> EngineLevel {
        switch depth {
        case ...10: EngineLevel(clamping: depth)
        case ...20: EngineLevel(clamping: 11)
        default: .strongest
        }
    }
}

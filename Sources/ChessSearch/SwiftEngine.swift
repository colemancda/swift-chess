import ChessCore
import ChessEngine
import Foundation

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
/// - `searchDepth` sets the strength: the game sends the depth sjeng searches at each level, and
///   `limits(forDepth:)` turns it into a search that plays about as well as sjeng does there.
///   `moveNow` plays the best move found so far.
///
/// Each search runs on a thread of its own, so the actor keeps answering commands while it
/// thinks. The thread gets a large stack: the search recurses up to `Searcher.maxPly` plies, and
/// Dispatch's worker threads, with half a megabyte, are too small for that in debug builds.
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

    /// 16 MB, far more than the deepest search needs.
    private static let searchStackSize = 16 << 20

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
        var seeded = Self.limits(forDepth: depthLimit)
        seeded.seed = UInt64.random(in: .min ... .max)
        let limits = seeded
        let continuation = self.continuation
        let thread = Thread { [weak self] in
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
        thread.stackSize = Self.searchStackSize
        thread.qualityOfService = .userInitiated
        thread.name = "SwiftEngine search"
        thread.start()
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

    /// How to search for the depth sjeng would be given, which stands for a strength level
    /// (`EngineLevel.searchDepth`).
    ///
    /// This engine extends checks and resolves captures, so at the same nominal depth it beats
    /// sjeng: measured with `Scripts/engine-match.sh`, its depth 3 scored 80% against sjeng's
    /// depth 4 and its depth 5 about even against sjeng's 7. So each level searches shallower than
    /// sjeng's, and the weakest add noise to every evaluation, which makes them vary from game to
    /// game and slip as a beginner does. The table is tuned so that each level plays about as
    /// well as sjeng at the same level, as Apple's Chess on the Mac plays.
    ///
    /// The time limit is the time Apple's Chess shows for the level, and at least a second.
    public static func limits(forDepth depth: Int) -> SearchLimits {
        let level = level(forDepth: depth)
        let (searchDepth, noise) = calibration[level.rawValue - 1]
        return SearchLimits(depth: searchDepth, time: .seconds(max(level.approximateSeconds, 1)), noise: noise)
    }

    /// Search depth and noise in centipawns for levels 1 to 12.
    static let calibration: [(depth: Int, noise: Int)] = [
        (1, 350), (1, 180), (1, 60), (2, 0), (3, 25), (4, 0),
        (5, 0), (7, 0), (8, 0), (9, 0), (18, 0), (28, 0),
    ]

    private static func level(forDepth depth: Int) -> EngineLevel {
        switch depth {
        case ...10: EngineLevel(clamping: depth)
        case ...20: EngineLevel(clamping: 11)
        default: .strongest
        }
    }
}

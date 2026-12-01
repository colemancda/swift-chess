import ChessCore
import ChessEngine
import Foundation
@testable import ChessGame

/// An engine that records the commands it receives and emits events on request.
///
/// Like sjeng, it confirms each `new` with a new-game event, unless told not to.
actor FakeEngine: EngineConnection {

    nonisolated let events: AsyncStream<EngineEvent>
    private let continuation: AsyncStream<EngineEvent>.Continuation
    private(set) var sent = [EngineCommand]()
    private(set) var isStarted = false
    private(set) var isStopped = false
    private let confirmsNewGame: Bool

    init(confirmsNewGame: Bool = true) {
        self.confirmsNewGame = confirmsNewGame
        (events, continuation) = AsyncStream.makeStream(of: EngineEvent.self)
    }

    func start() throws {
        isStarted = true
    }

    func send(_ commands: [EngineCommand]) {
        sent += commands
        if confirmsNewGame, commands.contains(.new) {
            continuation.yield(.newGame)
        }
    }

    func stop() {
        isStopped = true
        continuation.yield(.exited(0))
        continuation.finish()
    }

    func emit(_ event: EngineEvent) {
        continuation.yield(event)
    }

    func crash() {
        continuation.yield(.exited(nil))
        continuation.finish()
    }

    func count(of command: EngineCommand) -> Int {
        sent.filter { $0 == command }.count
    }
}

/// A board that records what it was asked to show.
@MainActor
final class FakeDisplay: GameDisplay {
    var shownPositions = [Position]()
    var animatedMoves = [Move]()
    var selectedSquare: Square?
    var selectedInHand: Piece?
    var targetSquares: Set<Square> = []
    var lastMove: Move?
    var hintMove: Move?
    var checkSquare: Square?

    func showPosition(_ position: Position) {
        shownPositions.append(position)
    }

    func animateMove(_ move: Move) async {
        animatedMoves.append(move)
    }
}

/// Waits for a condition the controller reaches asynchronously, such as handling an engine event.
@MainActor
func waitUntil(
    timeout: Duration = .seconds(5),
    _ condition: @MainActor () async -> Bool
) async throws {
    let deadline = ContinuousClock.now.advanced(by: timeout)
    while !(await condition()) {
        guard ContinuousClock.now < deadline else {
            throw WaitTimeout()
        }
        try await Task.sleep(for: .milliseconds(5))
    }
}

struct WaitTimeout: Error {}

extension Move {
    init(_ coordinate: String) {
        self = Move(coordinate: coordinate)!
    }
}

/// A square from its name, for tests.
func sq(_ name: String) -> Square {
    Square(name)!
}

import ChessEngine

/// A running chess engine as the game controller uses it: commands in, events out.
///
/// `SjengEngine` is the real one; tests use a scripted stand-in.
public protocol EngineConnection: AnyObject, Sendable {
    /// The engine's output, ending with `.exited` when the process stops.
    var events: AsyncStream<EngineEvent> { get }
    /// Launches the engine.
    func start() async throws
    /// Sends commands in order.
    func send(_ commands: [EngineCommand]) async
    /// Quits the engine and waits for it to exit.
    func stop() async
}

extension SjengEngine: EngineConnection {}

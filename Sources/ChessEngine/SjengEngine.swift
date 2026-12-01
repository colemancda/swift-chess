#if os(macOS) || os(Linux)
// Runs sjeng as a separate process, which iOS doesn't allow; swift-subprocess builds only here.
import ChessCore
import Foundation
import Subprocess
#if canImport(System)
import System
#else
import SystemPackage
#endif

/// Errors from starting the engine.
public enum EngineError: Error, Hashable, Sendable, CustomStringConvertible {
    /// No sjeng executable was found.
    case executableNotFound
    /// `start()` was called on an engine that is already running.
    case alreadyStarted

    public var description: String {
        switch self {
        case .executableNotFound: "The sjeng engine was not found"
        case .alreadyStarted: "The engine is already running"
        }
    }
}

/// The sjeng engine, running as a separate process and spoken to over the xboard protocol.
///
/// Apple's Chess ran sjeng the same way, with `NSTask` and pipes (MBCEngine.mm). The engine
/// process holds all of sjeng's state, so each `SjengEngine` is independent: one per game.
///
/// Commands are written in the order `send` is called. Everything the engine prints arrives,
/// one parsed line at a time, on `events`, which ends with `.exited` when the process stops.
public actor SjengEngine {

    /// Where the engine runs from and what it needs there.
    public struct Configuration: Sendable {
        /// The sjeng executable.
        public var executable: URL
        /// The engine's working directory. sjeng reads `sjeng.rc` and its opening books from
        /// here, and writes its learning files here, so it must be writable.
        public var workingDirectory: URL
        /// Files copied into the working directory before the engine starts, if not there yet:
        /// `sjeng.rc` and the opening books.
        public var resources: [URL]

        public init(executable: URL, workingDirectory: URL, resources: [URL] = []) {
            self.executable = executable
            self.workingDirectory = workingDirectory
            self.resources = resources
        }

        /// The located executable, run from an `engine` folder in Application Support, as Chess
        /// runs from `~/Library/Application Support/Chess`.
        public static func standard(resources: [URL] = []) throws -> Configuration {
            guard let executable = EngineLocator.locate() else {
                throw EngineError.executableNotFound
            }
            let support = try FileManager.default.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )
            let folder = Bundle.main.bundleIdentifier ?? "swift-chess"
            return Configuration(
                executable: executable,
                workingDirectory: support.appendingPathComponent(folder).appendingPathComponent("engine"),
                resources: resources
            )
        }
    }

    public let configuration: Configuration

    /// The engine's output, one event per line, ending with `.exited`.
    public nonisolated let events: AsyncStream<EngineEvent>

    private let eventContinuation: AsyncStream<EngineEvent>.Continuation
    private var input: AsyncStream<String>.Continuation?
    private var process: Task<Void, Never>?

    /// Whether the engine process is running.
    public private(set) var isRunning = false

    public init(configuration: Configuration) {
        self.configuration = configuration
        (events, eventContinuation) = AsyncStream.makeStream(of: EngineEvent.self, bufferingPolicy: .unbounded)
    }

    /// Launches the engine and puts it in xboard mode with move confirmations, as Chess does.
    public func start() throws {
        guard process == nil else {
            throw EngineError.alreadyStarted
        }
        try prepareWorkingDirectory()
        Self.ignoreBrokenPipes()

        let (commands, input) = AsyncStream.makeStream(of: String.self, bufferingPolicy: .unbounded)
        self.input = input
        let events = eventContinuation
        let configuration = configuration
        isRunning = true

        process = Task.detached { [weak self] in
            var status: Int32?
            do {
                let result = try await run(
                    .path(FilePath(configuration.executable.path)),
                    workingDirectory: FilePath(configuration.workingDirectory.path),
                    input: .inputWriter,
                    output: .sequence,
                    error: .discarded
                ) { execution in
                    async let reading: Void = {
                        // When the engine's output ends, it has exited: stop writing to it.
                        defer { input.finish() }
                        for try await line in execution.standardOutput.strings() {
                            events.yield(EngineEvent(line: line))
                        }
                    }()
                    for await text in commands {
                        do {
                            _ = try await execution.standardInputWriter.write(text)
                        } catch {
                            break
                        }
                    }
                    try? await execution.standardInputWriter.finish()
                    try await reading
                }
                if case let .exited(code) = result.terminationStatus {
                    status = code
                }
            } catch {
                status = nil
            }
            events.yield(.exited(status))
            events.finish()
            await self?.processEnded()
        }

        send(.xboard)
        send(.confirmMoves)
    }

    /// Sends a command. Commands sent before `start()` or after the engine stopped are dropped.
    public func send(_ command: EngineCommand) {
        input?.yield(command.text)
    }

    /// Sends several commands in order.
    public func send(_ commands: [EngineCommand]) {
        for command in commands {
            send(command)
        }
    }

    /// Asks the engine to quit and waits for it to exit, terminating it after 5 seconds.
    public func stop() async {
        await stop(timeout: .seconds(5))
    }

    /// Asks the engine to quit and waits for it to exit. If it hasn't exited within `timeout`,
    /// the process is terminated.
    public func stop(timeout: Duration) async {
        guard let process else { return }
        send(.quit)
        input?.finish()
        let exited = await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                await process.value
                return true
            }
            group.addTask {
                try? await Task.sleep(for: timeout)
                return false
            }
            let first = await group.next() ?? false
            group.cancelAll()
            return first
        }
        if !exited {
            process.cancel()
            await process.value
        }
    }

    private func processEnded() {
        isRunning = false
        input = nil
        process = nil
    }

    private func prepareWorkingDirectory() throws {
        let fileManager = FileManager.default
        let directory = configuration.workingDirectory
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        for resource in configuration.resources {
            let destination = directory.appendingPathComponent(resource.lastPathComponent)
            if !fileManager.fileExists(atPath: destination.path) {
                try fileManager.copyItem(at: resource, to: destination)
            }
        }
    }

    /// Writing to an engine that has just exited must fail with an error, not end the app.
    private static func ignoreBrokenPipes() {
        _ = brokenPipesIgnored
    }

    private static let brokenPipesIgnored: Void = {
        signal(SIGPIPE, SIG_IGN)
    }()
}

extension SjengEngine: EngineConnection {}
#endif

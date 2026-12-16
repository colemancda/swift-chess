// Plays engines against each other to measure their strength: SwiftEngine against sjeng at the
// same level, or SwiftEngine against itself at two levels.
//
//     Scripts/engine-match.sh [--games N] [--variant NAME] [--max-plies N] ENGINE ENGINE
//
// An engine is "swift:LEVEL" or "sjeng:LEVEL", LEVEL being 1 to 12 as in the app's strength
// setting. Games alternate colours and start from a set of short openings (in variants, from two
// random moves), so the same pair of engines doesn't play the same game twice. Each game is
// printed as it ends, then the score of the first engine and an Elo difference.
//
// It runs where sjeng can run as a separate program: macOS and Linux.

#if os(macOS) || os(Linux)
import ChessCore
import ChessEngine
import ChessSearch
import Foundation

struct EngineSpec: CustomStringConvertible {
    enum Kind: String { case swift, sjeng }

    var kind: Kind
    var level: EngineLevel

    init?(_ text: String) {
        let parts = text.split(separator: ":")
        guard parts.count == 2, let kind = Kind(rawValue: String(parts[0])),
              let number = Int(parts[1]), let level = EngineLevel(rawValue: number) else {
            return nil
        }
        self.kind = kind
        self.level = level
    }

    var description: String { "\(kind.rawValue):\(level.rawValue)" }
}

struct Options {
    var games = 10
    var variant = Variant.normal
    var maxPlies = 300
    var engines = [EngineSpec]()
    var sjengExecutable: URL?
    var sjengResources = [URL]()
}

enum MatchError: Error, CustomStringConvertible {
    case usage(String)
    case engineStopped(String)
    case illegalMove(String)

    var description: String {
        switch self {
        case let .usage(text), let .engineStopped(text), let .illegalMove(text): text
        }
    }
}

/// Short, common openings to start games from, as coordinate moves.
let openings: [[String]] = [
    ["e2e4", "e7e5", "g1f3", "b8c6"],
    ["e2e4", "c7c5", "g1f3", "d7d6"],
    ["e2e4", "e7e6", "d2d4", "d7d5"],
    ["e2e4", "c7c6", "d2d4", "d7d5"],
    ["d2d4", "d7d5", "c2c4", "e7e6"],
    ["d2d4", "g8f6", "c2c4", "g7g6"],
    ["d2d4", "g8f6", "c2c4", "e7e6"],
    ["c2c4", "e7e5", "b1c3", "g8f6"],
    ["g1f3", "d7d5", "g2g3", "g8f6"],
    ["e2e4", "d7d5", "e4d5", "d8d5"],
]

/// One engine in a game, with its events.
final class Player {
    let spec: EngineSpec
    let engine: any EngineConnection
    var events: AsyncStream<EngineEvent>.Iterator
    var isPlaying = false

    init(spec: EngineSpec, options: Options, directory: URL) throws {
        self.spec = spec
        switch spec.kind {
        case .swift:
            engine = SwiftEngine()
        case .sjeng:
            guard let executable = options.sjengExecutable else {
                throw MatchError.usage("sjeng wasn't found: build it with `swift build -c release --product sjeng`, or set SJENG_PATH")
            }
            engine = SjengEngine(configuration: .init(executable: executable, workingDirectory: directory, resources: options.sjengResources))
        }
        events = engine.events.makeAsyncIterator()
    }

    /// Waits for an event that matches, failing if the engine stops or takes too long. An engine
    /// that runs over is stopped, which ends its events.
    func next(timeout: Duration, _ matches: (EngineEvent) -> Bool) async throws -> EngineEvent {
        let engine = self.engine
        let watchdog = Task {
            try await Task.sleep(for: timeout)
            await engine.stop()
        }
        defer { watchdog.cancel() }
        while let event = await events.next() {
            if case .exited = event {
                throw MatchError.engineStopped("\(spec) stopped, or took longer than \(timeout)")
            }
            if matches(event) {
                return event
            }
        }
        throw MatchError.engineStopped("\(spec) stopped")
    }
}

/// Plays one game and returns its result and why it ended.
func playGame(white: EngineSpec, black: EngineSpec, opening: [Move], options: Options) async throws -> (GameResult, String) {
    var game = try Game(variant: options.variant)
    for move in opening {
        try game.play(move)
    }
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("engine-match-\(UUID().uuidString)")
    let players = [
        PieceColor.white: try Player(spec: white, options: options, directory: directory.appendingPathComponent("white")),
        .black: try Player(spec: black, options: options, directory: directory.appendingPathComponent("black")),
    ]
    defer { try? FileManager.default.removeItem(at: directory) }

    for player in players.values {
        try await player.engine.start()
        // No pondering: an engine thinking on its opponent's time would take its processor time.
        await player.engine.send([.xboard, .new, .variant(options.variant), .searchDepth(player.spec.level.searchDepth), .pondering(false), .force])
        _ = try await player.next(timeout: .seconds(30)) { $0 == .newGame }
        await player.engine.send(opening.map(EngineCommand.move))
    }

    var reason = ""
    while !game.isOver {
        if game.moves.count >= options.maxPlies {
            game.result = .draw
            reason = "move limit"
            break
        }
        let side = game.position.sideToMove
        let player = players[side]!
        if !player.isPlaying {
            await player.engine.send([.go])
            player.isPlaying = true
        }
        // The deepest levels think for minutes on Chess's clock; allow for that and more.
        let limit = Duration.seconds(max(60, player.spec.level.approximateSeconds * 4))
        guard case let .move(move) = try await player.next(timeout: limit, { if case .move = $0 { true } else { false } }) else {
            continue
        }
        guard game.position.isLegal(move) else {
            throw MatchError.illegalMove("\(player.spec) played the illegal \(move) in \(game.position.fen)")
        }
        try game.play(move)
        await players[side.opposite]!.engine.send([.move(move)])
    }
    if reason.isEmpty {
        reason = game.outcome.map(describe) ?? "ended"
    }
    for player in players.values {
        await player.engine.stop()
    }
    return (game.result, reason)
}

func describe(_ outcome: Outcome) -> String {
    switch outcome {
    case .checkmate: "checkmate"
    case .stalemate: "stalemate"
    case .insufficientMaterial: "insufficient material"
    case .fiftyMoveRule: "fifty-move rule"
    case .threefoldRepetition: "repetition"
    case .lostAllPieces: "lost all pieces"
    case .stalemateWin: "no moves left"
    }
}

/// An opening for game `number`: a line from the list in standard chess, or two random moves.
func opening(_ number: Int, variant: Variant) -> [Move] {
    if variant == .normal {
        return openings[(number / 2) % openings.count].map { Move(coordinate: $0)! }
    }
    var generator = SeededGenerator(seed: UInt64(number / 2 + 1))
    var position = Position.start(variant)
    var moves = [Move]()
    for _ in 0..<2 {
        guard let move = position.legalMoves().randomElement(using: &generator) else { break }
        moves.append(move)
        position = position.applyingUnchecked(move)
    }
    return moves
}

struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64

    init(seed: UInt64) {
        state = seed &* 0x9E37_79B9_7F4A_7C15
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

func parseOptions() throws -> Options {
    var options = Options()
    var arguments = CommandLine.arguments.dropFirst()
    while let argument = arguments.popFirst() {
        switch argument {
        case "--games":
            guard let value = arguments.popFirst().flatMap(Int.init), value > 0 else { throw MatchError.usage("--games needs a number") }
            options.games = value
        case "--variant":
            guard let value = arguments.popFirst().flatMap(Variant.init(name:)) else { throw MatchError.usage("--variant needs normal, crazyhouse, suicide or losers") }
            options.variant = value
        case "--max-plies":
            guard let value = arguments.popFirst().flatMap(Int.init), value > 0 else { throw MatchError.usage("--max-plies needs a number") }
            options.maxPlies = value
        default:
            guard let spec = EngineSpec(argument) else { throw MatchError.usage("Unknown argument \(argument)") }
            options.engines.append(spec)
        }
    }
    guard options.engines.count == 2 else {
        throw MatchError.usage("usage: engine-match [--games N] [--variant NAME] [--max-plies N] swift:LEVEL sjeng:LEVEL")
    }

    // sjeng: SJENG_PATH, then beside this executable, where `swift build --product sjeng` puts it.
    let here = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent()
    let beside = here.appendingPathComponent(EngineLocator.executableName)
    if let path = ProcessInfo.processInfo.environment[EngineLocator.environmentVariable] {
        options.sjengExecutable = URL(fileURLWithPath: path)
    } else if FileManager.default.isExecutableFile(atPath: beside.path) {
        options.sjengExecutable = beside
    } else {
        options.sjengExecutable = EngineLocator.locate()
    }
    // sjeng's files: an app bundle's resources/sjeng, or Resources/sjeng in the checkout.
    let resources = ProcessInfo.processInfo.environment["BUNDLE_PATH"].map {
        URL(fileURLWithPath: $0).appendingPathComponent("resources/sjeng")
    } ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/sjeng")
    options.sjengResources = ["normal.opn", "sjeng.rc"].map { resources.appendingPathComponent($0) }
        .filter { FileManager.default.fileExists(atPath: $0.path) }
    return options
}

func elo(score: Double) -> String {
    guard score > 0, score < 1 else { return score <= 0 ? "-∞" : "+∞" }
    return String(format: "%+.0f", -400 * log10(1 / score - 1))
}

// A write to an engine that has just quit must fail, not kill the match.
signal(SIGPIPE, SIG_IGN)

/// Writes a line at once, unbuffered, so a log is complete up to the moment a match stops.
func say(_ line: String) {
    FileHandle.standardOutput.write(Data((line + "\n").utf8))
}

do {
    let options = try parseOptions()
    let (first, second) = (options.engines[0], options.engines[1])
    say("\(first) against \(second): \(options.games) games of \(options.variant.rawValue)")
    var wins = 0, draws = 0, losses = 0
    for number in 0..<options.games {
        let firstIsWhite = number % 2 == 0
        let (white, black) = firstIsWhite ? (first, second) : (second, first)
        let started = ContinuousClock.now
        let (result, reason) = try await playGame(white: white, black: black, opening: opening(number, variant: options.variant), options: options)
        let firstScore: Double
        switch result {
        case .draw, .undecided:
            draws += 1
            firstScore = 0.5
        case .whiteWins:
            if firstIsWhite { wins += 1 } else { losses += 1 }
            firstScore = firstIsWhite ? 1 : 0
        case .blackWins:
            if firstIsWhite { losses += 1 } else { wins += 1 }
            firstScore = firstIsWhite ? 0 : 1
        }
        let seconds = (ContinuousClock.now - started).components.seconds
        say("Game \(number + 1): \(white) – \(black) \(result.rawValue) (\(reason), \(seconds) s); \(first) scores \(firstScore)")
    }
    let score = (Double(wins) + Double(draws) / 2) / Double(options.games)
    say("\(first): +\(wins) =\(draws) -\(losses), \(String(format: "%.1f", score * 100))%, Elo \(elo(score: score)) against \(second)")
} catch {
    FileHandle.standardError.write(Data("engine-match: \(error)\n".utf8))
    exit(1)
}
#else
print("engine-match runs on macOS and Linux, where sjeng can run as a separate program.")
#endif

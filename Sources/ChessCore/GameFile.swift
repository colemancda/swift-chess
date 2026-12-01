import Foundation

/// Who plays a side: a person or the engine.
public enum PlayerKind: String, Hashable, Sendable, Codable, CaseIterable {
    case human
    case engine
}

/// A saved game: the game itself plus who plays each side and the engine's strength.
///
/// The app saves it as JSON. It can also import Chess.app's `.game` files, which are property
/// lists written by Apple's Chess (MBCDocument's `saveGameToDict`).
public struct GameFile: Hashable, Sendable, Codable {

    /// The format version this code writes.
    public static let currentVersion = 1

    /// The format version of the file.
    public var version: Int

    public var game: Game
    public var white: PlayerKind
    public var black: PlayerKind

    /// The engine strength, as Chess's search-time level: 1 to 10 search that many plies deep,
    /// 11 and 12 search 20 and 30.
    public var engineLevel: Int?

    public init(game: Game, white: PlayerKind = .human, black: PlayerKind = .engine, engineLevel: Int? = nil) {
        self.version = Self.currentVersion
        self.game = game
        self.white = white
        self.black = black
        self.engineLevel = engineLevel
    }

    /// Reads a game file saved as JSON.
    public init(data: Data) throws(ChessError) {
        do {
            self = try JSONDecoder().decode(GameFile.self, from: data)
        } catch let error as ChessError {
            throw error
        } catch {
            throw .invalidGameFile(String(describing: error))
        }
        guard version <= Self.currentVersion else {
            throw .invalidGameFile("version \(version) is newer than this app supports")
        }
    }

    /// The file as JSON.
    public func data() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    /// The game as PGN. Engine players are marked with `WhiteType` / `BlackType` "program"
    /// tags, as Apple's Chess marks them.
    public func pgn() -> String {
        var tags = [(name: String, value: String)]()
        if white == .engine {
            tags.append(("WhiteType", "program"))
        }
        if black == .engine {
            tags.append(("BlackType", "program"))
        }
        return PGN.string(for: game, additionalTags: tags)
    }

    /// Reads the first game in PGN text, with player kinds from `WhiteType` / `BlackType` tags.
    public init(pgn text: String) throws(ChessError) {
        let game = try PGN.game(from: text)
        func kind(_ tag: String) -> PlayerKind {
            text.contains("[\(tag) \"program\"]") || text.contains("[\(tag): \"program\"]") ? .engine : .human
        }
        self.init(game: game, white: kind("WhiteType"), black: kind("BlackType"))
    }

    /// Imports a `.game` file saved by Apple's Chess.
    ///
    /// Chess stores the moves in engine notation under "Moves", one per line, and the current
    /// position as FEN under "Position". When there are moves, they are replayed from the
    /// standard start; otherwise the game starts from "Position".
    public init(chessAppGame data: Data) throws(ChessError) {
        let plist: Any
        do {
            plist = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        } catch {
            throw .invalidGameFile("not a property list: \(error)")
        }
        guard let dictionary = plist as? [String: Any] else {
            throw .invalidGameFile("expected a dictionary")
        }
        func string(_ key: String) -> String {
            dictionary[key] as? String ?? ""
        }

        let variantName = string("Variant")
        let variant = Variant(name: variantName) ?? .normal
        guard variant.isSupported else {
            throw .unsupportedVariant(variant)
        }

        let moves = string("Moves")
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingWhitespace() }
            .filter { !$0.isEmpty }
        var game: Game
        if moves.isEmpty, !string("Position").isEmpty {
            game = try Game(startPosition: Position(fen: string("Position"), variant: variant), variant: variant)
        } else {
            game = try Game(variant: variant)
        }
        for text in moves {
            guard let move = Move(coordinate: text) else {
                throw .invalidGameFile("unreadable move \(text)")
            }
            do {
                try game.play(move)
            } catch {
                throw .invalidGameFile("move \(game.moves.count + 1), \(text): \(error)")
            }
        }

        game.info = GameInfo(
            event: string("Event"),
            city: string("City"),
            country: string("Country"),
            date: string("StartDate"),
            time: string("StartTime"),
            white: string("White"),
            black: string("Black")
        )
        if let result = GameResult(rawValue: string("Result")), result != .undecided {
            game.result = result
        }

        var level: Int?
        if let value = dictionary["MBCSearchTime"] as? Int {
            level = value
        } else if let value = dictionary["MBCSearchTime"] as? NSNumber {
            level = value.intValue
        } else if let value = Int(string("MBCSearchTime")) {
            level = value
        }

        self.init(
            game: game,
            white: string("WhiteType") == "program" ? .engine : .human,
            black: string("BlackType") == "program" ? .engine : .human,
            engineLevel: level
        )
    }
}

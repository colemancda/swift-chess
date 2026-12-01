// Portable Game Notation. The tags follow what Apple's Chess writes (MBCDocument's PGN header):
// the Seven Tag Roster with Site as "City, Country", a Time tag, and Variant for non-standard games.

/// Reads and writes games in PGN.
public enum PGN {

    /// Writes a game in PGN. `additionalTags` go after the standard ones, such as
    /// `("WhiteType", "program")` to mark an engine player.
    public static func string(for game: Game, additionalTags: [(name: String, value: String)] = []) -> String {
        let info = game.info
        var tags: [(String, String)] = [
            ("Event", info.event.isEmpty ? "?" : info.event),
            ("Site", site(city: info.city, country: info.country)),
            ("Date", info.date.isEmpty ? "????.??.??" : info.date),
            ("Round", "-"),
            ("White", info.white.isEmpty ? "?" : info.white),
            ("Black", info.black.isEmpty ? "?" : info.black),
            ("Result", game.result.rawValue),
        ]
        if !info.time.isEmpty {
            tags.append(("Time", info.time))
        }
        if game.variant != .normal {
            tags.append(("Variant", game.variant.rawValue))
        }
        if game.startPosition != .standard {
            tags.append(("SetUp", "1"))
            tags.append(("FEN", game.startPosition.fen))
        }
        tags += additionalTags.map { ($0.name, $0.value) }

        var text = tags.map { "[\($0) \"\(escape($1))\"]\n" }.joined()
        text += "\n"

        var tokens = [String]()
        for (index, (position, move)) in zip(game.positions, game.moves).enumerated() {
            if position.sideToMove == .white {
                tokens.append("\(position.fullmoveNumber).")
            } else if index == 0 {
                tokens.append("\(position.fullmoveNumber)...")
            }
            tokens.append(position.san(for: move))
        }
        tokens.append(game.result.rawValue)

        var line = ""
        for token in tokens {
            if !line.isEmpty, line.count + 1 + token.count > 79 {
                text += line + "\n"
                line = ""
            }
            line += line.isEmpty ? token : " " + token
        }
        text += line + "\n"
        return text
    }

    /// Reads the first game in PGN text. Comments, variations and annotation glyphs are skipped.
    public static func game(from text: String) throws(ChessError) -> Game {
        var scanner = Scanner(Array(text))
        let tags = try scanner.readTags()
        var game = try makeGame(tags: tags)

        var tokenResult: GameResult?
        while let token = try scanner.nextMoveToken() {
            if let result = GameResult(rawValue: token) {
                tokenResult = result
                break
            }
            let san = withoutMoveNumber(token)
            guard !san.isEmpty else { continue }
            do {
                try game.play(san: san)
            } catch {
                throw .invalidPGN("move \(game.moves.count + 1), \(san): \(error)")
            }
        }

        let declared = tokenResult ?? tags["Result"].flatMap(GameResult.init(rawValue:)) ?? .undecided
        if declared != .undecided {
            game.result = declared
        }
        return game
    }

    /// Strips a move number such as "12." or "12..." from the front of a token, leaving "0-0" alone.
    private static func withoutMoveNumber(_ token: String) -> String {
        let digits = token.prefix { $0.isNumber }
        let rest = token.dropFirst(digits.count)
        guard !digits.isEmpty, rest.first == "." else { return token }
        return String(rest.drop { $0 == "." })
    }

    private static func makeGame(tags: [String: String]) throws(ChessError) -> Game {
        var variant = Variant.normal
        if let name = tags["Variant"]?.lowercased(), name != "standard", name != "chess" {
            guard let named = Variant(rawValue: name) else {
                throw .invalidPGN("unknown variant \(name)")
            }
            variant = named
        }
        var start = Position.standard
        if let fen = tags["FEN"] {
            start = try Position(fen: fen)
        }
        var game = try Game(startPosition: start, variant: variant)

        func value(_ name: String) -> String {
            guard let value = tags[name], value != "?", value != "????.??.??" else { return "" }
            return value
        }
        let site = value("Site")
        var city = site
        var country = ""
        if let comma = site.lastIndex(of: ",") {
            city = String(site[..<comma].trimmingWhitespace())
            country = String(site[site.index(after: comma)...].trimmingWhitespace())
        }
        game.info = GameInfo(
            event: value("Event"),
            city: city,
            country: country,
            date: value("Date"),
            time: value("Time"),
            white: value("White"),
            black: value("Black")
        )
        return game
    }

    private static func site(city: String, country: String) -> String {
        switch (city.isEmpty, country.isEmpty) {
        case (true, true): "?"
        case (false, true): city
        case (true, false): country
        case (false, false): "\(city), \(country)"
        }
    }

    private static func escape(_ value: String) -> String {
        var escaped = ""
        for character in value {
            if character == "\\" || character == "\"" {
                escaped.append("\\")
            }
            escaped.append(character)
        }
        return escaped
    }

    /// Splits PGN text into tags and movetext tokens.
    private struct Scanner {
        let characters: [Character]
        var index = 0

        init(_ characters: [Character]) {
            self.characters = characters
            if characters.first == "\u{FEFF}" {
                index = 1
            }
        }

        mutating func skipWhitespace() {
            while index < characters.count, characters[index].isWhitespace {
                index += 1
            }
        }

        mutating func readTags() throws(ChessError) -> [String: String] {
            var tags = [String: String]()
            while true {
                skipWhitespace()
                guard index < characters.count, characters[index] == "[" else { return tags }
                index += 1
                var name = ""
                while index < characters.count, !characters[index].isWhitespace, characters[index] != "\"" {
                    name.append(characters[index])
                    index += 1
                }
                skipWhitespace()
                guard index < characters.count, characters[index] == "\"" else {
                    throw .invalidPGN("tag \(name) has no quoted value")
                }
                index += 1
                var value = ""
                while index < characters.count, characters[index] != "\"" {
                    if characters[index] == "\\", index + 1 < characters.count {
                        index += 1
                    }
                    value.append(characters[index])
                    index += 1
                }
                guard index < characters.count else {
                    throw .invalidPGN("tag \(name) is not closed")
                }
                index += 1
                while index < characters.count, characters[index] != "]" {
                    index += 1
                }
                index += 1
                // Apple's Chess wrote "[WhiteType: ...]" with a colon.
                if name.hasSuffix(":") {
                    name.removeLast()
                }
                tags[name] = value
            }
        }

        /// The next move, move number or result token, or `nil` at the end of the game.
        mutating func nextMoveToken() throws(ChessError) -> String? {
            while true {
                skipWhitespace()
                guard index < characters.count else { return nil }
                switch characters[index] {
                case "{":
                    try skip(to: "}")
                case ";":
                    // A comment to the end of the line, which may also be the end of the text.
                    try? skip(to: "\n")
                case "%" where index == 0 || characters[index - 1] == "\n":
                    try? skip(to: "\n")
                case "(":
                    try skipVariation()
                case "$":
                    index += 1
                    while index < characters.count, characters[index].isNumber {
                        index += 1
                    }
                case "[":
                    // The next game's tags.
                    return nil
                default:
                    var token = ""
                    while index < characters.count,
                          !characters[index].isWhitespace,
                          !"{};()[$".contains(characters[index]) {
                        token.append(characters[index])
                        index += 1
                    }
                    return token
                }
            }
        }

        private mutating func skip(to terminator: Character) throws(ChessError) {
            while index < characters.count, characters[index] != terminator {
                index += 1
            }
            guard index < characters.count else {
                throw .invalidPGN("missing \(terminator)")
            }
            index += 1
        }

        private mutating func skipVariation() throws(ChessError) {
            var depth = 0
            while index < characters.count {
                switch characters[index] {
                case "(":
                    depth += 1
                    index += 1
                case ")":
                    depth -= 1
                    index += 1
                    if depth == 0 { return }
                case "{":
                    try skip(to: "}")
                default:
                    index += 1
                }
            }
            throw .invalidPGN("unclosed variation")
        }
    }
}

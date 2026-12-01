import ChessCore

/// Something the engine reported, parsed from one line of its output.
///
/// The cases follow the rules of Apple's Chess engine lexer (MBCEngineCommands.l).
public enum EngineEvent: Hashable, Sendable {
    /// The engine plays this move.
    case move(Move)
    /// The move the engine is currently considering. Between moves it is the reply the engine
    /// expects from its opponent, which Chess shows as a hint.
    case ponder(Move)
    /// The engine accepted a move it was sent (needs `confirmMoves`).
    case legalMove(Move)
    /// The engine rejected a move it was sent; the text is what followed "Illegal move".
    case illegalMove(String)
    /// The answer to `ping`.
    case pong(Int)
    /// The engine has started a new game.
    case newGame
    /// The engine declared the game over, with its reason.
    case result(GameResult, reason: String)
    /// The engine process ended, with its exit status if known.
    case exited(Int32?)
    /// Any other line, such as search statistics.
    case output(String)

    /// Parses one line of engine output.
    public init(line: String) {
        let text = String(line.trimming(" \t\r"))
        if let move = Self.move(after: "move ", in: text) {
            self = .move(move)
        } else if let move = Self.move(after: "ponder ", in: text) {
            self = .ponder(move)
        } else if text.hasPrefix("Illegal move") {
            let detail = text.dropFirst("Illegal move".count).drop { $0 == ":" || $0 == " " }
            self = .illegalMove(String(detail))
        } else if text.hasPrefix("Legal move: "), let move = Self.move(after: "Legal move: ", in: text) {
            self = .legalMove(move)
        } else if text.hasPrefix("pong "), let number = Int(text.dropFirst(5)) {
            self = .pong(number)
        } else if text.hasPrefix("tellics set 1 Sjeng") {
            self = .newGame
        } else if let result = Self.result(in: text) {
            self = result
        } else {
            self = .output(text)
        }
    }

    private static func move(after prefix: String, in text: String) -> Move? {
        guard text.hasPrefix(prefix) else { return nil }
        let rest = text.dropFirst(prefix.count)
        guard !rest.contains(" ") else { return nil }
        return Move(coordinate: rest)
    }

    private static func result(in text: String) -> EngineEvent? {
        for result in [GameResult.draw, .whiteWins, .blackWins] where text.hasPrefix(result.rawValue) {
            var reason = String(text.dropFirst(result.rawValue.count).trimming(" "))
            if reason.hasPrefix("{"), reason.hasSuffix("}") {
                reason = String(reason.dropFirst().dropLast())
            }
            return .result(result, reason: reason)
        }
        return nil
    }
}

extension StringProtocol {

    func trimming(_ set: String) -> Substring {
        let characters = self[...]
        guard let start = characters.firstIndex(where: { !set.contains($0) }),
              let end = characters.lastIndex(where: { !set.contains($0) }) else {
            return ""
        }
        return Substring(characters[start...end])
    }
}

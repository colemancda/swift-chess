import ChessCore

/// A command sent to the engine in the xboard protocol, as Apple's Chess sends them (MBCEngine.mm).
public enum EngineCommand: Hashable, Sendable {
    /// Switches the engine to xboard mode. Sent first.
    case xboard
    /// Makes sjeng answer each move it receives with "Legal move: …" or "Illegal move: …".
    case confirmMoves
    /// Starts a new game from the standard position, with the engine playing Black.
    case new
    /// Selects a variant for the new game. Standard chess needs no command.
    case variant(Variant)
    /// Stops the engine from moving; moves it receives are only played on its board.
    case force
    /// Makes the engine play the side to move and start thinking.
    case go
    /// A move for the side to move.
    case move(Move)
    /// Takes back the last two moves, one by each side.
    case remove
    /// Takes back the last move.
    case undo
    /// Makes the engine play its best move so far. sjeng reads it while searching, so it is
    /// sent without a newline, as Chess sends it.
    case moveNow
    /// Limits the search depth, in plies.
    case searchDepth(Int)
    /// Sets up a position from FEN.
    case setBoard(String)
    /// Asks for "pong" with the same number once all earlier commands are done.
    case ping(Int)
    /// Turns thinking on the opponent's time on (`hard`) or off (`easy`).
    case pondering(Bool)
    /// Turns on search reports, which sjeng prints as `tellics whisper` lines with its evaluation.
    case post
    /// Ends the engine process.
    case quit

    /// The text written to the engine.
    public var text: String {
        switch self {
        case .xboard: "xboard\n"
        case .confirmMoves: "confirm_moves\n"
        case .new: "new\n"
        case let .variant(variant): variant == .normal ? "" : "variant \(variant.rawValue)\n"
        case .force: "force\n"
        case .go: "go\n"
        case let .move(move): move.coordinate + "\n"
        case .remove: "remove\n"
        case .undo: "undo\n"
        case .moveNow: "?"
        case let .searchDepth(depth): "sd \(depth)\n"
        case let .setBoard(fen): "setboard \(fen)\n"
        case let .ping(number): "ping \(number)\n"
        case let .pondering(enabled): enabled ? "hard\n" : "easy\n"
        case .post: "post\n"
        case .quit: "quit\n"
        }
    }
}

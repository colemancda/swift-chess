/// Errors from reading notation or playing moves.
public enum ChessError: Error, Hashable, Sendable, CustomStringConvertible {
    /// The FEN text is malformed or describes an impossible position.
    case invalidFEN(String)
    /// The move is not legal in the position.
    case illegalMove(Move)
    /// The SAN text names no legal move.
    case invalidSAN(String)
    /// The SAN text matches more than one legal move.
    case ambiguousSAN(String)
    /// The PGN text is malformed.
    case invalidPGN(String)
    /// The game file is malformed.
    case invalidGameFile(String)
    /// The game uses a variant whose rules ChessCore doesn't implement yet.
    case unsupportedVariant(Variant)

    public var description: String {
        switch self {
        case let .invalidFEN(reason): "Invalid FEN: \(reason)"
        case let .illegalMove(move): "Illegal move \(move)"
        case let .invalidSAN(text): "No legal move matches \(text)"
        case let .ambiguousSAN(text): "More than one legal move matches \(text)"
        case let .invalidPGN(reason): "Invalid PGN: \(reason)"
        case let .invalidGameFile(reason): "Invalid game file: \(reason)"
        case let .unsupportedVariant(variant): "The \(variant.rawValue) variant isn't supported yet"
        }
    }
}

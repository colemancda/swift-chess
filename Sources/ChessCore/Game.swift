/// Details about a game, as Apple's Chess records them and writes into the PGN header.
public struct GameInfo: Hashable, Sendable, Codable {
    public var event: String
    public var city: String
    public var country: String
    /// The start date in PGN form, "YYYY.MM.DD".
    public var date: String
    /// The start time, "HH:MM:SS".
    public var time: String
    public var white: String
    public var black: String

    public init(
        event: String = "",
        city: String = "",
        country: String = "",
        date: String = "",
        time: String = "",
        white: String = "",
        black: String = ""
    ) {
        self.event = event
        self.city = city
        self.country = country
        self.date = date
        self.time = time
        self.white = white
        self.black = black
    }
}

/// A game: its starting position, the moves played and its result.
public struct Game: Hashable, Sendable {

    /// The rule set.
    public let variant: Variant

    /// The position before the first move.
    public let startPosition: Position

    /// The moves played, in order.
    public private(set) var moves: [Move] = []

    /// The positions after each move; `positions[0]` is the start position.
    public private(set) var positions: [Position]

    /// Players, event and place.
    public var info = GameInfo()

    /// The result. It is set from `outcome` when the rules end the game, and can be set
    /// directly for a resignation or an agreed draw.
    public var result: GameResult = .undecided

    public init(startPosition: Position = .standard, variant: Variant = .normal, info: GameInfo = GameInfo()) throws(ChessError) {
        guard variant.isSupported else {
            throw .unsupportedVariant(variant)
        }
        var start = startPosition
        if start.variant != variant {
            start.setVariant(variant)
        }
        self.variant = variant
        self.startPosition = start
        self.positions = [start]
        self.info = info
    }

    /// The current position.
    public var position: Position {
        positions[positions.count - 1]
    }

    /// The last move played, if any.
    public var lastMove: Move? {
        moves.last
    }

    /// Whether the game has ended, by the rules or by a result being set.
    public var isOver: Bool {
        result != .undecided
    }

    /// Plays a legal move and updates the result if the rules end the game.
    public mutating func play(_ move: Move) throws(ChessError) {
        guard !isOver else {
            throw .illegalMove(move)
        }
        let next = try position.applying(move)
        moves.append(move)
        positions.append(next)
        if let outcome {
            result = outcome.result
        }
    }

    /// Plays a move given in SAN.
    public mutating func play(san: String) throws(ChessError) {
        try play(position.move(fromSAN: san))
    }

    /// Takes back the last `count` moves. Returns false, changing nothing, if fewer were played.
    @discardableResult
    public mutating func undo(_ count: Int = 1) -> Bool {
        guard count >= 0, count <= moves.count else { return false }
        moves.removeLast(count)
        positions.removeLast(count)
        result = outcome?.result ?? .undecided
        return true
    }

    /// Why the rules end the game in the current position, if they do.
    public var outcome: Outcome? {
        let position = self.position
        let toMove = position.sideToMove
        let noMoves = position.legalMoves().isEmpty
        switch variant {
        case .normal, .crazyhouse:
            if noMoves {
                return position.isCheck ? .checkmate(winner: toMove.opposite) : .stalemate
            }
            if variant == .normal, position.hasInsufficientMaterial {
                return .insufficientMaterial
            }
        case .losers:
            // The side reduced to its bare king, mated or stalemated wins, as in Chess's outcome.
            for color in [toMove, toMove.opposite] where position.pieceCount(color) == 1 {
                return .lostAllPieces(winner: color)
            }
            if noMoves {
                return position.isCheck ? .checkmate(winner: toMove) : .stalemateWin(winner: toMove)
            }
        case .suicide:
            for color in [toMove, toMove.opposite] where position.pieceCount(color) == 0 {
                return .lostAllPieces(winner: color)
            }
            if noMoves {
                let mine = position.pieceCount(toMove)
                let theirs = position.pieceCount(toMove.opposite)
                if mine == theirs {
                    return .stalemate
                }
                return .stalemateWin(winner: mine < theirs ? toMove : toMove.opposite)
            }
        }
        if position.halfmoveClock >= 100 {
            return .fiftyMoveRule
        }
        let key = position.repetitionKey
        let reversible = min(position.halfmoveClock, positions.count - 1)
        let repetitions = positions.suffix(reversible + 1).filter { $0.repetitionKey == key }.count
        if repetitions >= 3 {
            return .threefoldRepetition
        }
        return nil
    }

    /// The moves in SAN, in order.
    public var sanMoves: [String] {
        zip(positions, moves).map { position, move in
            position.san(for: move)
        }
    }
}

extension Game: Codable {

    private enum CodingKeys: String, CodingKey {
        case variant
        case startPosition
        case moves
        case info
        case result
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let variant = try container.decode(Variant.self, forKey: .variant)
        let fen = try container.decode(String.self, forKey: .startPosition)
        let moves = try container.decode([Move].self, forKey: .moves)
        try self.init(startPosition: Position(fen: fen, variant: variant), variant: variant)
        info = try container.decode(GameInfo.self, forKey: .info)
        for move in moves {
            try play(move)
        }
        result = try container.decode(GameResult.self, forKey: .result)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(variant, forKey: .variant)
        try container.encode(startPosition.fen, forKey: .startPosition)
        try container.encode(moves, forKey: .moves)
        try container.encode(info, forKey: .info)
        try container.encode(result, forKey: .result)
    }
}

import ChessCore

/// Scores a position without searching, in centipawns from the side to move's point of view.
///
/// Every term is written for this engine. The piece-square values come from small formulas
/// (distance from the centre, how far a piece has advanced) rather than tables, and each variant
/// gets its own idea of what is good:
/// - Standard chess: material, piece placement, pawn structure, rooks on open files, the bishop
///   pair and a pawn shield for the king, blended from middlegame to endgame values.
/// - Crazyhouse: pieces are worth less on the board and a little more in hand, and the king
///   needs cover, more so the more the opponent holds to drop.
/// - Suicide: fewer pieces is better, since the goal is to lose them all.
/// - Losers: less material is better too, but the king can't be given away.
enum Evaluator {

    static func evaluate(_ position: Position) -> Int {
        switch position.variant {
        case .normal, .crazyhouse: standard(position)
        case .suicide: suicide(position)
        case .losers: losers(position)
        }
    }

    // MARK: Standard and Crazyhouse

    /// The value of each piece in standard chess.
    static func value(of kind: PieceKind) -> Int {
        switch kind {
        case .pawn: 100
        case .knight: 320
        case .bishop: 330
        case .rook: 500
        case .queen: 900
        case .king: 0
        }
    }

    /// Crazyhouse values: captured pieces come back, so the gap between them is smaller.
    static func crazyhouseValue(of kind: PieceKind) -> Int {
        switch kind {
        case .pawn: 100
        case .knight: 240
        case .bishop: 250
        case .rook: 340
        case .queen: 600
        case .king: 0
        }
    }

    /// How much each piece counts toward the game being a middlegame; 24 at the start.
    private static func phaseWeight(of kind: PieceKind) -> Int {
        switch kind {
        case .knight, .bishop: 1
        case .rook: 2
        case .queen: 4
        default: 0
        }
    }

    private static let droppable: [PieceKind] = [.pawn, .knight, .bishop, .rook, .queen]
    private static let fullPhase = 24
    private static let tempo = 10
    private static let fileA: UInt64 = 0x0101_0101_0101_0101

    private static func standard(_ position: Position) -> Int {
        let isCrazyhouse = position.variant == .crazyhouse
        // One lane per side, White first. SIMD pairs live on the stack, where arrays would allocate.
        var middlegame = SIMD2<Int>.zero
        var endgame = SIMD2<Int>.zero
        var phase = 0
        var pawns = SIMD2<UInt64>.zero
        var rookFiles = SIMD2<UInt8>.zero
        var bishops = SIMD2<Int>.zero
        var minors = SIMD2<Int>.zero
        var majors = SIMD2<Int>.zero
        var kings = SIMD2<Int>(-1, -1)

        for index in 0..<64 {
            guard let piece = position[Square.all[index]] else { continue }
            let side = Int(piece.color.rawValue)
            let file = index & 7
            let rank = piece.color == .white ? index >> 3 : 7 - (index >> 3)
            let value = isCrazyhouse ? crazyhouseValue(of: piece.kind) : value(of: piece.kind)
            let (placementMiddle, placementEnd) = placement(of: piece.kind, file: file, rank: rank)
            middlegame[side] += value + placementMiddle
            endgame[side] += value + placementEnd
            phase += phaseWeight(of: piece.kind)
            switch piece.kind {
            case .pawn: pawns[side] |= 1 << UInt64(index)
            case .rook: rookFiles[side] |= 1 << UInt8(file); majors[side] += 1
            case .queen: majors[side] += 1
            case .bishop: bishops[side] += 1; minors[side] += 1
            case .knight: minors[side] += 1
            case .king: kings[side] = index
            }
        }

        if !isCrazyhouse, pawns[0] | pawns[1] == 0, majors == .zero, minors[0] <= 1, minors[1] <= 1 {
            return 0
        }

        for side in 0...1 {
            let color = PieceColor(rawValue: UInt8(side))!
            let (pawnMiddle, pawnEnd) = pawnStructure(own: pawns[side], enemy: pawns[1 - side], color: color, isCrazyhouse: isCrazyhouse)
            middlegame[side] += pawnMiddle
            endgame[side] += pawnEnd

            let allPawns = pawns[0] | pawns[1]
            for file in 0..<8 where rookFiles[side] & (1 << UInt8(file)) != 0 {
                let mask = fileA << UInt64(file)
                if allPawns & mask == 0 {
                    middlegame[side] += 20
                    endgame[side] += 10
                } else if pawns[side] & mask == 0 {
                    middlegame[side] += 10
                    endgame[side] += 5
                }
            }

            if bishops[side] >= 2 {
                middlegame[side] += 30
                endgame[side] += 50
            }

            if kings[side] >= 0 {
                let king = kings[side]
                middlegame[side] += kingShelter(king: king, color: color, pawns: pawns[side], isCrazyhouse: isCrazyhouse)
                if isCrazyhouse {
                    let danger = dropDanger(around: king, position: position, attacker: color.opposite)
                    middlegame[side] -= danger
                    endgame[side] -= danger
                }
            }

            if isCrazyhouse {
                for kind in droppable {
                    let held = position.countInHand(Piece(color, kind)) * crazyhouseValue(of: kind) * 115 / 100
                    middlegame[side] += held
                    endgame[side] += held
                }
            }
        }

        // Crazyhouse never really reaches an endgame: captured pieces come back.
        let middlegameShare = isCrazyhouse ? fullPhase : min(phase, fullPhase)
        let white = (middlegame[0] * middlegameShare + endgame[0] * (fullPhase - middlegameShare)) / fullPhase
        let black = (middlegame[1] * middlegameShare + endgame[1] * (fullPhase - middlegameShare)) / fullPhase
        let score = position.sideToMove == .white ? white - black : black - white
        return score + tempo
    }

    /// Placement bonuses for the middlegame and the endgame, for a piece on `file` and on `rank`
    /// counted from its own side (0 is its back rank).
    static func placement(of kind: PieceKind, file: Int, rank: Int) -> (Int, Int) {
        let fileCentre = min(file, 7 - file)
        let rankCentre = min(rank, 7 - rank)
        let centre = fileCentre + rankCentre
        switch kind {
        case .pawn:
            let advance = [0, 0, 0, 5, 10, 15, 30, 0][rank]
            let centrePawn = fileCentre == 3 && (rank == 3 || rank == 4) ? 15 : 0
            return (advance + centrePawn, [0, 0, 5, 10, 20, 35, 55, 0][rank])
        case .knight:
            return (centre * 6 - 18, centre * 5 - 15)
        case .bishop:
            return (centre * 3 - 8 - (rank == 0 ? 5 : 0), centre * 3 - 9)
        case .rook:
            return ((rank == 6 ? 20 : 0) + (fileCentre == 3 ? 5 : 0), rank == 6 ? 10 : 0)
        case .queen:
            return (centre * 2 - 6, centre * 4 - 12)
        case .king:
            let middlegame = rank == 0 ? [20, 30, 10, 0, 0, 10, 30, 20][file] : -12 * rank - 10
            return (middlegame, centre * 8 - 24)
        }
    }

    private static func pawnStructure(own: UInt64, enemy: UInt64, color: PieceColor, isCrazyhouse: Bool) -> (Int, Int) {
        var middlegame = 0
        var endgame = 0
        var remaining = own
        while remaining != 0 {
            let index = remaining.trailingZeroBitCount
            remaining &= remaining - 1
            let file = index & 7
            let rank = index >> 3
            let relativeRank = color == .white ? rank : 7 - rank
            let fileMask = fileA << UInt64(file)
            let neighbours = (file > 0 ? fileA << UInt64(file - 1) : 0) | (file < 7 ? fileA << UInt64(file + 1) : 0)

            if !isCrazyhouse {
                if (own & fileMask).nonzeroBitCount > 1 {
                    middlegame -= 10
                    endgame -= 20
                }
                if own & neighbours == 0 {
                    middlegame -= 10
                    endgame -= 15
                }
            }

            // Passed: no enemy pawn ahead on its own or a neighbouring file.
            let ahead: UInt64 = color == .white
                ? (rank < 7 ? ~UInt64(0) << UInt64((rank + 1) * 8) : 0)
                : (rank > 0 ? ~UInt64(0) >> UInt64((8 - rank) * 8) : 0)
            if enemy & (fileMask | neighbours) & ahead == 0 {
                let divisor = isCrazyhouse ? 2 : 1
                middlegame += [0, 5, 10, 15, 25, 40, 60, 0][relativeRank] / divisor
                endgame += [0, 10, 20, 35, 55, 85, 120, 0][relativeRank] / divisor
            }
        }
        return (middlegame, endgame)
    }

    /// A bonus for pawns in front of a king that stays on its first two ranks.
    private static func kingShelter(king: Int, color: PieceColor, pawns: UInt64, isCrazyhouse: Bool) -> Int {
        let file = king & 7
        let rank = king >> 3
        let relativeRank = color == .white ? rank : 7 - rank
        guard relativeRank <= 1 else { return isCrazyhouse ? -40 : -15 }
        let forward = color == .white ? 1 : -1
        var shelter = 0
        for fileOffset in -1...1 {
            let shieldFile = file + fileOffset
            guard (0..<8).contains(shieldFile) else { continue }
            for step in 1...2 {
                let shieldRank = rank + forward * step
                guard (0..<8).contains(shieldRank) else { continue }
                if pawns & (1 << UInt64(shieldRank * 8 + shieldFile)) != 0 {
                    shelter += step == 1 ? 12 : 6
                    break
                }
            }
        }
        return isCrazyhouse ? shelter * 2 : shelter
    }

    /// Crazyhouse: empty squares next to the king are where the opponent can drop pieces with
    /// check. The more it holds, the worse each one is.
    private static func dropDanger(around king: Int, position: Position, attacker: PieceColor) -> Int {
        var power = 0
        for kind in droppable {
            let weight = kind == .queen ? 4 : kind == .pawn ? 1 : 2
            power += position.countInHand(Piece(attacker, kind)) * weight
        }
        let file = king & 7
        let rank = king >> 3
        var empty = 0
        for fileOffset in -1...1 {
            for rankOffset in -1...1 where fileOffset != 0 || rankOffset != 0 {
                guard let square = Square(file: file + fileOffset, rank: rank + rankOffset) else { continue }
                if position[square] == nil {
                    empty += 1
                }
            }
        }
        return empty * (4 + power * 3)
    }

    // MARK: Suicide and Losers

    private static func suicide(_ position: Position) -> Int {
        let us = position.sideToMove
        var score = 0
        for index in 0..<64 {
            guard let piece = position[Square.all[index]] else { continue }
            // Strong pieces are harder to give away, as they escape more easily.
            let weight = switch piece.kind {
            case .pawn: 100
            case .knight, .bishop, .king: 110
            case .rook: 120
            case .queen: 130
            }
            score += piece.color == us ? -weight : weight
        }
        return score
    }

    private static func losers(_ position: Position) -> Int {
        let us = position.sideToMove
        var score = 0
        for index in 0..<64 {
            guard let piece = position[Square.all[index]], piece.kind != .king else { continue }
            let weight = value(of: piece.kind)
            score += piece.color == us ? -weight : weight
        }
        return score
    }
}

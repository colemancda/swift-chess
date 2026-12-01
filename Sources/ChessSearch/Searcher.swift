import ChessCore
import Synchronization

/// Tells a running search to stop. `stop()` asks for the best move found so far, as `moveNow`
/// does; `cancel()` also marks the result as unwanted.
public final class StopSignal: Sendable {

    private let stopped = Atomic<Bool>(false)
    private let cancelled = Atomic<Bool>(false)

    public init() {}

    public func stop() {
        stopped.store(true, ordering: .relaxed)
    }

    public func cancel() {
        cancelled.store(true, ordering: .relaxed)
        stop()
    }

    public var isStopped: Bool {
        stopped.load(ordering: .relaxed)
    }

    public var isCancelled: Bool {
        cancelled.load(ordering: .relaxed)
    }
}

/// How long and how deep to search, and how much to vary the play.
public struct SearchLimits: Hashable, Sendable {
    /// The deepest iteration, in plies.
    public var depth: Int
    /// The thinking time. No iteration starts after half of it, and the search stops when it
    /// runs out.
    public var time: Duration
    /// Up to this many centipawns of noise are added to each evaluation, so the weakest levels
    /// play differently from game to game and make human-like slips. 0 plays the best move found.
    public var noise: Int
    /// Seeds the noise.
    public var seed: UInt64

    public init(depth: Int, time: Duration, noise: Int = 0, seed: UInt64 = 0) {
        self.depth = depth
        self.time = time
        self.noise = noise
        self.seed = seed
    }
}

/// The result of a search, or of one iteration of it.
public struct SearchReport: Hashable, Sendable {
    /// The depth of the last completed iteration; 0 if none completed.
    public var depth: Int
    /// The score in centipawns from the side to move, or a mate score.
    public var score: Int
    /// The move to play.
    public var bestMove: Move
    /// The line the search expects, starting with `bestMove`. Its second move is the reply the
    /// engine expects, which the game shows as a hint.
    public var principalVariation: [Move]
    /// Positions searched.
    public var nodes: Int

    /// Whether the score is a forced win or loss rather than an evaluation.
    public var isMate: Bool {
        Score.isDecisive(score)
    }
}

/// An alpha-beta search over ChessCore's legal moves.
///
/// - Iterative deepening, one ply at a time, with a principal-variation search at each node.
/// - A quiescence search at the leaves: captures in standard chess and Crazyhouse, every forced
///   capture in Suicide and Losers.
/// - A transposition table, and draws by repetition and the fifty-move rule.
/// - Move ordering: the table's move, captures by most valuable victim, killer moves, history.
/// - Check extensions; in standard chess and Crazyhouse also null-move pruning and late-move
///   reductions, which Suicide and Losers, full of zugzwang, would get wrong.
///
/// A searcher is used on one thread at a time.
public final class Searcher {

    static let maxPly = 64

    private let limits: SearchLimits
    private let signal: StopSignal
    private let onIteration: (SearchReport) -> Void

    private var table: TranspositionTable
    /// Keys of the positions before the current node: the game's, then the search path.
    private var keys: [UInt64]
    /// One move list and one scored list per ply, reused so the search allocates nothing as it goes.
    private var moveLists = [[Move]](repeating: [], count: Searcher.maxPly + 1)
    private var scoredLists = [[ScoredMove]](repeating: [], count: Searcher.maxPly + 1)
    private var killers = [UInt16](repeating: 0, count: Searcher.maxPly * 2)
    private var history = [Int](repeating: 0, count: Move.historyCount)
    private var nodes = 0
    private var aborted = false
    private var deadline = ContinuousClock.now
    private var rootBest: Move?
    /// Off for the one-ply search that finds the expected reply, which needs no reply of its own.
    private var findsExpectedReply = true

    /// - Parameters:
    ///   - gameKeys: the Zobrist keys of the game's positions before the one to search, oldest
    ///     first, for spotting repetitions.
    ///   - onIteration: called after each completed iteration, on the searching thread.
    public convenience init(
        limits: SearchLimits,
        signal: StopSignal = StopSignal(),
        gameKeys: [UInt64] = [],
        onIteration: @escaping (SearchReport) -> Void = { _ in }
    ) {
        self.init(limits: limits, signal: signal, gameKeys: gameKeys, tableSize: 20, onIteration: onIteration)
    }

    /// `tableSize` is the base-2 logarithm of the number of transposition table entries.
    init(
        limits: SearchLimits,
        signal: StopSignal = StopSignal(),
        gameKeys: [UInt64] = [],
        tableSize: Int,
        onIteration: @escaping (SearchReport) -> Void = { _ in }
    ) {
        table = TranspositionTable(log2Count: tableSize)
        self.limits = limits
        self.signal = signal
        self.keys = gameKeys
        self.onIteration = onIteration
        keys.reserveCapacity(gameKeys.count + Self.maxPly + 8)
    }

    /// Searches `root` and returns the move to play, or `nil` if there is no legal move.
    public func search(_ root: Position) -> SearchReport? {
        let start = ContinuousClock.now
        deadline = start.advanced(by: limits.time)
        let rootMoves = root.legalMoves()
        guard let firstMove = rootMoves.first else { return nil }
        if rootMoves.count == 1 {
            let report = withExpectedReply(SearchReport(depth: 0, score: staticEvaluation(root), bestMove: firstMove, principalVariation: [firstMove], nodes: 0), root: root)
            onIteration(report)
            return report
        }

        var completed: SearchReport?
        for depth in 1...max(1, limits.depth) {
            rootBest = nil
            let score = negamax(root, depth: depth, alpha: -Score.infinity, beta: Score.infinity, ply: 0, allowNull: false)
            if aborted {
                break
            }
            let best = rootBest ?? firstMove
            let report = SearchReport(depth: depth, score: score, bestMove: best, principalVariation: principalVariation(root, first: best, length: depth), nodes: nodes)
            completed = report
            onIteration(report)
            let elapsed = ContinuousClock.now - start
            // A mate within the depth searched can't be bettered; a longer one found through
            // extensions might, by a shorter mate a deeper search finds.
            let isProvenMate = Score.isDecisive(score) && Score.mate - abs(score) <= depth
            if isProvenMate || elapsed * 2 > limits.time {
                break
            }
        }

        if var report = completed {
            // An interrupted iteration searches the previous best move first, so a different
            // best move from it has already been shown to be better.
            if let partial = rootBest, partial != report.bestMove {
                report.bestMove = partial
                report.principalVariation = principalVariation(root, first: partial, length: report.depth)
            }
            report.nodes = nodes
            return withExpectedReply(report, root: root)
        }
        let best = rootBest ?? firstMove
        return withExpectedReply(SearchReport(depth: 0, score: 0, bestMove: best, principalVariation: [best], nodes: nodes), root: root)
    }

    /// Makes sure the line names the reply the engine expects, which the game shows as a hint.
    /// A shallow search may not have searched the reply far enough to remember it; then a
    /// one-ply search of the position after the best move finds it.
    private func withExpectedReply(_ report: SearchReport, root: Position) -> SearchReport {
        guard findsExpectedReply, report.principalVariation.count < 2 else { return report }
        let next = root.applyingUnchecked(report.bestMove)
        let replySearch = Searcher(limits: SearchLimits(depth: 1, time: .milliseconds(200)), tableSize: 10)
        replySearch.findsExpectedReply = false
        guard let reply = replySearch.search(next)?.bestMove else { return report }
        var report = report
        report.principalVariation = [report.bestMove, reply]
        return report
    }

    // MARK: Search

    private func shouldStop() -> Bool {
        if aborted {
            return true
        }
        if nodes & 1023 == 0, signal.isStopped || ContinuousClock.now >= deadline {
            aborted = true
        }
        return aborted
    }

    private func negamax(_ position: Position, depth: Int, alpha: Int, beta: Int, ply: Int, allowNull: Bool) -> Int {
        if shouldStop() { return 0 }
        nodes += 1
        let key = position.zobristKey
        if ply > 0 {
            if let score = Rules.decidedScore(position, ply: ply) { return score }
            if isRepetition(key, halfmoveClock: position.halfmoveClock) { return 0 }
        }
        let inCheck = position.isCheck
        var depth = depth
        if inCheck, ply < Self.maxPly / 2 {
            depth += 1
        }
        if depth <= 0 {
            return quiescence(position, alpha: alpha, beta: beta, ply: ply, quiescencePly: 0)
        }
        if ply >= Self.maxPly - 1 {
            return staticEvaluation(position, key: key)
        }

        var alpha = alpha
        var tableMove: UInt16 = 0
        if let entry = table.probe(key) {
            tableMove = entry.move
            if ply > 0, Int(entry.depth) >= depth {
                let score = Self.scoreFromTable(Int(entry.score), ply: ply)
                switch TranspositionTable.Bound(rawValue: entry.bound) {
                case .exact: return score
                case .lower where score >= beta: return score
                case .upper where score <= alpha: return score
                default: break
                }
            }
        }

        let moveCount = prepareMoves(position, ply: ply, tableMove: tableMove)
        if moveCount == 0 {
            return Rules.noMovesScore(position, inCheck: inCheck, ply: ply)
        }

        keys.append(key)
        defer { keys.removeLast() }

        let allowsPruning = position.variant == .normal || position.variant == .crazyhouse
        if allowNull, allowsPruning, ply > 0, !inCheck, depth >= 3, beta < Score.mateBound, hasPieces(position) {
            var passed = position
            passed.sideToMove = position.sideToMove.opposite
            passed.enPassantSquare = nil
            let reduction = depth >= 6 ? 3 : 2
            let score = -negamax(passed, depth: depth - 1 - reduction, alpha: -beta, beta: -beta + 1, ply: ply + 1, allowNull: false)
            if aborted { return 0 }
            if score >= beta {
                return beta
            }
        }

        let originalAlpha = alpha
        var best = -Score.infinity
        var bestMove: Move?
        for index in 0..<moveCount {
            let move = nextMove(ply: ply, index: index)
            let next = position.applyingUnchecked(move)
            let isQuiet = !position.isCapture(move) && move.promotion == nil
            var score: Int
            if index == 0 {
                score = -negamax(next, depth: depth - 1, alpha: -beta, beta: -alpha, ply: ply + 1, allowNull: true)
            } else {
                var reduction = 0
                if allowsPruning, depth >= 3, index >= 3, isQuiet, !inCheck, !next.isCheck {
                    reduction = index >= 10 ? 2 : 1
                }
                score = -negamax(next, depth: depth - 1 - reduction, alpha: -alpha - 1, beta: -alpha, ply: ply + 1, allowNull: true)
                if score > alpha, reduction > 0 {
                    score = -negamax(next, depth: depth - 1, alpha: -alpha - 1, beta: -alpha, ply: ply + 1, allowNull: true)
                }
                if score > alpha, score < beta {
                    score = -negamax(next, depth: depth - 1, alpha: -beta, beta: -alpha, ply: ply + 1, allowNull: true)
                }
            }
            if aborted { return 0 }
            if score > best {
                best = score
                bestMove = move
                if ply == 0 {
                    rootBest = move
                }
                if score > alpha {
                    alpha = score
                    if alpha >= beta {
                        if isQuiet {
                            rememberQuietCutoff(move, ply: ply, depth: depth)
                        }
                        break
                    }
                }
            }
        }

        let bound: TranspositionTable.Bound = best <= originalAlpha ? .upper : best >= beta ? .lower : .exact
        table.store(key, move: bestMove?.packed ?? 0, score: Self.scoreToTable(best, ply: ply), depth: depth, bound: bound)
        return best
    }

    private func quiescence(_ position: Position, alpha: Int, beta: Int, ply: Int, quiescencePly: Int) -> Int {
        if shouldStop() { return 0 }
        nodes += 1
        if let score = Rules.decidedScore(position, ply: ply) { return score }
        if ply >= Self.maxPly - 1 {
            return staticEvaluation(position)
        }
        var alpha = alpha

        switch position.variant {
        case .suicide, .losers:
            // Captures are compulsory, so a position with one to make can't be judged as it
            // stands: every capture is searched, until a quiet position or the limit.
            let moveCount = prepareMoves(position, ply: ply, tableMove: 0)
            let inCheck = position.isCheck
            if moveCount == 0 {
                return Rules.noMovesScore(position, inCheck: inCheck, ply: ply)
            }
            let mustCapture = position.isCapture(moveLists[ply][0])
            guard mustCapture || inCheck, quiescencePly < 8 else {
                return staticEvaluation(position)
            }
            return searchMoves(position, count: moveCount, alpha: alpha, beta: beta, best: -Score.infinity, ply: ply, quiescencePly: quiescencePly)

        case .normal, .crazyhouse:
            let inCheck = position.isCheck
            if inCheck, quiescencePly < 4 {
                // In check, standing pat isn't an option: every evasion is searched.
                let moveCount = prepareMoves(position, ply: ply, tableMove: 0)
                if moveCount == 0 {
                    return Rules.noMovesScore(position, inCheck: true, ply: ply)
                }
                return searchMoves(position, count: moveCount, alpha: alpha, beta: beta, best: -Score.infinity, ply: ply, quiescencePly: quiescencePly)
            }

            let standPat = staticEvaluation(position)
            if standPat >= beta || quiescencePly >= 10 {
                return standPat
            }
            alpha = max(alpha, standPat)
            let captureCount = prepareMoves(position, ply: ply, tableMove: 0, capturesOnly: true)
            return searchMoves(position, count: captureCount, alpha: alpha, beta: beta, best: standPat, ply: ply, quiescencePly: quiescencePly)
        }
    }

    /// The quiescence search's loop over the prepared moves at `ply`.
    private func searchMoves(_ position: Position, count: Int, alpha: Int, beta: Int, best: Int, ply: Int, quiescencePly: Int) -> Int {
        var alpha = alpha
        var best = best
        for index in 0..<count {
            let move = nextMove(ply: ply, index: index)
            let score = -quiescence(position.applyingUnchecked(move), alpha: -beta, beta: -alpha, ply: ply + 1, quiescencePly: quiescencePly + 1)
            if aborted { return 0 }
            if score > best {
                best = score
                if score > alpha {
                    alpha = score
                    if alpha >= beta { break }
                }
            }
        }
        return best
    }

    // MARK: Helpers

    private func staticEvaluation(_ position: Position, key: UInt64? = nil) -> Int {
        let score = Evaluator.evaluate(position)
        guard limits.noise > 0 else { return score }
        let mixed = (key ?? position.zobristKey) ^ limits.seed
        let spread = UInt64(2 * limits.noise + 1)
        return score + Int(mixed.multipliedFullWidth(by: 0x9E37_79B9_7F4A_7C15).low % spread) - limits.noise
    }

    /// Whether the position at `key` already occurred since the last capture or pawn move, with
    /// the same side to move. Once is enough for the search to call it a draw.
    private func isRepetition(_ key: UInt64, halfmoveClock: Int) -> Bool {
        var index = keys.count - 2
        let limit = keys.count - halfmoveClock
        while index >= 0, index >= limit {
            if keys[index] == key {
                return true
            }
            index -= 2
        }
        return false
    }

    /// Whether the side to move has a piece other than pawns and the king, on the board or in
    /// hand. Without one, passing a move (null-move pruning) misjudges zugzwang.
    private func hasPieces(_ position: Position) -> Bool {
        let us = position.sideToMove
        for kind in Self.pieceKinds where position.countInHand(Piece(us, kind)) > 0 {
            return true
        }
        for square in Square.all {
            if let piece = position[square], piece.color == us, piece.kind != .pawn, piece.kind != .king {
                return true
            }
        }
        return false
    }

    private static let pieceKinds: [PieceKind] = [.knight, .bishop, .rook, .queen]

    private static func orderValue(of kind: PieceKind) -> Int {
        switch kind {
        case .pawn: 1
        case .knight, .bishop: 3
        case .rook: 5
        case .queen: 9
        case .king: 10
        }
    }

    struct ScoredMove {
        var score: Int
        var move: Move
    }

    /// Generates the legal moves at `ply` into its move list and scores them for ordering:
    /// the table's move, then captures by most valuable victim and least valuable attacker, then
    /// promotions, killer moves and history. Returns the number of legal moves, or with
    /// `capturesOnly` the number of captures and queen promotions, which are the only ones kept.
    private func prepareMoves(_ position: Position, ply: Int, tableMove: UInt16, capturesOnly: Bool = false) -> Int {
        position.legalMoves(into: &moveLists[ply])
        scoredLists[ply].removeAll(keepingCapacity: true)
        let killer1 = killers[ply * 2]
        let killer2 = killers[ply * 2 + 1]
        for move in moveLists[ply] {
            let isCapture = position.isCapture(move)
            if capturesOnly, !isCapture, move.promotion != .queen {
                continue
            }
            let packed = move.packed
            let score: Int
            if packed == tableMove {
                score = 3_000_000
            } else if isCapture {
                let victim = position[move.to].map { Self.orderValue(of: $0.kind) } ?? 1
                let attacker = move.from.flatMap { position[$0] }.map { Self.orderValue(of: $0.kind) } ?? 1
                score = 2_000_000 + victim * 16 - attacker
            } else if let promotion = move.promotion {
                score = 1_500_000 + Self.orderValue(of: promotion)
            } else if packed == killer1 {
                score = 1_000_002
            } else if packed == killer2 {
                score = 1_000_001
            } else {
                score = min(history[move.historyIndex], 999_999)
            }
            scoredLists[ply].append(ScoredMove(score: score, move: move))
        }
        return capturesOnly ? scoredLists[ply].count : moveLists[ply].count
    }

    /// The best-scored move not yet tried at `ply`: a selection sort, one step at a time, since a
    /// cutoff often comes after the first few moves and the rest never need sorting.
    private func nextMove(ply: Int, index: Int) -> Move {
        var best = index
        var bestScore = scoredLists[ply][index].score
        for candidate in (index + 1)..<scoredLists[ply].count where scoredLists[ply][candidate].score > bestScore {
            best = candidate
            bestScore = scoredLists[ply][candidate].score
        }
        if best != index {
            scoredLists[ply].swapAt(index, best)
        }
        return scoredLists[ply][index].move
    }

    private func rememberQuietCutoff(_ move: Move, ply: Int, depth: Int) {
        let packed = move.packed
        if ply < Self.maxPly, killers[ply * 2] != packed {
            killers[ply * 2 + 1] = killers[ply * 2]
            killers[ply * 2] = packed
        }
        history[move.historyIndex] += depth * depth
    }

    /// The expected line: `first`, then the table's best move in each following position.
    private func principalVariation(_ root: Position, first: Move, length: Int) -> [Move] {
        var line = [first]
        var position = root.applyingUnchecked(first)
        while line.count < max(length, 2) {
            guard let entry = table.probe(position.zobristKey), entry.move != 0,
                  let move = position.legalMoves().first(where: { $0.packed == entry.move }) else {
                break
            }
            line.append(move)
            position = position.applyingUnchecked(move)
        }
        return line
    }

    /// Mate scores are stored relative to the node rather than the root, so they stay right when
    /// the same position is reached at another depth.
    private static func scoreToTable(_ score: Int, ply: Int) -> Int {
        if score > Score.mateBound { return score + ply }
        if score < -Score.mateBound { return score - ply }
        return score
    }

    private static func scoreFromTable(_ score: Int, ply: Int) -> Int {
        if score > Score.mateBound { return score - ply }
        if score < -Score.mateBound { return score + ply }
        return score
    }
}

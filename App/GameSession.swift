import ChessBoard3D
import ChessCore
import ChessEngine
import ChessGame
import Observation
import SwiftUI
#if os(macOS)
import AppKit
#else
import ChessSearch
import UIKit
#endif

/// Keys for settings in `UserDefaults`.
enum SettingsKey {
    static let boardStyle = "boardStyle"
    static let pieceStyle = "pieceStyle"
    static let showsEdgeNotation = "showsEdgeNotation"
    static let turnsToSideToMove = "turnsToSideToMove"
    static let engineLevel = "engineLevel"
}

/// One document window's game: the 3D board, the game controller and the window's own state.
@MainActor
@Observable
final class GameSession {

    let board: ChessBoardScene
    let controller: GameController

    var showsNewGameSheet = false
    var showsInfoSheet = false
    var showsSettings = false
    /// Open beside the board on the Mac. On iOS the log is a sheet on an iPhone, so it starts
    /// closed.
    #if os(macOS)
    var showsGameLog = true
    #else
    var showsGameLog = false
    #endif
    var showsLastMove = true {
        didSet { board.lastMove = showsLastMove ? controller.game.lastMove : nil }
    }

    #if os(macOS)
    /// Keeps the window above other apps' windows, as Chess's floating board does.
    var isFloating = false {
        didSet { window?.level = isFloating ? .floating : .normal }
    }

    @ObservationIgnored weak var window: NSWindow? {
        didSet { window?.level = isFloating ? .floating : .normal }
    }
    #endif

    @ObservationIgnored private var turnsToSideToMove: Bool {
        UserDefaults.standard.object(forKey: SettingsKey.turnsToSideToMove) as? Bool ?? true
    }

    init(file: GameFile) {
        do {
            board = try ChessBoardScene(position: file.game.position)
        } catch {
            fatalError("The board's resources are missing: \(error)")
        }
        controller = GameController(file: file, makeEngine: Self.makeEngine)
        controller.display = self
        applySettings()
        turnCamera(animated: false)
    }

    /// sjeng runs as a helper program on the Mac. iOS can't launch one, so there the engine is
    /// SwiftEngine, in the app's own process.
    private static func makeEngine() throws -> any EngineConnection {
        #if os(macOS)
        let resources = ["normal.opn", "sjeng.rc"].compactMap {
            Bundle.main.url(forResource: $0, withExtension: nil)
        }
        return SjengEngine(configuration: try .standard(resources: resources))
        #else
        return SwiftEngine()
        #endif
    }

    func start() async {
        await controller.start()
    }

    func close() async {
        await controller.shutdown()
    }

    func newGame(players: Players, level: EngineLevel, variant: Variant) async {
        await controller.newGame(players: players, level: level, variant: variant)
        controller.setInfo(GameInfo.now())
        UserDefaults.standard.set(level.rawValue, forKey: SettingsKey.engineLevel)
        turnCamera(animated: true)
    }

    /// Reads the board settings, as the Settings window changes them.
    func applySettings() {
        let defaults = UserDefaults.standard
        board.style = defaults.string(forKey: SettingsKey.boardStyle).flatMap(BoardStyle.init(rawValue:)) ?? .default
        board.pieceStyle = defaults.string(forKey: SettingsKey.pieceStyle).flatMap(BoardStyle.init(rawValue:)) ?? board.style
        board.showsEdgeNotation = defaults.object(forKey: SettingsKey.showsEdgeNotation) as? Bool ?? true
    }

    func flip() {
        face(board.camera.facingColor.opposite, animated: true)
    }

    /// Looks from the side of the person playing; between two people, from the side to move
    /// when that setting is on.
    func turnCamera(animated: Bool) {
        let players = controller.players
        let side: PieceColor
        switch (players.white, players.black) {
        case (.human, .engine): side = .white
        case (.engine, .human): side = .black
        case (.human, .human): side = turnsToSideToMove ? controller.game.position.sideToMove : board.camera.facingColor
        default: side = board.camera.facingColor
        }
        face(side, animated: animated)
    }

    /// Tells VoiceOver what just happened on the board, such as the computer's reply.
    private func announce(_ text: String) {
        #if os(macOS)
        NSAccessibility.post(
            element: window ?? NSApp as Any,
            notification: .announcementRequested,
            userInfo: [
                .announcement: text,
                .priority: NSAccessibilityPriorityLevel.high.rawValue,
            ]
        )
        #else
        UIAccessibility.post(notification: .announcement, argument: text)
        #endif
    }

    private func face(_ side: PieceColor, animated: Bool) {
        board.camera.face(side, duration: animated ? 0.6 : 0)
        board.orientNotation(towards: side)
    }

    // MARK: Status

    var status: String {
        let game = controller.game
        if let problem = controller.engineProblem {
            return problem
        }
        switch game.result {
        case .whiteWins: return Self.winText("White", game.outcome)
        case .blackWins: return Self.winText("Black", game.outcome)
        case .draw: return Self.drawText(game.outcome)
        case .undecided: break
        }
        let side = game.position.sideToMove == .white ? "White" : "Black"
        switch controller.state {
        case .engineThinking: return "\(side): computer thinking…"
        case .stopped: return "Starting…"
        default: return game.position.isCheck ? "\(side) to move: check" : "\(side) to move"
        }
    }

    private static func winText(_ side: String, _ outcome: Outcome?) -> String {
        switch outcome {
        case .checkmate: "Checkmate: \(side) wins"
        case .lostAllPieces: "\(side) wins by losing every piece"
        case .stalemateWin: "\(side) wins: no moves left"
        default: "\(side) wins"
        }
    }

    private static func drawText(_ outcome: Outcome?) -> String {
        switch outcome {
        case .stalemate: "Draw: stalemate"
        case .insufficientMaterial: "Draw: insufficient material"
        case .fiftyMoveRule: "Draw: fifty-move rule"
        case .threefoldRepetition: "Draw: threefold repetition"
        default: "Draw agreed"
        }
    }
}

/// The session forwards the controller's display calls to the board, so it can apply the
/// window's settings, such as hiding the last-move arrow, and turn the camera after moves.
extension GameSession: GameDisplay {

    func showPosition(_ position: Position) {
        board.show(position)
    }

    func animateMove(_ move: Move) async {
        announce(board.position.spokenDescription(of: move))
        await board.animate(move)
        if controller.players == .humanVsHuman, turnsToSideToMove {
            face(board.position.sideToMove, animated: true)
        }
    }

    var selectedSquare: Square? {
        get { board.selectedSquare }
        set { board.selectedSquare = newValue }
    }

    var selectedInHand: Piece? {
        get { board.selectedInHand }
        set { board.selectedInHand = newValue }
    }

    var targetSquares: Set<Square> {
        get { board.targetSquares }
        set { board.targetSquares = newValue }
    }

    var lastMove: Move? {
        get { board.lastMove }
        set { board.lastMove = showsLastMove ? newValue : nil }
    }

    var hintMove: Move? {
        get { board.hintMove }
        set { board.hintMove = newValue }
    }

    var checkSquare: Square? {
        get { board.checkSquare }
        set { board.checkSquare = newValue }
    }
}

import ChessBoard3D
import ChessCore
import ChessEngine
import ChessGame
import Observation
import SwiftUI

/// Placeholder app shell: one game against sjeng on the 3D board. Documents, menus, the game log
/// and the new-game sheet come with the app phase.
@main
struct ChessApp: App {
    var body: some Scene {
        WindowGroup {
            GameView()
        }
        .defaultSize(width: 1100, height: 850)
    }
}

struct GameView: View {
    @State private var session = GameSession()

    var body: some View {
        let controller = session.controller
        ChessBoardView(
            board: session.board,
            interaction: BoardInteraction(
                squareClicked: { square in Task { await controller.select(square) } },
                pieceDropped: { from, to in Task { await controller.drop(from: from, to: to) } }
            )
        )
        .ignoresSafeArea()
        .navigationTitle("SwiftChess")
        .navigationSubtitle(session.status)
        .toolbar { toolbar }
        .confirmationDialog(
            "Promote to",
            isPresented: Binding(
                get: { controller.pendingPromotion != nil },
                set: { if !$0 { Task { await controller.completePromotion(nil) } } }
            )
        ) {
            ForEach(PieceKind.promotions, id: \.self) { kind in
                Button(kind.name) { Task { await controller.completePromotion(kind) } }
            }
        }
        .task { await controller.start() }
        .onDisappear { Task { await controller.shutdown() } }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        let controller = session.controller
        ToolbarItemGroup {
            Menu("New Game", systemImage: "plus") {
                Button("Human vs Computer") { Task { await controller.newGame(players: .humanVsEngine) } }
                Button("Computer vs Human") { Task { await controller.newGame(players: .engineVsHuman) } }
                Button("Human vs Human") { Task { await controller.newGame(players: .humanVsHuman) } }
                Button("Computer vs Computer") { Task { await controller.newGame(players: .engineVsEngine) } }
            }
            Button("Take Back", systemImage: "arrow.uturn.backward") { Task { await controller.takeBack() } }
                .disabled(!controller.canTakeBack)
            Button("Hint", systemImage: "lightbulb") { controller.showHint() }
                .disabled(controller.hint == nil)
            Button("Offer Draw", systemImage: "equal.circle") { Task { await controller.offerDraw() } }
                .disabled(controller.state != .waitingForHuman)
            Button("Resign", systemImage: "flag") { Task { await controller.resign() } }
                .disabled(controller.game.isOver || !controller.players.hasHuman)
            Button("Flip Board", systemImage: "arrow.triangle.2.circlepath") { session.flip() }
            Picker("Strength", selection: Binding(
                get: { controller.level.rawValue },
                set: { level in Task { await controller.setLevel(EngineLevel(clamping: level)) } }
            )) {
                ForEach(EngineLevel.range, id: \.self) { level in
                    Text("Level \(level)").tag(level)
                }
            }
            Picker("Style", selection: Binding(
                get: { session.board.style },
                set: { session.board.style = $0 }
            )) {
                ForEach(BoardStyle.allCases, id: \.self) { style in
                    Text(style.rawValue).tag(style)
                }
            }
        }
    }
}

/// The board and the game controller for one window.
@MainActor
@Observable
final class GameSession {

    let board: ChessBoardScene
    let controller: GameController

    init() {
        do {
            board = try ChessBoardScene()
        } catch {
            fatalError("The board's resources are missing: \(error)")
        }
        let resources = ["normal.opn", "sjeng.rc"].compactMap {
            Bundle.main.url(forResource: $0, withExtension: nil)
        }
        let file = GameFile(game: (try? Game()) ?? Self.unreachableGame(), white: .human, black: .engine)
        controller = GameController(file: file) {
            SjengEngine(configuration: try .standard(resources: resources))
        }
        controller.display = board
    }

    private static func unreachableGame() -> Game {
        fatalError("A standard game always starts")
    }

    var status: String {
        let game = controller.game
        if let problem = controller.engineProblem {
            return problem
        }
        switch game.result {
        case .whiteWins: return game.outcome == nil ? "White wins" : "Checkmate: White wins"
        case .blackWins: return game.outcome == nil ? "Black wins" : "Checkmate: Black wins"
        case .draw: return drawText(game.outcome)
        case .undecided: break
        }
        let side = game.position.sideToMove == .white ? "White" : "Black"
        switch controller.state {
        case .engineThinking: return "\(side): computer thinking…"
        case .animating: return "\(side) moved"
        default: return game.position.isCheck ? "\(side) to move: check" : "\(side) to move"
        }
    }

    private func drawText(_ outcome: Outcome?) -> String {
        switch outcome {
        case .stalemate: "Draw: stalemate"
        case .insufficientMaterial: "Draw: insufficient material"
        case .fiftyMoveRule: "Draw: fifty-move rule"
        case .threefoldRepetition: "Draw: threefold repetition"
        default: "Draw agreed"
        }
    }

    func flip() {
        let side = board.camera.facingColor.opposite
        board.camera.face(side)
        board.orientNotation(towards: side)
    }
}

extension ChessBoardScene: @retroactive GameDisplay {

    public func showPosition(_ position: Position) {
        show(position)
    }

    public func animateMove(_ move: Move) async {
        await animate(move)
    }
}

extension PieceKind {
    var name: String {
        switch self {
        case .king: "King"
        case .queen: "Queen"
        case .bishop: "Bishop"
        case .knight: "Knight"
        case .rook: "Rook"
        case .pawn: "Pawn"
        }
    }
}

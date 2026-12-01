import ChessBoard3D
import ChessCore
import Observation
import SwiftUI

/// Placeholder app shell: a two-player board to try the 3D board with. The engine, documents,
/// menus and sheets come with the game controller and the app phase.
@main
struct ChessApp: App {
    var body: some Scene {
        WindowGroup {
            BoardDemoView()
        }
        .defaultSize(width: 1100, height: 850)
    }
}

struct BoardDemoView: View {
    @State private var demo = BoardDemo()

    var body: some View {
        ChessBoardView(
            board: demo.board,
            interaction: BoardInteraction(
                squareClicked: { demo.click($0) },
                pieceDropped: { demo.drop(from: $0, to: $1) }
            )
        )
        .ignoresSafeArea()
        .navigationTitle("SwiftChess")
        .navigationSubtitle(demo.status)
        .toolbar {
            ToolbarItemGroup {
                Button("New Game", systemImage: "plus") { demo.newGame() }
                Button("Undo", systemImage: "arrow.uturn.backward") { demo.undo() }
                    .disabled(demo.game.moves.isEmpty)
                Button("Flip Board", systemImage: "arrow.triangle.2.circlepath") { demo.flip() }
                Picker("Style", selection: $demo.style) {
                    ForEach(BoardStyle.allCases, id: \.self) { style in
                        Text(style.rawValue).tag(style)
                    }
                }
                Toggle("Edge Notation", isOn: $demo.showsEdgeNotation)
            }
        }
    }
}

/// Plays moves from clicks and drags on the board, checking each with ChessCore.
@MainActor
@Observable
final class BoardDemo {

    let board: ChessBoardScene
    private(set) var game: Game
    private(set) var status = ""
    private var isAnimating = false

    var style: BoardStyle {
        didSet { board.style = style }
    }

    var showsEdgeNotation = true {
        didSet { board.showsEdgeNotation = showsEdgeNotation }
    }

    init() {
        do {
            game = try Game()
            board = try ChessBoardScene()
        } catch {
            fatalError("The board's resources are missing: \(error)")
        }
        style = board.style
        updateStatus()
    }

    func click(_ square: Square) {
        guard !isAnimating, !game.isOver else { return }
        let position = game.position
        if let selected = board.selectedSquare, board.targetSquares.contains(square) {
            play(move(from: selected, to: square, in: position))
        } else if let piece = position[square], piece.color == position.sideToMove, square != board.selectedSquare {
            board.selectedSquare = square
            board.targetSquares = Set(position.legalMoves(from: square).map(\.to))
        } else {
            clearSelection()
        }
    }

    func drop(from: Square, to: Square) {
        let move = move(from: from, to: to, in: game.position)
        guard !isAnimating, !game.isOver, game.position.isLegal(move) else {
            board.show(game.position)
            return
        }
        play(move)
    }

    func undo() {
        guard !isAnimating, game.undo() else { return }
        clearSelection()
        board.show(game.position)
        updateMarks()
    }

    func newGame() {
        guard !isAnimating, let fresh = try? Game() else { return }
        game = fresh
        clearSelection()
        board.show(game.position)
        updateMarks()
    }

    func flip() {
        let side = board.camera.facingColor.opposite
        board.camera.face(side)
        board.orientNotation(towards: side)
    }

    /// Promotions become queens until the promotion picker arrives.
    private func move(from: Square, to: Square, in position: Position) -> Move {
        .move(from: from, to: to, promotion: position.needsPromotion(from: from, to: to) ? .queen : nil)
    }

    private func play(_ move: Move) {
        guard (try? game.position.applying(move)) != nil else { return }
        clearSelection()
        isAnimating = true
        Task {
            await board.animate(move)
            try? game.play(move)
            isAnimating = false
            updateMarks()
        }
    }

    private func clearSelection() {
        board.selectedSquare = nil
        board.targetSquares = []
    }

    private func updateMarks() {
        let position = game.position
        board.lastMove = game.lastMove
        board.checkSquare = position.isCheck ? position.kingSquare(of: position.sideToMove) : nil
        updateStatus()
    }

    private func updateStatus() {
        let position = game.position
        let side = position.sideToMove == .white ? "White" : "Black"
        switch game.outcome {
        case let .checkmate(winner):
            status = "Checkmate: \(winner == .white ? "White" : "Black") wins"
        case .stalemate:
            status = "Stalemate"
        case .insufficientMaterial:
            status = "Draw: insufficient material"
        case .fiftyMoveRule:
            status = "Draw: fifty-move rule"
        case .threefoldRepetition:
            status = "Draw: threefold repetition"
        case nil:
            status = position.isCheck ? "\(side) to move: check" : "\(side) to move"
        }
    }
}

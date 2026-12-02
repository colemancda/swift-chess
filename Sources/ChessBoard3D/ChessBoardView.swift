#if canImport(SceneKit)
import ChessCore
import SceneKit
import SwiftUI

/// What the board view reports to whoever runs the game.
@MainActor
public struct BoardInteraction {
    /// A square was clicked or tapped, with or without a piece on it.
    public var squareClicked: (Square) -> Void
    /// A piece was dragged from one square and dropped on another. If no move follows, call
    /// `ChessBoardScene.show(_:)` with the unchanged position to put the piece back.
    public var pieceDropped: (_ from: Square, _ to: Square) -> Void
    /// Crazyhouse: a held piece on the shelf was clicked or tapped.
    public var inHandClicked: (Piece) -> Void
    /// Crazyhouse: a held piece was dragged onto a square.
    public var inHandDropped: (Piece, Square) -> Void

    public init(
        squareClicked: @escaping (Square) -> Void = { _ in },
        pieceDropped: @escaping (_ from: Square, _ to: Square) -> Void = { _, _ in },
        inHandClicked: @escaping (Piece) -> Void = { _ in },
        inHandDropped: @escaping (Piece, Square) -> Void = { _, _ in }
    ) {
        self.squareClicked = squareClicked
        self.pieceDropped = pieceDropped
        self.inHandClicked = inHandClicked
        self.inHandDropped = inHandDropped
    }
}

/// The board in a SwiftUI layout.
///
/// On the Mac: click a square or piece to report it; drag a piece to move it; drag anywhere off
/// the pieces, or with the right mouse button, to turn the board; scroll or pinch to zoom.
///
/// On iOS: tap a square or piece to report it; drag a piece with one finger to move it; drag
/// off the pieces or with two fingers to turn the board; pinch to zoom; double-tap off the
/// board to put the camera back.
public struct ChessBoardView {

    public let board: ChessBoardScene
    public var interaction: BoardInteraction

    public init(board: ChessBoardScene, interaction: BoardInteraction) {
        self.board = board
        self.interaction = interaction
    }

    @MainActor private func makeView() -> BoardSceneView {
        let view = BoardSceneView(board: board)
        view.interaction = interaction
        return view
    }
}

#if canImport(AppKit)
extension ChessBoardView: NSViewRepresentable {

    public func makeNSView(context: Context) -> BoardSceneView {
        makeView()
    }

    public func updateNSView(_ view: BoardSceneView, context: Context) {
        view.interaction = interaction
    }
}
#elseif canImport(UIKit)
extension ChessBoardView: UIViewRepresentable {

    public func makeUIView(context: Context) -> BoardSceneView {
        makeView()
    }

    public func updateUIView(_ view: BoardSceneView, context: Context) {
        view.interaction = interaction
    }
}
#endif
#endif

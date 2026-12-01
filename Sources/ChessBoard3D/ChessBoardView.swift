#if canImport(SceneKit) && canImport(AppKit)
import AppKit
import ChessCore
import SceneKit
import SwiftUI

/// What the board view reports to whoever runs the game.
@MainActor
public struct BoardInteraction {
    /// A square was clicked, with or without a piece on it.
    public var squareClicked: (Square) -> Void
    /// A piece was dragged from one square and dropped on another. If no move follows, call
    /// `ChessBoardScene.show(_:)` with the unchanged position to put the piece back.
    public var pieceDropped: (_ from: Square, _ to: Square) -> Void
    /// Crazyhouse: a held piece on the shelf was clicked.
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
/// Click a square or piece to report it; drag a piece to move it; drag anywhere off the pieces,
/// or with the right mouse button, to turn the board; scroll or pinch to zoom.
public struct ChessBoardView: NSViewRepresentable {

    public let board: ChessBoardScene
    public var interaction: BoardInteraction

    public init(board: ChessBoardScene, interaction: BoardInteraction) {
        self.board = board
        self.interaction = interaction
    }

    public func makeNSView(context: Context) -> BoardSceneView {
        let view = BoardSceneView(board: board)
        view.interaction = interaction
        return view
    }

    public func updateNSView(_ view: BoardSceneView, context: Context) {
        view.interaction = interaction
    }
}

/// The SceneKit view behind `ChessBoardView`, handling the mouse and trackpad.
public final class BoardSceneView: SCNView {

    public let board: ChessBoardScene
    var interaction = BoardInteraction()

    private enum Gesture {
        case pending(Square, piece: Bool, start: CGPoint)
        case dragging(Square, node: SCNNode)
        case pendingInHand(Piece, start: CGPoint)
        case draggingInHand(Piece, node: SCNNode)
        case orbiting(last: CGPoint)
    }

    private var gesture: Gesture?

    /// VoiceOver elements for the 64 squares, made once; their labels and frames are live.
    lazy var accessibleSquares: [SquareAccessibilityElement] = Square.all.map {
        SquareAccessibilityElement(square: $0, view: self)
    }

    /// VoiceOver elements for the Crazyhouse pieces that can be held.
    lazy var accessibleHand: [InHandAccessibilityElement] = PieceColor.allCases.flatMap { color in
        HandShelf.order.map { InHandAccessibilityElement(piece: Piece(color, $0), view: self) }
    }

    /// How far the pointer must move before a press on a piece becomes a drag.
    private let dragThreshold: CGFloat = 4

    /// How high a dragged piece floats above the board.
    private let liftHeight: Float = 4

    public init(board: ChessBoardScene) {
        self.board = board
        super.init(frame: .zero, options: nil)
        scene = board.scene
        pointOfView = board.camera.node
        antialiasingMode = .multisampling4X
        backgroundColor = NSColor(calibratedWhite: 0.12, alpha: 1)
        allowsCameraControl = false
        rendersContinuously = false
        isPlaying = true
    }

    required init?(coder: NSCoder) {
        nil
    }

    // MARK: Mouse

    public override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        switch board.hit(at: point, in: self) {
        case let .square(square):
            gesture = .pending(square, piece: board.pieceNode(at: square) != nil, start: point)
        case let .inHand(piece):
            gesture = .pendingInHand(piece, start: point)
        case .frame, nil:
            gesture = .orbiting(last: point)
        }
    }

    public override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        switch gesture {
        case let .pending(square, true, start) where distance(start, point) > dragThreshold:
            guard let node = board.pieceNode(at: square) else { return }
            gesture = .dragging(square, node: node)
            follow(node, to: point)
        case let .pending(_, false, start) where distance(start, point) > dragThreshold:
            gesture = .orbiting(last: start)
            orbit(to: point)
        case let .dragging(_, node):
            follow(node, to: point)
        case let .pendingInHand(piece, start) where distance(start, point) > dragThreshold:
            guard let node = board.handNode(for: piece) else { return }
            gesture = .draggingInHand(piece, node: node)
            follow(node, to: point)
        case let .draggingInHand(_, node):
            follow(node, to: point)
        case .orbiting:
            orbit(to: point)
        default:
            break
        }
    }

    public override func mouseUp(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        defer { gesture = nil }
        switch gesture {
        case let .pending(square, _, _):
            interaction.squareClicked(square)
        case let .dragging(from, _):
            if let target = board.boardPoint(at: point, in: self).flatMap(BoardLayout.square(at:)), target != from {
                interaction.pieceDropped(from, target)
            } else {
                board.show(board.position)
            }
        case let .pendingInHand(piece, _):
            interaction.inHandClicked(piece)
        case let .draggingInHand(piece, _):
            // The shelf is redrawn either way: by the move, or here if nothing is dropped.
            board.show(board.position)
            if let target = board.boardPoint(at: point, in: self).flatMap(BoardLayout.square(at:)) {
                interaction.inHandDropped(piece, target)
            }
        default:
            break
        }
    }

    public override func rightMouseDown(with event: NSEvent) {
        gesture = .orbiting(last: convert(event.locationInWindow, from: nil))
    }

    public override func rightMouseDragged(with event: NSEvent) {
        orbit(to: convert(event.locationInWindow, from: nil))
    }

    public override func rightMouseUp(with event: NSEvent) {
        gesture = nil
    }

    public override func scrollWheel(with event: NSEvent) {
        let delta = Float(event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 8)
        board.camera.zoom(by: 1 - delta / 400)
    }

    public override func magnify(with event: NSEvent) {
        board.camera.zoom(by: 1 - Float(event.magnification))
    }

    private func follow(_ node: SCNNode, to point: CGPoint) {
        guard let world = board.boardPoint(at: point, in: self) else { return }
        node.position = SCNVector3(world.x, liftHeight, world.z)
    }

    private func orbit(to point: CGPoint) {
        guard case let .orbiting(last) = gesture else { return }
        board.camera.orbit(azimuth: Float(point.x - last.x) * 0.4, elevation: Float(last.y - point.y) * 0.3)
        board.orientNotation(towards: board.camera.facingColor)
        gesture = .orbiting(last: point)
    }

    private func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        hypot(a.x - b.x, a.y - b.y)
    }
}
#endif

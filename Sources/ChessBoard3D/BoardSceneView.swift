#if canImport(SceneKit)
import ChessCore
import SceneKit

/// The SceneKit view behind `ChessBoardView`.
///
/// The input is the same on both platforms once reduced to a pointer going down, moving and
/// coming up: a press on a piece becomes a drag once it moves a few points, a press anywhere
/// else turns the board, and a press that doesn't move is a click. The Mac feeds it mouse events
/// (`BoardSceneView+AppKit.swift`) and iOS gesture recognizers (`BoardSceneView+UIKit.swift`).
public final class BoardSceneView: SCNView {

    public let board: ChessBoardScene
    var interaction = BoardInteraction()

    enum Gesture {
        case pending(Square, piece: Bool, start: CGPoint)
        case dragging(Square, node: SCNNode)
        case pendingInHand(Piece, start: CGPoint)
        case draggingInHand(Piece, node: SCNNode)
        case orbiting(last: CGPoint)
    }

    var gesture: Gesture?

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
        backgroundColor = .sRGB(white: 0.12)
        allowsCameraControl = false
        rendersContinuously = false
        isPlaying = true
        setUpInput()
    }

    required init?(coder: NSCoder) {
        nil
    }

    /// Widens the camera's view when the view is narrow, so the whole board stays in sight.
    func fitCamera() {
        guard bounds.width > 0, bounds.height > 0 else { return }
        board.camera.fit(aspectRatio: Float(bounds.width / bounds.height))
    }

    // MARK: Pointer

    /// The pointer went down at a point in the view.
    func pointerDown(at point: CGPoint) {
        switch board.hit(at: point, in: self) {
        case let .square(square):
            gesture = .pending(square, piece: board.pieceNode(at: square) != nil, start: point)
        case let .inHand(piece):
            gesture = .pendingInHand(piece, start: point)
        case .frame, nil:
            gesture = .orbiting(last: point)
        }
    }

    /// The pointer moved while down.
    func pointerMoved(to point: CGPoint) {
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

    /// The pointer came up: a click if it hardly moved, else the end of a drag.
    func pointerUp(at point: CGPoint) {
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

    /// The system took the pointer away, as iOS does for an incoming call: nothing is reported
    /// and a dragged piece goes back.
    func pointerCancelled() {
        if case .dragging = gesture {
            board.show(board.position)
        } else if case .draggingInHand = gesture {
            board.show(board.position)
        }
        gesture = nil
    }

    /// Turns the board by how far the pointer moved since the last point.
    func orbit(to point: CGPoint) {
        guard case let .orbiting(last) = gesture else { return }
        // Positive when the pointer moves up the screen, whichever way the view's y points.
        let rise = viewYPointsUp ? point.y - last.y : last.y - point.y
        board.camera.orbit(azimuth: Float(point.x - last.x) * 0.4, elevation: -Float(rise) * 0.3)
        board.orientNotation(towards: board.camera.facingColor)
        gesture = .orbiting(last: point)
    }

    private func follow(_ node: SCNNode, to point: CGPoint) {
        guard let world = board.boardPoint(at: point, in: self) else { return }
        node.position = SCNVector3(world.x, liftHeight, world.z)
    }

    private func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        hypot(a.x - b.x, a.y - b.y)
    }
}
#endif

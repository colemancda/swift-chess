#if canImport(SceneKit)
import ChessCore
import SceneKit

/// What a point in the view lands on.
public enum BoardHit: Hashable, Sendable {
    /// A square, either directly or through the piece standing on it.
    case square(Square)
    /// The board's frame, outside the squares.
    case frame
    /// Crazyhouse: a piece held in hand, on the shelf beside the board.
    case inHand(Piece)
}

extension ChessBoardScene {

    /// What lies under a point in `view`: a piece (reported as its square), a square, the frame,
    /// or nothing.
    ///
    /// Pieces are hit-tested against their meshes, since a tall piece can stand in front of
    /// another square. The board is the plane y = 0, so a square is found by intersecting the
    /// ray with that plane, which is exact and doesn't depend on how the board mesh is built.
    public func hit(at point: CGPoint, in view: SCNView) -> BoardHit? {
        let results = view.hitTest(point, options: [
            .categoryBitMask: Category.piece,
            .searchMode: SCNHitTestSearchMode.closest.rawValue,
            .ignoreHiddenNodes: true,
        ])
        if let result = results.first {
            if let square = square(of: result.node) {
                return .square(square)
            }
            if let piece = pieceInHand(of: result.node) {
                return .inHand(piece)
            }
        }
        guard let world = boardPoint(at: point, in: view) else { return nil }
        if let square = BoardLayout.square(at: world) {
            return .square(square)
        }
        let edge = BoardLayout.boardRadius + BoardLayout.borderWidth
        return abs(world.x) <= edge && abs(world.z) <= edge ? .frame : nil
    }

    /// Where the ray through a point in `view` meets the horizontal plane at `height`, for
    /// dragging a piece. `nil` if the ray runs parallel to the plane or away from it.
    public func boardPoint(at point: CGPoint, in view: SCNView, height: Float = 0) -> SIMD3<Float>? {
        let near = SIMD3<Float>(view.unprojectPoint(SCNVector3(SceneFloat(point.x), SceneFloat(point.y), 0)))
        let far = SIMD3<Float>(view.unprojectPoint(SCNVector3(SceneFloat(point.x), SceneFloat(point.y), 1)))
        let direction = far - near
        guard abs(direction.y) > .ulpOfOne else { return nil }
        let t = (height - near.y) / direction.y
        guard t >= 0 else { return nil }
        return near + direction * t
    }
}
#endif

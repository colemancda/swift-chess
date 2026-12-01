import ChessCore

/// What the game controller needs from a board on screen. The 3D board implements it in the app;
/// tests use a stand-in.
@MainActor
public protocol GameDisplay: AnyObject {
    /// Shows a position at once, putting back any piece that was dragged away.
    func showPosition(_ position: Position)
    /// Animates a legal move from the position shown, and returns when it has finished.
    func animateMove(_ move: Move) async
    /// The selected piece's square.
    var selectedSquare: Square? { get set }
    /// Crazyhouse: the piece selected in its side's hand, to drop.
    var selectedInHand: Piece? { get set }
    /// Where the selected piece can move or be dropped.
    var targetSquares: Set<Square> { get set }
    /// The last move, to mark on the board.
    var lastMove: Move? { get set }
    /// A suggested move, to mark on the board.
    var hintMove: Move? { get set }
    /// The square of a king in check.
    var checkSquare: Square? { get set }
}

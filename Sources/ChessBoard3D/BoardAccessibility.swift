#if canImport(SceneKit)
import ChessCore
import SceneKit
#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

// VoiceOver for the 3D board, as Chess gives it (MBCBoardMTLViewAccessibility.mm): every square
// is an element that names its piece, sits where the square appears on screen, and can be
// pressed to select a piece or move to the square. In Crazyhouse the held pieces are elements too.
// The words and frames are worked out here for both platforms; only the element classes differ.

extension PieceKind {
    /// The piece's name, for speech.
    public var spokenName: String {
        switch self {
        case .king: "king"
        case .queen: "queen"
        case .bishop: "bishop"
        case .knight: "knight"
        case .rook: "rook"
        case .pawn: "pawn"
        }
    }
}

extension Piece {
    /// "white knight", for speech.
    public var spokenName: String {
        "\(color == .white ? "white" : "black") \(kind.spokenName)"
    }
}

extension Position {

    /// A legal move in words, for VoiceOver: "White knight from g1 to f3",
    /// "Black pawn takes white knight on f3, check", "White castles kingside",
    /// "Black drops a knight on e4".
    public func spokenDescription(of move: Move) -> String {
        let side = sideToMove == .white ? "White" : "Black"
        var text: String
        switch move {
        case let .drop(kind, at):
            text = "\(side) drops a \(kind.spokenName) on \(at.name)"
        case let .move(from, to, promotion):
            guard let piece = self[from] else { return move.coordinate }
            if piece.kind == .king, abs(to.file - from.file) == 2 {
                text = "\(side) castles \(to.file == 6 ? "kingside" : "queenside")"
            } else if isCapture(move) {
                let victim = self[to] ?? Piece(sideToMove.opposite, .pawn)
                text = "\(side) \(piece.kind.spokenName) takes \(victim.spokenName) on \(to.name)"
            } else {
                text = "\(side) \(piece.kind.spokenName) from \(from.name) to \(to.name)"
            }
            if let promotion {
                text += ", promotes to \(promotion.spokenName)"
            }
        }
        if let next = try? applying(move), next.isCheck {
            text += next.legalMoves().isEmpty ? ", checkmate" : ", check"
        }
        return text
    }
}

extension BoardSceneView {

    /// What VoiceOver says for a square: its name, its piece, and how the board marks it.
    func spokenLabel(for square: Square) -> String {
        var parts = [square.name, board.position[square]?.spokenName ?? "empty"]
        if board.selectedSquare == square {
            parts.append("selected")
        } else if board.targetSquares.contains(square) {
            parts.append(board.position[square] == nil ? "can move here" : "can capture")
        }
        if board.checkSquare == square {
            parts.append("in check")
        }
        return parts.joined(separator: ", ")
    }

    /// What VoiceOver says for a held piece: its name, how many, and whether it's picked.
    func spokenLabel(forHeld piece: Piece) -> String {
        let count = board.position.countInHand(piece)
        let selected = board.selectedInHand == piece ? ", selected" : ""
        return "\(piece.spokenName) in hand, \(count)\(selected)"
    }

    /// The squares from White's back rank forward when viewed from White, or the reverse from
    /// Black, so VoiceOver reads the board in the order the viewer sees it; then any held pieces.
    var orderedAccessibilityElements: [AnyObject] {
        let squares = accessibleSquares
        let ordered = board.camera.facingColor == .white
            ? squares.sorted { ($0.square.rank, -$0.square.file) > ($1.square.rank, -$1.square.file) }
            : squares.sorted { ($0.square.rank, -$0.square.file) < ($1.square.rank, -$1.square.file) }
        let held: [AnyObject] = board.position.variant == .crazyhouse
            ? accessibleHand.filter { board.position.countInHand($0.piece) > 0 }
            : []
        return ordered + held
    }

    /// The bounding rectangle, in view coordinates, of a square's projection.
    func screenRect(of square: Square) -> CGRect {
        let half = BoardLayout.squareSize / 2
        let center = BoardLayout.center(of: square)
        let corners = [(-half, -half), (half, -half), (half, half), (-half, half)].map { dx, dz in
            projectPoint(SCNVector3(center + SIMD3(dx, 0, dz)))
        }
        return bounds(of: corners)
    }

    /// The bounding rectangle, in view coordinates, of a small area around a point on the board.
    func screenRect(around point: SIMD3<Float>, radius: Float) -> CGRect {
        let corners = [(-radius, -radius), (radius, -radius), (radius, radius), (-radius, radius)].map { dx, dz in
            projectPoint(SCNVector3(point + SIMD3(dx, 0, dz)))
        }
        return bounds(of: corners)
    }

    private func bounds(of points: [SCNVector3]) -> CGRect {
        let xs = points.map { CGFloat($0.x) }
        let ys = points.map { CGFloat($0.y) }
        guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else { return .zero }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}

#if canImport(AppKit)

/// One square of the board for VoiceOver.
final class SquareAccessibilityElement: NSAccessibilityElement {

    let square: Square
    private weak var view: BoardSceneView?

    init(square: Square, view: BoardSceneView) {
        self.square = square
        self.view = view
        super.init()
        setAccessibilityParent(view)
        setAccessibilityRole(.button)
    }

    override func accessibilityLabel() -> String? {
        let square = square, view = view
        return MainActor.assumeIsolated {
            view?.spokenLabel(for: square) ?? square.name
        }
    }

    override func accessibilityFrameInParentSpace() -> NSRect {
        let square = square, view = view
        return MainActor.assumeIsolated {
            view?.screenRect(of: square) ?? .zero
        }
    }

    override func accessibilityPerformPress() -> Bool {
        let square = square, view = view
        MainActor.assumeIsolated {
            view?.interaction.squareClicked(square)
        }
        return true
    }
}

/// A Crazyhouse piece held in hand, for VoiceOver.
final class InHandAccessibilityElement: NSAccessibilityElement {

    let piece: Piece
    private weak var view: BoardSceneView?

    init(piece: Piece, view: BoardSceneView) {
        self.piece = piece
        self.view = view
        super.init()
        setAccessibilityParent(view)
        setAccessibilityRole(.button)
    }

    override func accessibilityLabel() -> String? {
        let piece = piece, view = view
        return MainActor.assumeIsolated {
            view?.spokenLabel(forHeld: piece)
        }
    }

    override func accessibilityFrameInParentSpace() -> NSRect {
        let piece = piece, view = view
        return MainActor.assumeIsolated {
            view?.screenRect(around: HandShelf.position(of: piece), radius: 4) ?? .zero
        }
    }

    override func accessibilityPerformPress() -> Bool {
        let piece = piece, view = view
        MainActor.assumeIsolated {
            view?.interaction.inHandClicked(piece)
        }
        return true
    }
}

extension BoardSceneView {

    public override func isAccessibilityElement() -> Bool {
        false
    }

    public override func accessibilityRole() -> NSAccessibility.Role? {
        .group
    }

    public override func accessibilityLabel() -> String? {
        "Chess board"
    }

    public override func accessibilityChildren() -> [Any]? {
        orderedAccessibilityElements
    }
}

#elseif canImport(UIKit)

/// One square of the board for VoiceOver. The view is its container, so its frame is in the
/// view's coordinates and follows the camera.
final class SquareAccessibilityElement: UIAccessibilityElement {

    let square: Square
    private weak var view: BoardSceneView?

    init(square: Square, view: BoardSceneView) {
        self.square = square
        self.view = view
        super.init(accessibilityContainer: view)
        accessibilityTraits = .button
    }

    override var accessibilityLabel: String? {
        get { view?.spokenLabel(for: square) ?? square.name }
        set {}
    }

    override var accessibilityFrameInContainerSpace: CGRect {
        get { view?.screenRect(of: square) ?? .zero }
        set {}
    }

    override func accessibilityActivate() -> Bool {
        view?.interaction.squareClicked(square)
        return true
    }
}

/// A Crazyhouse piece held in hand, for VoiceOver.
final class InHandAccessibilityElement: UIAccessibilityElement {

    let piece: Piece
    private weak var view: BoardSceneView?

    init(piece: Piece, view: BoardSceneView) {
        self.piece = piece
        self.view = view
        super.init(accessibilityContainer: view)
        accessibilityTraits = .button
    }

    override var accessibilityLabel: String? {
        get { view?.spokenLabel(forHeld: piece) }
        set {}
    }

    override var accessibilityFrameInContainerSpace: CGRect {
        get { view?.screenRect(around: HandShelf.position(of: piece), radius: 4) ?? .zero }
        set {}
    }

    override func accessibilityActivate() -> Bool {
        view?.interaction.inHandClicked(piece)
        return true
    }
}

extension BoardSceneView {

    public override var isAccessibilityElement: Bool {
        get { false }
        set {}
    }

    public override var accessibilityLabel: String? {
        get { "Chess board" }
        set {}
    }

    public override var accessibilityContainerType: UIAccessibilityContainerType {
        get { .semanticGroup }
        set {}
    }

    public override var accessibilityElements: [Any]? {
        get { orderedAccessibilityElements }
        set {}
    }
}
#endif
#endif

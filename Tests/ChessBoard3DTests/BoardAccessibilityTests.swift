#if canImport(SceneKit) && canImport(AppKit)
import AppKit
import ChessCore
import SceneKit
import Testing
@testable import ChessBoard3D

@MainActor
struct BoardAccessibilityTests {

    private func view(_ position: Position = .standard) throws -> BoardSceneView {
        let view = BoardSceneView(board: try ChessBoardScene(position: position))
        view.frame = CGRect(x: 0, y: 0, width: 800, height: 600)
        return view
    }

    private func squares(_ view: BoardSceneView) -> [SquareAccessibilityElement] {
        (view.accessibilityChildren() ?? []).compactMap { $0 as? SquareAccessibilityElement }
    }

    private func element(_ name: String, in view: BoardSceneView) -> SquareAccessibilityElement {
        squares(view).first { $0.square == Square(name) }!
    }

    @Test func everySquareIsAnElementInReadingOrder() throws {
        let view = try view()
        let elements = squares(view)
        #expect(elements.count == 64)
        #expect(elements.first?.square == Square("a8"))
        #expect(elements.last?.square == Square("h1"))
        #expect(view.accessibilityLabel() == "Chess board")
        #expect(!view.isAccessibilityElement())

        view.board.camera.face(.black, duration: 0)
        let fromBlack = squares(view)
        #expect(fromBlack.first?.square == Square("h1"))
        #expect(fromBlack.last?.square == Square("a8"))
    }

    @Test func labelsNameThePieceAndItsState() throws {
        let view = try view()
        #expect(element("e2", in: view).accessibilityLabel() == "e2, white pawn")
        #expect(element("e4", in: view).accessibilityLabel() == "e4, empty")
        #expect(element("d8", in: view).accessibilityLabel() == "d8, black queen")
        view.board.selectedSquare = Square("e2")
        view.board.targetSquares = [Square("e3")!, Square("e4")!]
        #expect(element("e2", in: view).accessibilityLabel() == "e2, white pawn, selected")
        #expect(element("e4", in: view).accessibilityLabel() == "e4, empty, can move here")
    }

    @Test func pressingASquareClicksIt() throws {
        let view = try view()
        var clicked = [Square]()
        view.interaction = BoardInteraction(squareClicked: { clicked.append($0) })
        #expect(element("g1", in: view).accessibilityPerformPress())
        #expect(clicked == [Square("g1")!])
    }

    @Test func framesCoverTheSquaresOnScreen() throws {
        let view = try view()
        for name in ["a1", "e4", "h8"] {
            let frame = element(name, in: view).accessibilityFrameInParentSpace()
            let center = view.projectPoint(SCNVector3(BoardLayout.center(of: Square(name)!)))
            #expect(frame.width > 10 && frame.height > 5, "\(name)")
            #expect(frame.contains(CGPoint(x: center.x, y: center.y)), "\(name)")
        }
        let near = element("e1", in: view).accessibilityFrameInParentSpace()
        let far = element("e8", in: view).accessibilityFrameInParentSpace()
        #expect(near.width > far.width, "nearer squares look bigger")
    }

    @Test func heldPiecesAreElementsInCrazyhouse() throws {
        let position = try Position(fen: "rnbqkb1r/ppp1pppp/5n2/3P4/8/8/PPPP1PPP/RNBQKBNR[PPp] w KQkq - 0 4", variant: .crazyhouse)
        let view = try view(position)
        var pressed = [Piece]()
        view.interaction = BoardInteraction(inHandClicked: { pressed.append($0) })
        let held = (view.accessibilityChildren() ?? []).compactMap { $0 as? InHandAccessibilityElement }
        #expect(held.map(\.piece) == [Piece(.white, .pawn), Piece(.black, .pawn)])
        #expect(held.first?.accessibilityLabel() == "white pawn in hand, 2")
        #expect(held.first?.accessibilityPerformPress() == true)
        #expect(pressed == [Piece(.white, .pawn)])
        #expect(held.first.map { $0.accessibilityFrameInParentSpace().width > 0 } == true)
    }

    @Test func spokenMoves() throws {
        let start = Position.standard
        #expect(start.spokenDescription(of: Move(coordinate: "g1f3")!) == "White knight from g1 to f3")
        let capture = try Position(fen: "rnbqkbnr/ppp1pppp/8/3p4/4P3/8/PPPP1PPP/RNBQKBNR w KQkq d6 0 2")
        #expect(capture.spokenDescription(of: Move(coordinate: "e4d5")!) == "White pawn takes black pawn on d5")
        let castle = try Position(fen: "r3k2r/8/8/8/8/8/8/R3K2R b KQkq - 0 1")
        #expect(castle.spokenDescription(of: Move(coordinate: "e8c8")!) == "Black castles queenside")
        let promotion = try Position(fen: "8/4P3/8/8/8/8/k7/4K3 w - - 0 1")
        #expect(promotion.spokenDescription(of: Move(coordinate: "e7e8q")!) == "White pawn from e7 to e8, promotes to queen")
        let mate = try Position(fen: "6k1/5ppp/8/8/8/8/8/R5K1 w - - 0 1")
        #expect(mate.spokenDescription(of: Move(coordinate: "a1a8")!) == "White rook from a1 to a8, checkmate")
        let drop = try Position(fen: "4k3/8/8/8/8/8/8/4K3[N] w - - 0 1", variant: .crazyhouse)
        #expect(drop.spokenDescription(of: .drop(.knight, at: Square("f6")!)) == "White drops a knight on f6, check")
    }
}
#endif

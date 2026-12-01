#if canImport(SceneKit) && canImport(AppKit)
import AppKit
import ChessCore
import SceneKit
import Testing
@testable import ChessBoard3D

/// Drives the board view with synthetic mouse events in an offscreen window.
@MainActor
struct BoardSceneViewTests {

    @MainActor
    private struct Harness {
        let board: ChessBoardScene
        let view: BoardSceneView
        let window: NSWindow

        init() throws {
            board = try ChessBoardScene()
            view = BoardSceneView(board: board)
            window = NSWindow(
                contentRect: CGRect(x: 0, y: 0, width: 800, height: 600),
                styleMask: .borderless,
                backing: .buffered,
                defer: false
            )
            window.contentView = view
            view.frame = CGRect(x: 0, y: 0, width: 800, height: 600)
        }

        /// The view point above a square's center, raised a little so it lands on a piece's body.
        func point(over square: Square, height: Float = 2) -> CGPoint {
            let projected = view.projectPoint(SCNVector3(BoardLayout.center(of: square) + SIMD3(0, height, 0)))
            return CGPoint(x: projected.x, y: projected.y)
        }

        func send(_ type: NSEvent.EventType, at point: CGPoint) {
            let event = NSEvent.mouseEvent(
                with: type,
                location: view.convert(point, to: nil),
                modifierFlags: [],
                timestamp: 0,
                windowNumber: window.windowNumber,
                context: nil,
                eventNumber: 0,
                clickCount: 1,
                pressure: 1
            )!
            switch type {
            case .leftMouseDown: view.mouseDown(with: event)
            case .leftMouseDragged: view.mouseDragged(with: event)
            case .leftMouseUp: view.mouseUp(with: event)
            default: break
            }
        }
    }

    @Test func clickReportsTheSquare() throws {
        let harness = try Harness()
        var clicked = [Square]()
        harness.view.interaction = BoardInteraction(squareClicked: { clicked.append($0) })
        let e2 = harness.point(over: Square("e2")!)
        harness.send(.leftMouseDown, at: e2)
        harness.send(.leftMouseUp, at: e2)
        let e4 = harness.point(over: Square("e4")!, height: 0)
        harness.send(.leftMouseDown, at: e4)
        harness.send(.leftMouseUp, at: e4)
        #expect(clicked == [Square("e2")!, Square("e4")!])
    }

    @Test func dragReportsTheDropAndLiftsThePiece() throws {
        let harness = try Harness()
        var drops = [String]()
        harness.view.interaction = BoardInteraction(pieceDropped: { drops.append($0.name + $1.name) })
        let knight = try #require(harness.board.pieceNode(at: Square("g1")!))
        let start = harness.point(over: Square("g1")!)
        let middle = harness.point(over: Square("g2")!, height: 0)
        let end = harness.point(over: Square("f3")!, height: 0)
        harness.send(.leftMouseDown, at: start)
        harness.send(.leftMouseDragged, at: middle)
        #expect(knight.position.y > 0, "the dragged piece floats above the board")
        harness.send(.leftMouseDragged, at: end)
        harness.send(.leftMouseUp, at: end)
        #expect(drops == ["g1f3"])
    }

    @Test func dropOffTheBoardPutsThePieceBack() throws {
        let harness = try Harness()
        var drops = 0
        harness.view.interaction = BoardInteraction(pieceDropped: { _, _ in drops += 1 })
        let knight = try #require(harness.board.pieceNode(at: Square("g1")!))
        harness.send(.leftMouseDown, at: harness.point(over: Square("g1")!))
        harness.send(.leftMouseDragged, at: CGPoint(x: 790, y: 10))
        harness.send(.leftMouseUp, at: CGPoint(x: 790, y: 10))
        #expect(drops == 0)
        #expect(SIMD3<Float>(knight.position) == BoardLayout.center(of: Square("g1")!))
    }

    @Test func dragFromTheShelfReportsADrop() throws {
        let harness = try Harness()
        harness.board.show(try Position(fen: "rnbqkb1r/ppp1pppp/5n2/3P4/8/8/PPPP1PPP/RNBQKBNR[P] w KQkq - 0 4", variant: .crazyhouse))
        // Hit testing reads the presentation tree, which a running view updates every frame.
        SCNTransaction.flush()
        var drops = [String]()
        harness.view.interaction = BoardInteraction(inHandDropped: { drops.append("\($0)@\($1)") })
        let slot = HandShelf.position(of: Piece(.white, .pawn)) + SIMD3(0, 3, 0)
        let start = harness.view.projectPoint(SCNVector3(slot))
        let end = harness.point(over: Square("e5")!, height: 0)
        harness.send(.leftMouseDown, at: CGPoint(x: start.x, y: start.y))
        harness.send(.leftMouseDragged, at: end)
        harness.send(.leftMouseUp, at: end)
        #expect(drops == ["P@e5"])
    }

    @Test func draggingOffTheBoardTurnsTheCamera() throws {
        let harness = try Harness()
        let azimuth = harness.board.camera.azimuth
        harness.send(.leftMouseDown, at: CGPoint(x: 5, y: 595))
        harness.send(.leftMouseDragged, at: CGPoint(x: 205, y: 595))
        harness.send(.leftMouseUp, at: CGPoint(x: 205, y: 595))
        #expect(harness.board.camera.azimuth != azimuth)
    }
}
#endif

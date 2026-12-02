#if canImport(SceneKit)
import ChessCore
import SceneKit
import Testing
@testable import ChessBoard3D
#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

/// Drives the board view as a person would: with synthetic mouse events in an offscreen window
/// on the Mac, and through the gesture handlers on iOS, which take the points a recognizer
/// reports.
@MainActor
struct BoardSceneViewTests {

    @MainActor
    private struct Harness {
        let board: ChessBoardScene
        let view: BoardSceneView
        #if canImport(AppKit)
        let window: NSWindow
        #endif

        init(position: Position = .standard, size: CGSize = CGSize(width: 800, height: 600)) throws {
            board = try ChessBoardScene(position: position)
            view = BoardSceneView(board: board)
            #if canImport(AppKit)
            window = NSWindow(
                contentRect: CGRect(origin: .zero, size: size),
                styleMask: .borderless,
                backing: .buffered,
                defer: false
            )
            window.contentView = view
            #endif
            view.frame = CGRect(origin: .zero, size: size)
            #if canImport(UIKit) && !canImport(AppKit)
            view.layoutIfNeeded()
            #endif
            // Hit testing reads the presentation tree, which a running view updates every frame.
            SCNTransaction.flush()
        }

        /// The view point above a square's center, raised a little so it lands on a piece's body.
        func point(over square: Square, height: Float = 2) -> CGPoint {
            point(at: BoardLayout.center(of: square) + SIMD3(0, height, 0))
        }

        func point(at world: SIMD3<Float>) -> CGPoint {
            view.projectPoint(SCNVector3(world)).viewPoint
        }

        /// A press, moves through `path`, and a release at its end.
        func press(_ start: CGPoint, through path: [CGPoint] = []) {
            #if canImport(AppKit)
            send(.leftMouseDown, at: start)
            for point in path {
                send(.leftMouseDragged, at: point)
            }
            send(.leftMouseUp, at: path.last ?? start)
            #else
            guard let end = path.last else {
                view.tap(at: start)
                return
            }
            view.drag(.began, from: start, to: path[0])
            for point in path.dropFirst() {
                view.drag(.changed, from: start, to: point)
            }
            view.drag(.ended, from: start, to: end)
            #endif
        }

        #if canImport(AppKit)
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
        #endif
    }

    @Test func clickReportsTheSquare() throws {
        let harness = try Harness()
        var clicked = [Square]()
        harness.view.interaction = BoardInteraction(squareClicked: { clicked.append($0) })
        harness.press(harness.point(over: Square("e2")!))
        harness.press(harness.point(over: Square("e4")!, height: 0))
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
        #if canImport(AppKit)
        harness.send(.leftMouseDown, at: start)
        harness.send(.leftMouseDragged, at: middle)
        #else
        harness.view.drag(.began, from: start, to: middle)
        #endif
        #expect(knight.position.y > 0, "the dragged piece floats above the board")
        #if canImport(AppKit)
        harness.send(.leftMouseDragged, at: end)
        harness.send(.leftMouseUp, at: end)
        #else
        harness.view.drag(.changed, from: start, to: end)
        harness.view.drag(.ended, from: start, to: end)
        #endif
        #expect(drops == ["g1f3"])
    }

    @Test func dropOffTheBoardPutsThePieceBack() throws {
        let harness = try Harness()
        var drops = 0
        harness.view.interaction = BoardInteraction(pieceDropped: { _, _ in drops += 1 })
        let knight = try #require(harness.board.pieceNode(at: Square("g1")!))
        let corner = viewYPointsUp ? CGPoint(x: 790, y: 590) : CGPoint(x: 790, y: 10)
        harness.press(harness.point(over: Square("g1")!), through: [corner])
        #expect(drops == 0)
        #expect(SIMD3<Float>(knight.position) == BoardLayout.center(of: Square("g1")!))
    }

    @Test func dragFromTheShelfReportsADrop() throws {
        let harness = try Harness(position: try Position(fen: "rnbqkb1r/ppp1pppp/5n2/3P4/8/8/PPPP1PPP/RNBQKBNR[P] w KQkq - 0 4", variant: .crazyhouse))
        var drops = [String]()
        harness.view.interaction = BoardInteraction(inHandDropped: { drops.append("\($0)@\($1)") })
        let slot = harness.point(at: HandShelf.position(of: Piece(.white, .pawn)) + SIMD3(0, 3, 0))
        harness.press(slot, through: [harness.point(over: Square("e5")!, height: 0)])
        #expect(drops == ["P@e5"])
    }

    @Test func tappingTheShelfPicksAHeldPiece() throws {
        let harness = try Harness(position: try Position(fen: "rnbqkb1r/ppp1pppp/5n2/3P4/8/8/PPPP1PPP/RNBQKBNR[P] w KQkq - 0 4", variant: .crazyhouse))
        var picked = [Piece]()
        harness.view.interaction = BoardInteraction(inHandClicked: { picked.append($0) })
        harness.press(harness.point(at: HandShelf.position(of: Piece(.white, .pawn)) + SIMD3(0, 3, 0)))
        #expect(picked == [Piece(.white, .pawn)])
    }

    @Test func draggingOffTheBoardTurnsTheCamera() throws {
        let harness = try Harness()
        let azimuth = harness.board.camera.azimuth
        let bottom: CGFloat = viewYPointsUp ? 5 : 595
        harness.press(CGPoint(x: 5, y: bottom), through: [CGPoint(x: 205, y: bottom)])
        #expect(harness.board.camera.azimuth != azimuth)
    }

    /// Dragging up the screen tilts the camera down toward the board's edge, on both platforms.
    @Test func draggingUpLowersTheCamera() throws {
        let harness = try Harness()
        let elevation = harness.board.camera.elevation
        let up: CGFloat = viewYPointsUp ? 60 : -60
        harness.press(CGPoint(x: 5, y: 300), through: [CGPoint(x: 5, y: 300 + up)])
        #expect(harness.board.camera.elevation < elevation)
    }

    #if canImport(UIKit) && !canImport(AppKit)
    @Test func twoFingersTurnAndPinchZooms() throws {
        let harness = try Harness()
        let camera = harness.board.camera
        let azimuth = camera.azimuth
        harness.view.turn(by: CGPoint(x: 100, y: 0))
        #expect(camera.azimuth != azimuth)
        #expect(harness.view.gesture == nil)
        let distance = camera.distance
        harness.view.pinch(by: 1.5)
        #expect(camera.distance < distance, "spreading the fingers zooms in")
    }

    @Test func doubleTapOffTheBoardResetsTheCamera() throws {
        let harness = try Harness()
        let camera = harness.board.camera
        camera.orbit(azimuth: 30, elevation: -20)
        camera.zoom(by: 1.4)
        harness.view.doubleTap(at: harness.point(over: Square("e4")!, height: 0))
        #expect(camera.elevation != CameraRig.defaultElevation, "a double tap on a square leaves the camera")
        harness.view.doubleTap(at: CGPoint(x: 5, y: 595))
        #expect(camera.elevation == camera.startingElevation)
        #expect(camera.distance == camera.startingDistance)
        #expect(camera.azimuth == CameraRig.azimuth(facing: .white))
    }

    @Test func cancelledDragPutsThePieceBack() throws {
        let harness = try Harness()
        var drops = 0
        harness.view.interaction = BoardInteraction(pieceDropped: { _, _ in drops += 1 })
        let knight = try #require(harness.board.pieceNode(at: Square("g1")!))
        let start = harness.point(over: Square("g1")!)
        harness.view.drag(.began, from: start, to: harness.point(over: Square("f3")!, height: 0))
        harness.view.drag(.cancelled, from: start, to: harness.point(over: Square("f3")!, height: 0))
        #expect(drops == 0)
        #expect(SIMD3<Float>(knight.position) == BoardLayout.center(of: Square("g1")!))
    }

    @Test func installsTheGestureRecognizers() throws {
        let harness = try Harness()
        // SceneKit adds recognizers of its own; count the board's.
        let recognizers = (harness.view.gestureRecognizers ?? []).filter { $0.delegate === harness.view }
        #expect(recognizers.count(where: { $0 is UITapGestureRecognizer }) == 2)
        #expect(recognizers.count(where: { $0 is UIPanGestureRecognizer }) == 2)
        #expect(recognizers.count(where: { $0 is UIPinchGestureRecognizer }) == 1)
    }
    #endif

    @Test func narrowViewWidensTheCamera() throws {
        let harness = try Harness(size: CGSize(width: 390, height: 844))
        #expect(harness.board.camera.node.camera?.projectionDirection == .horizontal)
        #expect(harness.board.camera.elevation == CameraRig.narrowElevation)
        // The whole frame, shelf side included, is on screen.
        for corner in [SIMD3<Float>(-50, 0, 50), SIMD3(50, 0, 50), SIMD3(-50, 0, -50), SIMD3(50, 0, -50)] {
            let point = harness.point(at: corner)
            #expect(harness.view.bounds.contains(point), "\(corner) at \(point) in \(harness.view.bounds)")
        }
    }
}
#endif

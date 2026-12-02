#if canImport(SceneKit)
import ChessCore
import Foundation
import SceneKit
import Testing
@testable import ChessBoard3D

@MainActor
struct BoardSceneTests {

    private func move(_ text: String) -> Move {
        Move(coordinate: text)!
    }

    private func pieces(in board: ChessBoardScene) -> [Square: Piece] {
        var result = [Square: Piece]()
        for square in Square.all {
            if let node = board.pieceNode(at: square) as? PieceNode {
                result[square] = node.piece
                #expect(SIMD3<Float>(node.position) == BoardLayout.center(of: square))
            }
        }
        return result
    }

    private func expected(_ position: Position) -> [Square: Piece] {
        Dictionary(uniqueKeysWithValues: position.pieces.map { ($0.square, $0.piece) })
    }

    @Test func showsTheStartingPosition() throws {
        let board = try ChessBoardScene()
        #expect(pieces(in: board) == expected(.standard))
    }

    @Test func animatesAMove() async throws {
        let board = try ChessBoardScene()
        await board.animate(move("g1f3"), duration: 0.05)
        let after = try Position.standard.applying(move("g1f3"))
        #expect(board.position == after)
        #expect(pieces(in: board) == expected(after))
    }

    @Test func castlingMovesTheRook() async throws {
        let start = try Position(fen: "r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1")
        let board = try ChessBoardScene(position: start)
        await board.animate(move("e1g1"), duration: 0.05)
        #expect((board.pieceNode(at: Square("f1")!) as? PieceNode)?.piece == Piece(.white, .rook))
        #expect(board.pieceNode(at: Square("h1")!) == nil)
        #expect(pieces(in: board) == expected(try start.applying(move("e1g1"))))
    }

    @Test func enPassantRemovesThePassedPawn() async throws {
        let start = try Position(fen: "4k3/8/8/3pP3/8/8/8/4K3 w - d6 0 1")
        let board = try ChessBoardScene(position: start)
        await board.animate(move("e5d6"), duration: 0.05)
        #expect(board.pieceNode(at: Square("d5")!) == nil)
        #expect(pieces(in: board) == expected(try start.applying(move("e5d6"))))
    }

    @Test func promotionShowsTheNewPiece() async throws {
        let start = try Position(fen: "4k3/1P6/8/8/8/8/8/4K3 w - - 0 1")
        let board = try ChessBoardScene(position: start)
        await board.animate(move("b7b8n"), duration: 0.05)
        #expect((board.pieceNode(at: Square("b8")!) as? PieceNode)?.piece == Piece(.white, .knight))
    }

    @Test func illegalMovesAreIgnored() async throws {
        let board = try ChessBoardScene()
        await board.animate(move("e2e5"), duration: 0.05)
        #expect(board.position == .standard)
    }

    // MARK: Crazyhouse

    private func crazyhouse() throws -> Position {
        try Position(fen: "rnbqkb1r/ppp1pppp/5n2/3P4/8/8/PPPP1PPP/RNBQKBNR[Pp] w KQkq - 0 4", variant: .crazyhouse)
    }

    @Test func shelfShowsPiecesInHand() throws {
        let board = try ChessBoardScene(position: crazyhouse())
        #expect(board.handNode(for: Piece(.white, .pawn)) != nil)
        #expect(board.handNode(for: Piece(.black, .pawn)) != nil)
        #expect(board.handNode(for: Piece(.white, .queen)) == nil)
        let normal = try ChessBoardScene()
        #expect(normal.handNode(for: Piece(.white, .pawn)) == nil)
    }

    @Test func dropsSlideInFromTheShelf() async throws {
        let board = try ChessBoardScene(position: crazyhouse())
        await board.animate(.drop(.pawn, at: Square("e5")!), duration: 0.05)
        #expect((board.pieceNode(at: Square("e5")!) as? PieceNode)?.piece == Piece(.white, .pawn))
        #expect(board.handNode(for: Piece(.white, .pawn)) == nil)
        #expect(board.handNode(for: Piece(.black, .pawn)) != nil)
    }

    @Test func picksPiecesInHand() throws {
        let board = try ChessBoardScene(position: crazyhouse())
        let view = view(for: board)
        let slot = HandShelf.position(of: Piece(.white, .pawn)) + SIMD3(0, 3, 0)
        let point = view.projectPoint(SCNVector3(slot))
        #expect(board.hit(at: point.viewPoint, in: view) == .inHand(Piece(.white, .pawn)))
        board.selectedInHand = Piece(.white, .pawn)
        board.selectedInHand = nil
    }

    @Test func showPutsDraggedPiecesBack() throws {
        let board = try ChessBoardScene()
        let knight = try #require(board.pieceNode(at: Square("g1")!))
        knight.position = SCNVector3(0, 5, 0)
        board.show(board.position)
        #expect(SIMD3<Float>(knight.position) == BoardLayout.center(of: Square("g1")!))
    }

    @Test func overlaysAndStylesUpdate() throws {
        let board = try ChessBoardScene()
        board.selectedSquare = Square("g1")
        board.targetSquares = [Square("f3")!, Square("h3")!]
        board.checkSquare = Square("e1")
        board.lastMove = move("e2e4")
        board.hintMove = move("g1f3")
        for style in BoardStyle.allCases {
            board.style = style
            board.pieceStyle = style
        }
        board.pieceStyle = .marble
        #expect(board.pieceNode(at: Square("e1")!)?.childNodes.first?.geometry?.firstMaterial?.name?.hasSuffix("Marble") == true)
        board.selectedSquare = nil
        board.targetSquares = []
        #expect(board.style == .metal)
    }

    @Test func cameraOrbitsWithinLimits() throws {
        let rig = CameraRig()
        #expect(rig.facingColor == .white)
        rig.orbit(azimuth: 0, elevation: 500)
        #expect(rig.elevation == CameraRig.elevationRange.upperBound)
        rig.orbit(azimuth: 0, elevation: -500)
        #expect(rig.elevation == CameraRig.elevationRange.lowerBound)
        rig.zoom(by: 100)
        #expect(rig.distance == CameraRig.distanceRange.upperBound)
        rig.face(.black, duration: 0)
        #expect(rig.facingColor == .black)
        rig.reset()
        #expect(rig.facingColor == .black)
        #expect(rig.elevation == CameraRig.defaultElevation && rig.distance == CameraRig.defaultDistance)
    }

    @Test func narrowViewsWidenTheCamera() throws {
        let rig = CameraRig()
        let camera = try #require(rig.node.camera)
        rig.fit(aspectRatio: 16 / 9)
        #expect(camera.projectionDirection == .vertical && camera.fieldOfView == 35)
        // An iPhone held upright shows the width a view of the narrowest ratio would.
        rig.fit(aspectRatio: 0.46)
        #expect(camera.projectionDirection == .horizontal)
        let shown = 2 * tan(Float(camera.fieldOfView) / 2 * .pi / 180)
        let expected = 2 * tan(CameraRig.fieldOfView / 2 * .pi / 180) * CameraRig.narrowestAspectRatio
        #expect(abs(shown - expected) < 0.001)
        #expect(rig.elevation == CameraRig.narrowElevation && rig.distance == CameraRig.narrowDistance)
        rig.reset()
        #expect(rig.elevation == CameraRig.narrowElevation)
        // A camera the person moved stays where it is when the view changes shape.
        rig.orbit(azimuth: 0, elevation: -20)
        rig.fit(aspectRatio: 16 / 9)
        #expect(rig.elevation == CameraRig.narrowElevation - 20)
        #expect(camera.projectionDirection == .vertical)
        rig.reset()
        #expect(rig.elevation == CameraRig.defaultElevation && rig.distance == CameraRig.defaultDistance)
    }

    // MARK: Picking

    private func view(for board: ChessBoardScene) -> SCNView {
        let view = SCNView(frame: CGRect(x: 0, y: 0, width: 800, height: 600))
        view.scene = board.scene
        view.pointOfView = board.camera.node
        return view
    }

    @Test func picksSquaresAndPieces() throws {
        let board = try ChessBoardScene(position: Position(fen: "4k3/8/8/8/8/8/8/4K3 w - - 0 1"))
        let view = view(for: board)
        for name in ["a1", "h1", "a8", "h8", "d4", "e5", "e1"] {
            let square = Square(name)!
            let point = view.projectPoint(SCNVector3(BoardLayout.center(of: square)))
            #expect(board.hit(at: point.viewPoint, in: view) == .square(square), "\(name)")
        }
        let frame = view.projectPoint(SCNVector3(45, 0, 0))
        #expect(board.hit(at: frame.viewPoint, in: view) == .frame)
        #expect(board.hit(at: CGPoint(x: 2, y: 598), in: view) == nil)
    }

    @Test func boardPointInvertsProjection() throws {
        let board = try ChessBoardScene()
        let view = view(for: board)
        let target = SIMD3<Float>(12, 0, -7)
        let projected = view.projectPoint(SCNVector3(target))
        let point = try #require(board.boardPoint(at: projected.viewPoint, in: view))
        #expect(abs(point.x - target.x) < 0.05 && abs(point.z - target.z) < 0.05)
    }
}
#endif

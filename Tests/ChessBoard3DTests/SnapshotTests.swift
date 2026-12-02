#if canImport(SceneKit)
import ChessCore
import Foundation
import ImageIO
import Metal
import SceneKit
import Testing
@testable import ChessBoard3D

/// Renders the board offscreen in each style. The images are written to
/// `$TMPDIR/ChessBoard3DSnapshots` for a person to look at; the test checks they aren't blank.
/// Skipped where there is no Metal device, as on some CI machines.
@MainActor
@Suite(.enabled(if: MTLCreateSystemDefaultDevice() != nil, "needs a Metal device"))
struct SnapshotTests {

    static let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ChessBoard3DSnapshots")

    @Test(arguments: BoardStyle.allCases)
    func rendersStartPosition(_ style: BoardStyle) throws {
        let board = try ChessBoardScene(style: style)
        let image = try render(board, name: "start-\(style.rawValue)")
        #expect(try isDetailed(image))
    }

    @Test func rendersOverlaysFromBlacksSide() async throws {
        var position = Position.standard
        for text in ["e2e4", "e7e5", "g1f3"] {
            try position.play(Move(coordinate: text)!)
        }
        let board = try ChessBoardScene(position: position)
        board.lastMove = Move(coordinate: "g1f3")
        board.hintMove = Move(coordinate: "b8c6")
        board.selectedSquare = Square("b8")
        board.targetSquares = [Square("a6")!, Square("c6")!]
        board.camera.face(.black, duration: 0)
        board.orientNotation(towards: .black)
        let image = try render(board, name: "overlays-black")
        #expect(try isDetailed(image))
    }

    @Test func rendersCrazyhouseShelf() throws {
        let position = try Position(fen: "r1bqkb1r/ppp2ppp/2n2n2/3pp3/8/8/PPPP1PPP/RNBQKBNR[QNPPp] w KQkq - 0 5", variant: .crazyhouse)
        let board = try ChessBoardScene(position: position)
        board.selectedInHand = Piece(.white, .knight)
        let image = try render(board, name: "crazyhouse")
        #expect(try isDetailed(image))
    }

    /// An iPhone held upright: the camera widens so the whole board and the shelf show.
    @Test func rendersPortrait() throws {
        let position = try Position(fen: "r1bqkb1r/ppp2ppp/2n2n2/3pp3/8/8/PPPP1PPP/RNBQKBNR[QNPPp] w KQkq - 0 5", variant: .crazyhouse)
        let board = try ChessBoardScene(position: position)
        board.lastMove = Move(coordinate: "d7d5")
        board.camera.fit(aspectRatio: 390.0 / 844)
        let image = try render(board, name: "portrait", size: CGSize(width: 780, height: 1688))
        #expect(try isDetailed(image))
    }

    private func render(_ board: ChessBoardScene, name: String, size: CGSize = CGSize(width: 1200, height: 900)) throws -> CGImage {
        let device = try #require(MTLCreateSystemDefaultDevice())
        let renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = board.scene
        renderer.pointOfView = board.camera.node
        let image = renderer.snapshot(atTime: 0, with: size, antialiasingMode: .multisampling4X)
        #if canImport(AppKit)
        let cgImage = try #require(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
        #else
        let cgImage = try #require(image.cgImage)
        #endif
        try FileManager.default.createDirectory(at: Self.directory, withIntermediateDirectories: true)
        let url = Self.directory.appendingPathComponent("\(name).png") as CFURL
        let destination = try #require(CGImageDestinationCreateWithURL(url, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, cgImage, nil)
        #expect(CGImageDestinationFinalize(destination))
        return cgImage
    }

    /// Whether the image has many distinct colors, as a rendered board does and a blank or
    /// single-color failure doesn't.
    private func isDetailed(_ image: CGImage) throws -> Bool {
        let data = try #require(image.dataProvider?.data as Data?)
        let bytesPerPixel = image.bitsPerPixel / 8
        var colors = Set<UInt32>()
        for offset in stride(from: 0, to: data.count - bytesPerPixel, by: bytesPerPixel * 97) {
            colors.insert(UInt32(data[offset]) << 16 | UInt32(data[offset + 1]) << 8 | UInt32(data[offset + 2]))
        }
        return colors.count > 200
    }
}
#endif

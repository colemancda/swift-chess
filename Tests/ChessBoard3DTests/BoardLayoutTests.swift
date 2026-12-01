import ChessCore
import Testing
@testable import ChessBoard3D

struct BoardLayoutTests {

    @Test func centersMatchChess() {
        #expect(BoardLayout.center(of: Square("a1")!) == SIMD3(-35, 0, 35))
        #expect(BoardLayout.center(of: Square("h8")!) == SIMD3(35, 0, -35))
        #expect(BoardLayout.center(of: Square("e4")!) == SIMD3(5, 0, 5))
    }

    @Test func everyCenterMapsBackToItsSquare() {
        for square in Square.all {
            #expect(BoardLayout.square(at: BoardLayout.center(of: square)) == square)
        }
    }

    @Test func squareEdges() {
        #expect(BoardLayout.square(at: SIMD3(-39.9, 0, 39.9)) == Square("a1"))
        #expect(BoardLayout.square(at: SIMD3(39.9, 0, -39.9)) == Square("h8"))
        #expect(BoardLayout.square(at: SIMD3(0.1, 0, -0.1)) == Square("e5"))
        #expect(BoardLayout.square(at: SIMD3(45, 0, 0)) == nil)
        #expect(BoardLayout.square(at: SIMD3(0, 0, -41)) == nil)
    }

    @Test func knightsFaceEachOther() {
        #expect(BoardLayout.isTurnedAround(Piece(.black, .knight)))
        #expect(!BoardLayout.isTurnedAround(Piece(.white, .knight)))
        #expect(BoardLayout.isTurnedAround(Piece(.white, .bishop)))
        #expect(!BoardLayout.isTurnedAround(Piece(.black, .bishop)))
    }
}

import ChessCore

/// Where things are on the board, in the units of Apple Chess's meshes (MBCBoardCommon.h).
///
/// The board's top face is the plane y = 0. Squares are 10 units wide, from −40 to 40 on x and z,
/// and the frame reaches ±50. File a is at −x and rank 1 at +z, so White sits on the +z side.
public enum BoardLayout {

    /// Half the width of the 8×8 squares (`kBoardRadius`).
    public static let boardRadius: Float = 40

    /// The width of the frame around the squares (`kBorderWidthMTL`).
    public static let borderWidth: Float = 10

    /// The board slab's thickness (`kBoardHeight`).
    public static let boardHeight: Float = 4

    /// The width of one square.
    public static let squareSize: Float = 10

    /// The center of a square on the board's top face.
    public static func center(of square: Square) -> SIMD3<Float> {
        SIMD3(
            Float(square.file) * squareSize - 35,
            0,
            35 - Float(square.rank) * squareSize
        )
    }

    /// The square containing a point on the board, or `nil` for the frame or beyond.
    public static func square(at point: SIMD3<Float>) -> Square? {
        guard abs(point.x) < boardRadius, abs(point.z) < boardRadius else { return nil }
        let file = Int((point.x + boardRadius) / squareSize)
        let rank = Int((boardRadius - point.z) / squareSize)
        return Square(file: file, rank: rank)
    }

    /// Black's knight and White's bishop are turned around so the knights face each other,
    /// as in Chess (MBCRenderable.mm).
    public static func isTurnedAround(_ piece: Piece) -> Bool {
        (piece.kind == .knight && piece.color == .black) || (piece.kind == .bishop && piece.color == .white)
    }

    /// The radius of the selection ring under a piece (`kPieceSelectionScales`).
    public static func selectionRadius(for kind: PieceKind) -> Float {
        baseRadius(kind) + 2
    }

    /// The radius of the soft contact shadow under a piece (`kPieceShadowScale`).
    public static func shadowRadius(for kind: PieceKind) -> Float {
        baseRadius(kind) + 0.4
    }

    private static func baseRadius(_ kind: PieceKind) -> Float {
        switch kind {
        case .king: 3.8792
        case .queen: 4.1
        case .bishop: 3.3162
        case .knight: 3.65
        case .rook: 3.1726
        case .pawn: 3.0872
        }
    }
}

#if canImport(SceneKit) && canImport(AppKit)
import ChessCore
import SceneKit
import Testing
@testable import ChessBoard3D

/// Checks Chess's meshes against the sizes measured when planning the port, so a change to the
/// assets is caught here rather than on screen.
@MainActor
struct MeshLibraryTests {

    struct Expected: Sendable, CustomTestStringConvertible {
        let kind: PieceKind
        let radius: Float
        let height: Float
        var testDescription: String { "\(kind)" }
    }

    nonisolated static let pieces: [Expected] = [
        Expected(kind: .king, radius: 4.06, height: 21.0),
        Expected(kind: .queen, radius: 4.32, height: 19.0),
        Expected(kind: .bishop, radius: 3.46, height: 16.2),
        Expected(kind: .knight, radius: 3.85, height: 15.3),
        Expected(kind: .rook, radius: 3.38, height: 11.5),
        Expected(kind: .pawn, radius: 3.09, height: 11.1),
    ]

    @Test(arguments: pieces)
    func pieceMesh(_ expected: Expected) throws {
        let geometry = try MeshLibrary.shared.geometry(for: expected.kind)
        let (low, high) = geometry.boundingBox
        #expect(abs(Float(low.y)) < 0.01, "stands on its base")
        #expect(abs(Float(high.y) - expected.height) < 0.1)
        #expect(abs(Float(high.x) - expected.radius) < 0.1)
        #expect(geometry.sources(for: .normal).count == 1)
        #expect(geometry.sources(for: .texcoord).count == 1)
    }

    @Test func boardMesh() throws {
        let (low, high) = try MeshLibrary.shared.boardGeometry().boundingBox
        #expect(SIMD3<Float>(low) == SIMD3(-50, -4, -50))
        #expect(SIMD3<Float>(high) == SIMD3(50, 0, 50))
    }

    @Test func shadowDiskMesh() throws {
        let (low, high) = try MeshLibrary.shared.shadowDiskGeometry().boundingBox
        #expect(abs(Float(high.x) - 1) < 0.01 && abs(Float(low.y) + 1) < 0.01)
    }

    /// SceneKit's hit testing skips `.polygon` elements, so every mesh must be triangles.
    @Test func meshesAreTriangulated() throws {
        var geometries = try PieceKind.allCases.map { try MeshLibrary.shared.geometry(for: $0) }
        geometries.append(try MeshLibrary.shared.boardGeometry())
        geometries.append(try MeshLibrary.shared.shadowDiskGeometry())
        for geometry in geometries {
            #expect(geometry.elements.allSatisfy { $0.primitiveType == .triangles })
        }
    }

    @Test func geometriesAreShared() throws {
        let first = try MeshLibrary.shared.geometry(for: .pawn)
        let second = try MeshLibrary.shared.geometry(for: .pawn)
        #expect(first === second)
    }

    @Test(arguments: BoardStyle.allCases)
    func stylesHaveTheirTextures(_ style: BoardStyle) {
        for color in PieceColor.allCases {
            for kind in PieceKind.allCases {
                let material = Materials.piece(kind, color: color, style: style)
                #expect(material.diffuse.contents != nil)
                #expect(material.normal.contents != nil)
                #expect(material.roughness.contents != nil)
            }
        }
        #expect(Materials.board(style: style).diffuse.contents != nil)
    }
}
#endif

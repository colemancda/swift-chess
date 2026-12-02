#if canImport(SceneKit)
import ChessCore
import SceneKit

/// Physically based materials built from Chess's textures and style values, the way
/// MBCMetalMaterials.mm and the Metal shaders combine them.
@MainActor
enum Materials {

    /// A piece's material: the style's base color, the piece's normal map, and roughness and
    /// ambient occlusion from the red and green channels of its `R_AO` map. Chess's shader scales
    /// that roughness by 0.8.
    static func piece(_ kind: PieceKind, color: PieceColor, style: BoardStyle) -> SCNMaterial {
        let isWhite = color == .white
        let values = ChessResources.pieceValues(style).side(isWhite)
        let colorName = isWhite ? "White" : "Black"
        let mesh = MeshLibrary.meshName(kind)

        let material = SCNMaterial()
        material.name = "\(colorName) \(mesh) \(style.rawValue)"
        material.lightingModel = .physicallyBased
        material.diffuse.contents = ChessResources.url("MTL/Pieces\(colorName)/\(colorName)Piece\(style.rawValue).jpg")
        material.diffuse.intensity = CGFloat(values.diffuse)
        material.normal.contents = ChessResources.url("MTL/Piece PBR Maps/\(mesh)N.jpg")
        let roughnessAndOcclusion = ChessResources.url("MTL/Piece PBR Maps/\(mesh)R_AO.jpg")
        material.roughness.contents = roughnessAndOcclusion
        material.roughness.textureComponents = .red
        material.roughness.intensity = 0.8
        material.ambientOcclusion.contents = roughnessAndOcclusion
        material.ambientOcclusion.textureComponents = .green
        material.metalness.contents = NSNumber(value: values.metallic)
        return material
    }

    /// The board: the style's full board image, squares and frame together.
    static func board(style: BoardStyle) -> SCNMaterial {
        let values = ChessResources.boardValues(style).white
        let material = SCNMaterial()
        material.name = "Board \(style.rawValue)"
        material.lightingModel = .physicallyBased
        material.diffuse.contents = ChessResources.url("MTL/Board/Board\(style.rawValue).jpg")
        material.roughness.contents = NSNumber(value: values.roughness)
        material.metalness.contents = NSNumber(value: 0)
        material.ambientOcclusion.contents = NSNumber(value: values.ambientOcclusion)
        return material
    }

    /// The floor under the board, with Chess's soft board shadow baked in.
    static func ground() -> SCNMaterial {
        let material = SCNMaterial()
        material.name = "Ground"
        material.lightingModel = .constant
        material.diffuse.contents = ChessResources.url("MTL/Board/BoardShadow.jpg")
        material.writesToDepthBuffer = true
        return material
    }

    /// The plain floor beyond `ground()`, the white its texture fades to.
    static func farFloor() -> SCNMaterial {
        let material = SCNMaterial()
        material.name = "Far floor"
        material.lightingModel = .constant
        material.diffuse.contents = PlatformColor.white
        return material
    }

    /// A flat decal drawn over the board: unlit, blended, never hidden by the board it lies on.
    static func decal(_ contents: Any?, color: PlatformColor = .white, opacity: CGFloat = 1) -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.diffuse.contents = contents
        material.multiply.contents = color
        material.transparency = opacity
        material.blendMode = .alpha
        material.isDoubleSided = true
        material.writesToDepthBuffer = false
        return material
    }

    /// A soft round shadow, dark in the middle and clear at the edge.
    static func contactShadow() -> SCNMaterial {
        decal(contactShadowImage, opacity: 0.55)
    }

    /// Drawn with Core Graphics, which SceneKit takes as it is on both platforms.
    private static let contactShadowImage: CGImage? = {
        let size = 64
        guard let context = CGContext(
            data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let gradient = CGGradient(
            colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
            colors: [CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1), CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0)] as CFArray,
            locations: [0, 1]
        ) else { return nil }
        let center = CGPoint(x: size / 2, y: size / 2)
        context.drawRadialGradient(
            gradient,
            startCenter: center, startRadius: 0,
            endCenter: center, endRadius: CGFloat(size / 2),
            options: []
        )
        return context.makeImage()
    }()
}
#endif

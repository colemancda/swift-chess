#if canImport(SceneKit)
import ChessCore
import ModelIO
import SceneKit
import SceneKit.ModelIO

/// Errors from loading Chess's meshes.
public enum MeshError: Error, Hashable, Sendable {
    /// The mesh file isn't in the module's resources.
    case missingFile(String)
    /// The file has no node with this name and a geometry.
    case missingNode(file: String, node: String)
}

/// Loads the meshes from Apple Chess's `Resources/Meshes`, once each.
///
/// Every file holds one mesh, Y-up with its origin at the center of its base, plus stray cameras,
/// lights and material prims from the modelling tool. Only the mesh is kept, found by name.
///
/// The files are read with ModelIO, as Chess's own loader (MBCMeshLoader.mm) reads them. ModelIO
/// hands back triangles; SceneKit's own USD import keeps the polygons, which render but which
/// SceneKit's hit testing skips.
@MainActor
public final class MeshLibrary {

    public static let shared = MeshLibrary()

    private var geometries = [String: SCNGeometry]()

    public init() {}

    /// The mesh for a kind of piece. All pieces of that kind share it.
    public func geometry(for kind: PieceKind) throws -> SCNGeometry {
        let name = Self.meshName(kind)
        return try geometry(file: name, node: name)
    }

    /// The board slab: 100 × 4 × 100 units with its top face at y = 0.
    public func boardGeometry() throws -> SCNGeometry {
        try geometry(file: "board", node: "Board")
    }

    /// A 2 × 2 disc in the XY plane, used for contact shadows under the pieces.
    public func shadowDiskGeometry() throws -> SCNGeometry {
        try geometry(file: "shadowDisk", node: "Cylinder_003")
    }

    static func meshName(_ kind: PieceKind) -> String {
        switch kind {
        case .king: "king"
        case .queen: "queen"
        case .bishop: "bishop"
        case .knight: "knight"
        case .rook: "rook"
        case .pawn: "pawn"
        }
    }

    func geometry(file: String, node name: String) throws -> SCNGeometry {
        let key = file + "/" + name
        if let geometry = geometries[key] {
            return geometry
        }
        guard let url = ChessResources.url("Meshes/\(file).usdc") else {
            throw MeshError.missingFile(file)
        }
        let asset = MDLAsset(url: url)
        var meshes = [MDLMesh]()
        for index in 0..<asset.count {
            Self.collectMeshes(in: asset.object(at: index), into: &meshes)
        }
        guard let mesh = meshes.first(where: { $0.name == name }) ?? meshes.first else {
            throw MeshError.missingNode(file: file, node: name)
        }
        let geometry = SCNGeometry(mdlMesh: mesh)
        geometries[key] = geometry
        return geometry
    }

    private static func collectMeshes(in object: MDLObject, into meshes: inout [MDLMesh]) {
        if let mesh = object as? MDLMesh {
            meshes.append(mesh)
        }
        for child in object.children.objects {
            collectMeshes(in: child, into: &meshes)
        }
    }
}
#endif

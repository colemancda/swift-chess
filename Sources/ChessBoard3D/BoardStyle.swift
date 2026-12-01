import Foundation

/// A look for the board and pieces: one of the three styles Apple Chess draws with Metal.
public enum BoardStyle: String, CaseIterable, Hashable, Sendable, Codable {
    case wood = "Wood"
    case marble = "Marble"
    case metal = "Metal"

    /// The style Chess starts with.
    public static let `default` = BoardStyle.wood
}

/// Material values for one style, read from Chess's `Styles/<style>/Piece.plist` and `Board.plist`.
struct StyleValues: Sendable {

    struct Side: Sendable {
        var diffuse: Float = 1
        var roughness: Float = 0.2
        var metallic: Float = 0
        var ambientOcclusion: Float = 1
    }

    var white = Side()
    var black = Side()
    /// The board's reflectivity; zero for pieces.
    var reflectivity: Float = 0

    func side(_ isWhite: Bool) -> Side {
        isWhite ? white : black
    }

    init(plist url: URL?) {
        guard let url,
              let data = try? Data(contentsOf: url),
              let dictionary = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            return
        }
        func value(_ key: String) -> Float? {
            (dictionary[key] as? NSNumber)?.floatValue
        }
        for (prefix, keyPath) in [("White", \StyleValues.white), ("Black", \StyleValues.black)] {
            if let diffuse = value(prefix + "Diffuse") { self[keyPath: keyPath].diffuse = diffuse }
            if let roughness = value(prefix + "Roughness") { self[keyPath: keyPath].roughness = roughness }
            if let metallic = value(prefix + "Metallic") { self[keyPath: keyPath].metallic = metallic }
            if let occlusion = value(prefix + "AmbientOcclusion") { self[keyPath: keyPath].ambientOcclusion = occlusion }
        }
        reflectivity = value("Reflectivity") ?? 0
    }

    init() {}
}

/// Files in the module's copy of Chess's resources.
enum ChessResources {

    /// A resource by its path below `Resources`, such as "Meshes/king.usdc".
    static func url(_ path: String) -> URL? {
        let url = Bundle.module.resourceURL?.appendingPathComponent("Resources").appendingPathComponent(path)
        guard let url, FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    static func pieceValues(_ style: BoardStyle) -> StyleValues {
        StyleValues(plist: url("Styles/\(style.rawValue)/Piece.plist"))
    }

    static func boardValues(_ style: BoardStyle) -> StyleValues {
        StyleValues(plist: url("Styles/\(style.rawValue)/Board.plist"))
    }
}

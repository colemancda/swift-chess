// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "swift-chess",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(
            name: "ChessCore",
            targets: ["ChessCore"]
        ),
        .library(
            name: "ChessEngine",
            targets: ["ChessEngine"]
        ),
        .library(
            name: "ChessBoard3D",
            targets: ["ChessBoard3D"]
        )
    ],
    dependencies: [
        .package(url: "https://github.com/swiftlang/swift-subprocess.git", from: "1.0.2"),
        // The GPL engine, only so the tests can build its executable and run it as a separate process.
        // No target links its code.
        .package(path: "External/sjeng")
    ],
    targets: [
        // Chess rules, notation and game files. Foundation only, so it also builds on Linux.
        .target(
            name: "ChessCore"
        ),
        // Runs the sjeng engine as a subprocess and speaks xboard to it.
        .target(
            name: "ChessEngine",
            dependencies: [
                "ChessCore",
                .product(name: "Subprocess", package: "swift-subprocess")
            ]
        ),
        // The 3D board, drawn with SceneKit from Apple Chess's meshes and textures. It builds empty
        // where SceneKit isn't available, until swift-scene stands in for it on Linux.
        .target(
            name: "ChessBoard3D",
            dependencies: ["ChessCore"],
            resources: [
                .copy("Resources")
            ]
        ),
        .testTarget(
            name: "ChessCoreTests",
            dependencies: ["ChessCore"]
        ),
        .testTarget(
            name: "ChessEngineTests",
            dependencies: [
                "ChessEngine",
                .product(name: "sjeng", package: "sjeng")
            ]
        ),
        .testTarget(
            name: "ChessBoard3DTests",
            dependencies: ["ChessBoard3D"]
        )
    ]
)

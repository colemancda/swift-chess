// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "swift-chess",
    platforms: [
        .macOS(.v15),
        .iOS(.v18)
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
            name: "ChessSearch",
            targets: ["ChessSearch"]
        ),
        // Plays SwiftEngine against sjeng or itself, to measure and tune its levels.
        .executable(
            name: "engine-match",
            targets: ["EngineMatch"]
        ),
        .library(
            name: "ChessBoard3D",
            targets: ["ChessBoard3D"]
        ),
        .library(
            name: "ChessGame",
            targets: ["ChessGame"]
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
        // The engine protocol: xboard commands and events, levels and the connection the game
        // talks to. On macOS and Linux it also runs sjeng as a subprocess, which iOS doesn't allow.
        .target(
            name: "ChessEngine",
            dependencies: [
                "ChessCore",
                .product(name: "Subprocess", package: "swift-subprocess", condition: .when(platforms: [.macOS, .linux]))
            ]
        ),
        // A chess engine in Swift that runs in the app's own process, for iOS, where sjeng can't
        // run as a separate program. It speaks the same engine protocol as SjengEngine.
        .target(
            name: "ChessSearch",
            dependencies: ["ChessCore", "ChessEngine"]
        ),
        .executableTarget(
            name: "EngineMatch",
            dependencies: ["ChessCore", "ChessEngine", "ChessSearch"]
        ),
        // Game flow: players, turns, the engine as an opponent, hints, take-backs. No UI or SceneKit.
        .target(
            name: "ChessGame",
            dependencies: ["ChessCore", "ChessEngine"]
        ),
        // The 3D board, drawn with SceneKit from Apple Chess's meshes and textures. It builds empty
        // where SceneKit isn't available, until swift-scene stands in for it on Linux.
        .target(
            name: "ChessBoard3D",
            dependencies: ["ChessCore"],
            // The folders are copied one by one rather than as `Resources`: codesign rejects a flat
            // iOS bundle with a top-level folder of that name.
            resources: [
                .copy("Resources/Meshes"),
                .copy("Resources/MTL"),
                .copy("Resources/Styles"),
                .copy("Resources/irradiance.png")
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
                .product(name: "sjeng", package: "sjeng", condition: .when(platforms: [.macOS, .linux]))
            ]
        ),
        .testTarget(
            name: "ChessSearchTests",
            dependencies: [
                "ChessSearch",
                "ChessGame",
                .product(name: "sjeng", package: "sjeng", condition: .when(platforms: [.macOS, .linux]))
            ]
        ),
        .testTarget(
            name: "ChessGameTests",
            dependencies: [
                "ChessGame",
                .product(name: "sjeng", package: "sjeng", condition: .when(platforms: [.macOS, .linux]))
            ]
        ),
        .testTarget(
            name: "ChessBoard3DTests",
            dependencies: ["ChessBoard3D"]
        )
    ]
)

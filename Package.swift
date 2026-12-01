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
        )
    ]
)

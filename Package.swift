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
        )
    ],
    targets: [
        // Chess rules, notation and game files. Foundation only, so it also builds on Linux.
        .target(
            name: "ChessCore"
        ),
        .testTarget(
            name: "ChessCoreTests",
            dependencies: ["ChessCore"]
        )
    ]
)

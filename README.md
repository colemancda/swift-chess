# swift-chess
Open Source Chess Game in Swift

## Building

The sjeng engine is a git submodule. Clone with submodules, or fetch it after cloning:

```sh
git clone --recurse-submodules https://github.com/colemancda/swift-chess.git
git submodule update --init
```

Then open `SwiftChess.xcodeproj` in Xcode and run the `SwiftChess` scheme, or build from the command line:

```sh
xcodebuild -project SwiftChess.xcodeproj -scheme SwiftChess build
```

Requires macOS 15 or later. The app builds the engine as a helper tool and runs it from `Contents/Helpers/sjeng`.

The chess rules, notation and game files are in the `ChessCore` Swift package. Run its tests with:

```sh
swift test
```

`ChessSearch` holds SwiftEngine, a chess engine written in Swift for the iPhone build, where sjeng can't run as a separate program. To play it against sjeng, or against itself at another level, and see the score:

```sh
Scripts/engine-match.sh --games 20 swift:5 sjeng:5
```

See [PLAN.md](PLAN.md) for the porting plan, and [PLAN-iOS.md](PLAN-iOS.md) for the iPhone port.

## Licences

SwiftChess's own code is under the MIT License ([LICENSE](LICENSE)). The 3D meshes, textures and style settings come from Apple's Chess under the Apple Sample Code License ([LICENSES/Apple-Sample-Code.txt](LICENSES/Apple-Sample-Code.txt)). The sjeng chess engine, which the app runs as a separate helper program, is under the GPL version 2 ([LICENSES/GPL-2.0.txt](LICENSES/GPL-2.0.txt)); its source is the `External/sjeng` submodule. [NOTICE.md](NOTICE.md) lists exactly which files come from where.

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

See [PLAN.md](PLAN.md) for the porting plan.

# iPhone port plan

The goal is SwiftChess on iPhone (and iPad, which costs little more), on the `ios-port` branch. The game is played against a new engine, written in Swift, under MIT.

The Mac app keeps sjeng as its engine and doesn't change, apart from shared code moving behind `#if`.

## Why a Swift engine

- **iOS doesn't let an app start another program.** sjeng only runs as a separate process, and swift-subprocess doesn't build for iOS.
- **Building sjeng into the app would make the iPhone app GPL v2.** Running it as a separate program is what avoids that on the Mac.
- **ChessCore already does the hard part.** Its move generation is fully legal, checked by perft, and covers all four variants. A search engine on top of it is new code with nothing borrowed, so it is MIT.
- **No Apple Intelligence for now.** The language model would be a weak, unpredictable opponent. Hints and commentary from it can come later.

## Where things stand

| Area | macOS-only today | What changes |
|---|---|---|
| `ChessCore` | nothing | builds as is |
| `ChessEngine` | `SjengEngine` and `EngineLocator` use swift-subprocess | made conditional on platform |
| `ChessGame` | nothing, but `EngineConnection` is declared here | the protocol moves to `ChessEngine` |
| `ChessBoard3D` | `BoardSceneView` (mouse, scroll wheel, magnify), `ChessBoardView` (`NSViewRepresentable`), `BoardAccessibility` (`NSAccessibilityElement`), `NSColor` and `NSBezierPath` in `BoardScene` | gets a UIKit counterpart |
| App | `Settings` scene, `.commands` menus, `NSWindow` handling (`WindowAccessor`, floating window), `NSAccessibility.post`, the sjeng helper target | an iOS target, with toolbars in place of the menus |

`EngineConnection` is the seam between the game and its engine. `GameController` sends `EngineCommand`s and reacts to `EngineEvent`s. It doesn't care whether a process is behind them, so the Swift engine plugs in without `GameController` changing.

## Phases

### I1: the package builds for iOS — done

- **`Package.swift`:**
  - Added the platform `.iOS(.v18)`, to pair with the Mac's `.macOS(.v15)`.
  - The Subprocess dependency of `ChessEngine`, and the sjeng executable the tests use, are now conditional: `.when(platforms: [.macOS, .linux])`.
  - `ChessBoard3D` copies `Meshes`, `MTL`, `Styles` and `irradiance.png` one by one, not the `Resources` folder. codesign rejects a flat iOS bundle with a top-level folder called `Resources`. `ChessResources` now looks in `resourceURL` and `bundleURL`.
- **`SjengEngine`, `EngineLocator`** and their tests are under `#if os(macOS) || os(Linux)`.
- **`EngineConnection` moved** from `ChessGame` to `ChessEngine`, so an engine target doesn't need `ChessGame`. `SjengEngine`'s conformance moved with it. Every user already imports `ChessEngine`, so nothing needs re-exporting.
- **The SceneKit board builds empty on iOS** until I4: the files that use AppKit (`BoardScene`, `BoardPicking`, `Materials`, `PiecesInHand`) and their tests are under `canImport(AppKit)`.
- **Results:**
  - The whole package and its tests build for the iOS Simulator.
  - 96 tests pass on the iPhone 18 Pro simulator: ChessCore, the game controller, the engine protocol and the board layout.
  - On macOS, all 146 tests pass and the app builds.
  - On Linux, all 112 tests pass.
- **Building the package for iOS** needs a folder without `SwiftChess.xcodeproj`, or Xcode opens the project and lists no package schemes. CI will copy the package to build it.

### I2: the Swift engine (a new `ChessSearch` target, MIT)

**`SwiftEngine`**
- An actor conforming to `EngineConnection`. It depends only on `ChessCore` and `ChessEngine`.
- It understands the same commands `GameController` sends sjeng, and gives the same answers:
  - `new` / `variant` / `setBoard`: reset its own `Position`, then emit `.newGame`.
  - `force`: stop playing a side. `go`: play the side to move, then keep answering as that side.
  - `move`: emit `.legalMove` or `.illegalMove`, as `confirm_moves` does. If the engine owns the side now to move, it starts thinking.
  - `remove` / `undo`: take back moves from its own move list.
  - `searchDepth`: the depth limit from `EngineLevel`.
  - `moveNow`: stop the search and play the best move found so far.
  - `ping`: emit `.pong`. `pondering`, `post`, `xboard` and `confirmMoves` are accepted and need no action.
  - `quit`: emit `.exited(0)`.
- **While and after searching**, it emits:
  - `.evaluation` after each completed iteration;
  - `.move` when it plays;
  - `.ponder` with the reply the search expects, which `GameController` already shows as the hint;
  - `.result` when its move ends the game, using ChessCore's `Outcome`.
- **The search runs off the actor**, in a detached task with a cancellation flag, so commands are still answered while it thinks.

**The search (`Searcher`)**
- Negamax alpha-beta with iterative deepening and a principal-variation search.
- Quiescence search over captures, and over checks at the first quiescence ply.
- A transposition table keyed on Zobrist hashes (new code in `ChessCore`, covering the hand counts in Crazyhouse), plus a repetition check against the game's history.
- Move ordering: the table's move first, then captures by most valuable victim and least valuable attacker, then killer moves and the history heuristic.
- Null-move pruning and late-move reductions, but not in Suicide or Losers, where zugzwang is common.
- **Limits:** the depth comes from `EngineLevel.searchDepth`, plus a **time limit for each move** from `EngineLevel.approximateSeconds`, with a floor. This also avoids the sjeng problem of Suicide and Losers endgames that never finish.
- **Variety:** at levels 1–4, a little randomness among moves of nearly equal score, so easy levels play differently each game and make human-like slips.

**Evaluation (`Evaluator`)**, with fresh tables for each variant:
- **Standard:**
  - material, plus piece-square tables that blend from middlegame to endgame;
  - pawn structure (passed, doubled and isolated pawns);
  - mobility for the minor pieces and rooks, and a king-safety term.
- **Crazyhouse:**
  - pieces in hand are valued above pieces on the board;
  - a heavier king-safety term, counting attackers that can be dropped next to the king;
  - pawns have no file penalties.
- **Suicide:**
  - material counts the other way round: fewer pieces is better;
  - mobility rewards having few moves, since every capture is forced;
  - a win scores as mate.
- **Losers:** like Suicide, but the king can't be given up, and the side to move wins when checkmated or when it has lost every piece but its king.

**Speed**
- Today `legalMoves()` creates a new array for every position, which a search doesn't want.
- Add a move list with a fixed capacity, filled in place, and an `isLegal` check after each pseudo-legal move. Search with copy-make, since `Position` is a small value type.
- Profile with Instruments. The target is about 1 million positions a second on an A-series or M-series chip in Release builds.
- Perft stays the test that the faster generator still makes exactly the same moves.

**Done when:** `SwiftEngine` passes the same protocol tests as `FakeEngine` and the `GameController` tests run against it.

### I3: strength and correctness

**Tests**
- Every move from `SwiftEngine` is legal. Self-play games in all four variants end, within a move limit.
- Mate-in-1, 2 and 3 positions, built for these tests, are solved at the matching depth. One set for standard chess and one for each variant.
- Tactics positions (forks, pins, back-rank mates), also built for these tests.
- Time limits are honoured, and `moveNow` returns within 100 ms.
- Take-backs, `setBoard` and switching sides in the middle of a game give the same results as with sjeng.

**Measuring strength (macOS only, outside regular CI)**
- A script plays `SwiftEngine` against sjeng at matching levels and reports the score.
- This is used to tune the levels so that each step is clearly stronger than the one before. Two levels being as strong as each other is fine, as long as none is weaker than the level below.

### I4: the board on UIKit

**Colours and paths**
- A `PlatformColor` type (`NSColor` on the Mac, `UIColor` on iOS) and a matching bezier path type.
- `BoardScene`'s `calibratedWhite` and `calibratedRed` colours become sRGB, so both platforms render the same.

**`BoardSceneView` is split into shared code and per-platform input:**
- **Shared:** picking, dragging pieces, the camera and the highlights.
- **On iOS:**
  - **Tap** a piece, then tap a square; this is the main way to move on a phone.
  - **Drag** a piece with one finger.
  - **Drag with two fingers** to turn the board; **pinch** to zoom.
  - **Double-tap** an empty space to reset the camera.
- **Hand shelf:** tap a piece in hand, then tap a square to drop it.
- **The pieces need to be big enough to tap.** On an iPhone in portrait the camera starts closer and higher, using the `CameraRig` limits that already exist. Pieces near the back rank may need their hit area enlarged.

**SwiftUI and VoiceOver**
- `ChessBoardView` conforms to `UIViewRepresentable` on iOS, with the same API as on the Mac.
- **VoiceOver:** `UIAccessibilityElement` for each square and each piece in hand, with `accessibilityFrameInContainerSpace` worked out from the projected rectangles `BoardAccessibility` already calculates. The labels and actions stay the same as on the Mac.

**Tests:** `ChessBoard3DTests` run on the iOS Simulator. The snapshot tests get their own iPhone reference images.

### I5: the iOS app target

**The target**
- A new `SwiftChess iOS` target in `SwiftChess.xcodeproj`, sharing the `App/` sources and using `#if os(iOS)` where they differ.
- The sjeng helper target and the `Resources/sjeng` files are **not** in the iOS target. So the iPhone app contains no GPL code, and its notices leave sjeng out.
- **Bundle ID `com.colemancda.chess`, the same as the Mac app,** so it's one app with one App Store record if it's ever released.

**What changes from the Mac app**
- **Documents:** `DocumentGroup` works on iOS as it is, with the files browser for opening and saving `.chessgame` files. Importing `.pgn` and `.game` files works the same.
- **Menus become controls:**
  - A toolbar, with Take Back, Hint and a "⋯" menu holding Offer Draw, Resign, Show Last Move and Game Info.
  - A New Game button, which opens the same `NewGameSheet`.
- **Settings:** the `Settings` scene becomes a sheet opened from the "⋯" menu, using the same `@AppStorage` keys.
- **Game log:** `.inspector` works on iOS 17 and later. It's a sheet on an iPhone and a side column on an iPad.
- **Window code:** `WindowAccessor` and the floating window stay Mac-only. `NSAccessibility.post` becomes `UIAccessibility.post(notification: .announcement, …)`.
- **Engine choice:** `GameSession` creates `SjengEngine` on the Mac and `SwiftEngine` on iOS.

**The icon**
- `Scripts/make-icon.swift` gets a mode that draws a single 1024 × 1024 iOS icon.
- It's drawn without the tile's rounded corners and shadow, which iOS adds itself, so the board and pawn fill the square.

**Running on the phone**
- Building to the iPhone 18 Pro needs signing with your Apple developer team.
- The Mac target signs ad hoc today, so the iOS target needs `DEVELOPMENT_TEAM` set to your team, with automatic signing.

### I6: finishing

- **Manual checks on the iPhone 18 Pro:**
  - a full game against each level band;
  - Crazyhouse drops;
  - VoiceOver;
  - saving and reopening a game;
  - turning between portrait and landscape.
- **CI:** an iOS Simulator job that builds the app and runs the `ChessCore`, `ChessSearch`, `ChessGame` and `ChessBoard3D` tests.
- **Docs:** update `README.md` and `NOTICE.md`. The iOS build has MIT code and Apple's assets only; the Mac build adds sjeng as a separate program.

## Order

1. I1 comes first, because everything else depends on it.
2. I2 and I3 (the engine) and I4 (the board) don't share any files, so they can proceed in parallel.
3. I5 needs both of them, and I6 comes last.

## Open questions

- **Minimum iOS version:** iOS 18 is suggested, to match macOS 15. Raising it to iOS 26 would allow newer SwiftUI APIs and leaves out few iPhones.
- **iPad:** included as part of the same target, unless you only want iPhone.
- **Signing:** which developer team the iOS target should sign with.
- **Swift engine on the Mac:** it could also be offered there as an engine choice, which is useful for comparing it with sjeng. It's left out unless you ask for it.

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
- **The SceneKit board built empty on iOS** until I4: the files that used AppKit (`BoardScene`, `BoardPicking`, `Materials`, `PiecesInHand`) and their tests were under `canImport(AppKit)`.
- **Results:**
  - The whole package and its tests build for the iOS Simulator.
  - 96 tests pass on the iPhone 18 Pro simulator: ChessCore, the game controller, the engine protocol and the board layout.
  - On macOS, all 146 tests pass and the app builds.
  - On Linux, all 112 tests pass.
- **Building the package for iOS** needs a folder without `SwiftChess.xcodeproj`, or Xcode opens the project and lists no package schemes. CI will copy the package to build it.

### I2: the Swift engine (`ChessSearch`, MIT) — done

`ChessSearch` is a new library target that depends only on `ChessCore` and `ChessEngine`. It holds:

- **`SwiftEngine`**: an actor that implements `EngineConnection` and answers the same `EngineCommand`s as sjeng:
  - `new` starts a game with the engine as Black and answers `newGame`.
  - `variant`, `setBoard`, `force`, `go`, `remove`, `undo`, `ping` and `quit` work as they do with sjeng.
  - Each `move` gets `legalMove` or `illegalMove` once `confirmMoves` has been sent.
  - `searchDepth` sets the depth, and `moveNow` plays the best move found so far.
  - **While it thinks**, it sends an `evaluation` after each iteration, in pawns, like sjeng's whispers.
  - **When it moves**, it sends the `move`, then a `ponder` with the reply it expects, which the game shows as the hint.
  - It sends no `result`: `GameController` already decides when the game is over.
  - The search runs on a Dispatch queue, so the actor keeps answering commands, and a cancelled search's result is dropped.
- **`Searcher`**, the search itself:
  - negamax alpha-beta with iterative deepening and a principal-variation search;
  - a transposition table of 2²⁰ entries (16 MB);
  - check extensions;
  - null-move pruning and late-move reductions in standard chess and Crazyhouse only;
  - killer moves and the history heuristic;
  - draws by repetition and by the fifty-move rule.
  - **Quiescence search** covers captures and queen promotions, and every evasion when in check. In Suicide and Losers it searches every forced capture.
  - **`Rules`** scores the end of the game the way `Game.outcome` decides it, for each variant.
- **`Evaluator`**, written from scratch with small formulas rather than copied tables:
  - **standard chess:** material, piece placement, pawn structure (doubled, isolated and passed pawns), rooks on open files, the bishop pair and a pawn shield, blended from middlegame to endgame;
  - **Crazyhouse:** pieces are worth less on the board and a little more in hand, and empty squares next to the king count against it, more so the more the opponent holds to drop;
  - **Suicide and Losers:** less material is better.
- **Strength:**
  - The time limit for each move comes from the depth, using the times Apple's Chess shows for each level, with a minimum of one second.
  - Levels 1–4 add between 80 and 20 centipawns of seeded noise to every evaluation, so they vary from game to game.

**Added to `ChessCore`:**
- `Position.zobristKey`, which covers pieces in hand and promoted pieces in Crazyhouse;
- a public `applyingUnchecked(_:)` for moves taken from `legalMoves()`;
- a `pieceCount(_:)` that doesn't allocate.

**Speed:** in a Release build on an Apple-silicon Mac, it searches 330,000–570,000 positions a second. That reaches depth 11 from the opening in about 2 seconds, and 8 in a busy middlegame within 4 seconds.
- This is below the target of a million positions a second.
- The fixed-capacity move list is moved to I3, where speed and strength are tuned together.

**Tests:** 37 tests in `ChessSearchTests`.
- **Mates:** mate in 1 and 2, seeing that it is mated, and a drop mate in Crazyhouse.
- **Tactics:** a hanging queen and a knight fork.
- **Game endings:** draws by repetition, avoiding stalemate, giving away the last piece in Suicide and Losers, and legal self-play in every variant.
- **Limits:** the stop signal and the time limit.
- **Zobrist keys.**
- **The engine protocol**, the same checks the sjeng tests make.
- **Whole games through `GameController`**, including a take-back, the engine as White, and engine against engine in all four variants.
- They pass on macOS (183 tests in all), on the iPhone 18 Pro simulator (133) and on Linux (149).

### I3: strength and correctness — done

**Speed**
- **ChessCore's move generator:**
  - `legalMoves(into:)` fills an array the caller reuses.
  - Only moves that could expose the king are tried on a copy of the position: king moves, en passant, any move while in check, and moves of a piece on a line with its king.
  - Attack checks use precomputed knight and king targets.
  - Perft at depth 5 from the start takes 0.47 s in Release, and every perft test still passes.
- **The search** keeps a move list and a scored list for each ply, and picks the best remaining move one at a time instead of sorting the whole list.
- **The evaluator** keeps its per-side totals in `SIMD2` pairs, so it no longer creates arrays.
- **Result, in Release on an Apple-silicon Mac:**
  - 720,000–960,000 positions a second in standard chess, reaching depth 12 from the opening in 4 seconds;
  - 680,000 in Crazyhouse and 470,000 in Suicide;
  - 180,000 in Losers, whose compulsory captures make the quiescence search wide.
- That's close to the target of a million.

**Tests:** `ChessSearchTests` now has 34 tests, several of them run over a list of positions.
- **Forced wins:** mates in 1, 2 and 3, Crazyhouse drop mates, and giving away pieces in Suicide and Losers.
  - Each is first proved by `ForcedWin`, a brute-force solver that uses only ChessCore's rules.
  - Then the engine must find the shortest win.
  - A win in n moves is 2n − 1 plies away, or 2n in Suicide and Losers when the win comes with the forced capture that answers it.
- **Tactics:** a hanging queen, a knight fork, a bishop skewer, a pinned knight, and not taking a defended pawn with the queen.
- **Parity with sjeng:** the same command script goes to sjeng and to `SwiftEngine`, on macOS and Linux. Their answers must match: legal and illegal moves, `remove`, `undo`, `setboard`, switching sides in mid-game and `ping`.
- **`moveNow`** must answer within 250 ms in the parallel debug test run. The app needs 100 ms, and Release builds are far faster.

**Fixes found along the way**
- **Shortest mates:** the search stopped deepening at the first mate it found, even a longer one reached through extensions. Now it stops only when the mate is no longer than the depth searched.
- **The search thread:** searches now run on a thread with a 16 MB stack rather than a Dispatch worker, which has half a megabyte.
- **The expected reply:** the engine now always names the reply it expects, with a one-ply search when its line is too short. Without one, the game has no hint to show.

**Measuring strength:** `Scripts/engine-match.sh` builds sjeng and the `engine-match` tool in Release, then plays matches. It runs on macOS and Linux.
- An engine is given as `swift:LEVEL` or `sjeng:LEVEL`.
- Games alternate colours and start from ten short openings, or in the variants from two seeded random moves.
- It prints each result, then the score and an Elo difference.

**Calibration:** at the same nominal depth, `SwiftEngine` beat sjeng clearly. Its depth 3 scored 80% against sjeng's depth 4, and its depth 5 about 50% against sjeng's depth 7.
- `SwiftEngine.limits(forDepth:)` therefore gives each level its own search depth and noise, so the level plays about as well as sjeng does at the same level in the Mac app.
- **Final table and results** (40 games against sjeng, 20 against the level below; 10 for levels 9 and 10):

| Level | Depth | Noise (cp) | Against sjeng, same level | Against the level below |
|---|---|---|---|---|
| 1 | 1 | 350 | 97.5% | — |
| 2 | 1 | 180 | 57.5% | 87.5% |
| 3 | 1 | 60 | 52.5% | 70% |
| 4 | 2 | 0 | 55% | 95% |
| 5 | 3 | 25 | 60% | 70% |
| 6 | 4 | 0 | 60% | 92.5% |
| 7 | 5 | 0 | 52.5% | 80% |
| 8 | 7 | 0 | 55% | 92.5% |
| 9 | 8 | 0 | not measured | 60% |
| 10 | 9 | 0 | not measured | 70% |
| 11 | 18 | 0 | not measured | not measured |
| 12 | 28 | 0 | not measured | not measured |

- **Level 1** can't be matched to sjeng: at depth 1 sjeng plays almost at random. It is still clearly the weakest level.
- **Levels 11 and 12** are bounded by Chess's thinking times, 128 and 256 seconds a move, rather than by depth.
- **Every level beats the one below it.** The table's monotonic order is also checked by `strengthFollowsChessLevels`.

### I4: the board on UIKit — done

The whole board, its view and its VoiceOver support now build and run on iOS. Only input and the accessibility element classes differ by platform.

**Colours and paths**
- `Platform.swift` defines `PlatformColor`, `PlatformFont` and `PlatformBezierPath` (AppKit or UIKit types), and `SceneFloat`, the type of `SCNVector3`'s components (`CGFloat` on the Mac, `Float` on iOS).
- Every colour is sRGB, replacing `calibratedWhite` and `calibratedRed`, so both platforms render the same.
- The move arrows are built as a `CGPath`; the soft contact shadow is drawn with Core Graphics, not `NSImage`.

**The view, split into shared code and per-platform input**
- **`BoardSceneView.swift` (shared):** picking, dragging, turning and the camera fit, driven by "pointer down / moved / up / cancelled".
- **`BoardSceneView+AppKit.swift`:** the mouse events, the right-button turn, scrolling and trackpad pinch, as before.
- **`BoardSceneView+UIKit.swift`:**
  - **Tap** a square or piece, then tap a square: the main way to move on a phone. Taps report at once, without waiting to rule out a double tap.
  - **Drag** a piece with one finger; a one-finger drag off the pieces turns the board.
  - **Drag with two fingers** to turn; **pinch** to zoom; the two work together.
  - **Double-tap** off the board to put the camera back.
  - A cancelled touch, such as an incoming call, puts a dragged piece back.
- **Hand shelf:** tap a held piece, then a square, to drop it, or drag it on.
- **Hit areas:** no enlargement was needed. A tap misses a piece's mesh only when it lands on the square itself, which picks the same piece.

**The camera on an iPhone held upright**
- Below a width-to-height ratio of 1.2, `CameraRig.fit(aspectRatio:)` switches to a horizontal field of view that shows the same width as a 1.2 view. So the board and the Crazyhouse shelf fill the width.
- Narrow views start higher and closer (66° and 170 units, against 60° and 185).
  - 66° was chosen from renders: higher tilts catch a glare from the main light on the front-left corner.
  - A view changing shape moves the camera only if it is still where it started.
- **Far floor:** a plain white floor beyond the textured one, the white its edges fade to. A tall view sees farther and would otherwise see past the floor's edge.

**SwiftUI and VoiceOver**
- `ChessBoardView` is `NSViewRepresentable` on the Mac and `UIViewRepresentable` on iOS, with the same API.
- **The words and frames are shared:** square labels, held-piece labels, reading order and projected rectangles.
- **On iOS,** `UIAccessibilityElement`s have live labels and frames (`accessibilityFrameInContainerSpace`) and activate like a press. The view is a semantic group labelled "Chess board".
- **Why not SwiftUI's `SceneView`:** it can't hit-test, project or unproject points, which picking, dragging and VoiceOver frames need, and SceneKit is deprecated. So the board keeps an `SCNView` subclass, wrapped for SwiftUI.

**Tests**
- All `ChessBoard3DTests` now run on iOS. On the Mac they drive the view with mouse events; on iOS they go through the gesture handlers, which take the points a recognizer reports.
- **New tests:**
  - two-finger turning and pinching;
  - double-tap reset;
  - a cancelled drag;
  - the installed recognizers;
  - tapping the shelf;
  - the direction of vertical turning;
  - fitting a narrow view, and a portrait snapshot.
- The snapshot tests only check that the images are detailed, not against references, so no iPhone reference images were needed. The snapshots are written as PNG with ImageIO on both platforms.

**Results**
- **macOS:** 185 tests pass, and the app builds.
- **iPhone 18 Pro simulator:** 172 tests pass, including all 47 board tests.
- **Linux:** 146 tests pass.

### I5: the iOS app target — done

The app now runs on the iPhone 18 Pro simulator and on your iPhone 18 Pro, playing SwiftEngine.

**The target**
- **`SwiftChess iOS`** in `SwiftChess.xcodeproj` builds the same eight `App/` sources, with `#if os(...)` where they differ.
  - It links `ChessEngine`, `ChessBoard3D`, `ChessGame` and `ChessSearch`.
  - It doesn't depend on the sjeng target or include `Resources/sjeng`, so the bundle holds no GPL code. Its copyright line leaves sjeng out.
- **Settings:**
  - bundle ID `com.colemancda.chess`, the same as the Mac app;
  - iOS 18 and later, iPhone and iPad;
  - portrait and landscape;
  - automatic signing with the Robert Miller team (`4W79SG34MW`).
- **Info.plist:** the target uses the Mac's `App/Info.plist`, so the document and file types are the same. It adds the iOS keys for the document browser, opening documents in place, a generated launch screen and scenes.

**What changed in the app**
- **Engine:** `GameSession` makes `SjengEngine` on the Mac and `SwiftEngine` on iOS.
- **Commands:**
  - The toolbar has Take Back, Hint and a "⋯" menu.
  - The menu holds New Game, Game Info, Offer Draw, Resign, Show Last Move, Game Log, Flip Board and Settings.
  - The Mac's menu commands stay, and show on an iPad with a keyboard. Floating Board is Mac-only.
- **Status:** shown over the top of the board, since iOS has no window subtitle.
- **Settings:** a sheet with a Done button, using the same `@AppStorage` keys.
- **Sheets:** they sit in a navigation stack so their Cancel and Start buttons show. DocumentGroup's back button is hidden inside them.
- **Game log:** starts closed on iOS, because on an iPhone it's a sheet.
- **Mac-only code:** `WindowAccessor`, the floating window, the window's minimum size and the `Settings` scene. VoiceOver announcements use `UIAccessibility.post`.

**The icon:** `Scripts/make-icon.swift` also writes `icon_ios_1024.png` into the same icon set. It's drawn full bleed and opaque, the Mac tile's contents scaled to fill the square. The Mac images are unchanged.

**Checked by hand on the simulator**
- creating a game from the document browser;
- moving by tapping a piece, then a square;
- SwiftEngine's reply, the last-move arrow, and Take Back and Hint becoming enabled;
- the "⋯" menu, and the New Game and Settings sheets;
- the game being saved: a second new game was named "Untitled 2".

**Slow document browser in the simulator:** the browser took 10–20 seconds to appear, and a new game took 40 seconds to 2 minutes to open. The app was idle meanwhile: under a second of CPU, waiting on the system's document services. It still needs checking on the phone.

### I6: finishing — done

**CI**
- `Scripts/test-ios.sh` builds the `SwiftChess iOS` scheme unsigned for an iPhone simulator. It then runs the package's tests on the same simulator.
  - Without an argument it picks an iPhone on the newest iOS runtime; a simulator UDID can be passed instead.
  - The package is tested from a copy without `SwiftChess.xcodeproj`, since next to the project xcodebuild finds no package scheme.
- `.github/workflows/ci.yml` has an `iOS` job on `macos-26` that checks out the submodules and runs the script. 172 tests pass on the iPhone 18 Pro simulator.

**Licences in the app:** Settings on iOS has a Licences page. It shows the MIT `LICENSE` and Apple's `Apple-Sample-Code.txt`, both copied into the iOS bundle. A footer says the app is a port of Apple's Chess and isn't affiliated with Apple.

**Docs**
- `README.md` has an "iPhone and iPad" section: the scheme, SwiftEngine, setting your own team, and `Scripts/test-ios.sh`.
- `NOTICE.md` says what each app contains. The iOS app has MIT code and Apple's assets only; the Mac app adds sjeng (GPL) as a separate program.

**Small fix:** `ChessBoardView.makeView()` is marked `@MainActor`, which removes an isolation warning.

**Installed on your iPhone 18 Pro** over Wi-Fi and launched.

**Still to check by hand on the phone:**
- a full game against each level band;
- Crazyhouse drops;
- VoiceOver;
- saving and reopening a game;
- turning between portrait and landscape;
- how long the document browser and a new game take to open, which was slow in the simulator;
- the Licences page.

## Order

1. I1 comes first, because everything else depends on it.
2. I2 and I3 (the engine) and I4 (the board) don't share any files, so they can proceed in parallel.
3. I5 needs both of them, and I6 comes last.

## Open questions

- **Minimum iOS version:** iOS 18 is suggested, to match macOS 15. Raising it to iOS 26 would allow newer SwiftUI APIs and leaves out few iPhones.
- **iPad:** included as part of the same target, unless you only want iPhone.
- **Swift engine on the Mac:** it could also be offered there as an engine choice, which is useful for comparing it with sjeng. It's left out unless you ask for it.

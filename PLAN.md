# Plan: Port Apple Chess to Swift and SceneKit (macOS first, then Linux)

Port the open-source macOS Chess app ([apple-oss-distributions/Chess](https://github.com/apple-oss-distributions/Chess), Chess-570.1) to Swift. The work comes in two parts:

- **Part A, the MVP: a feature-complete macOS app.**
  - SwiftUI and AppKit for the app, SceneKit for the 3D board.
  - The [sjeng](https://github.com/Swift-System-Packages/sjeng) engine runs as a **separate helper process**, launched with [swift-subprocess](https://github.com/swiftlang/swift-subprocess) and spoken to over xboard on stdin/stdout. Apple's Chess.app did the same with `NSTask`.
  - It does everything Chess.app does, except the features excluded below.
- **Part B, after the MVP: Linux.** The same model, engine and board code runs on Linux through [swift-scene](https://github.com/PureSwift/swift-scene), once the SceneKit APIs it lacks are added there. Part A records exactly which SceneKit APIs it uses, so Part B has a precise list.

**Excluded everywhere:** GameKit (online matches, achievements), SharePlay, speech (spoken moves and voice input), replay recording, the style tuner and the debug menu. Also excluded: iOS and the App Store.

## 1. Feature list for the macOS MVP

Taken from Chess.app's `MainMenu.xib`, `Board.xib` and `MBCBoardWin` actions:

| Area | Feature | Chess.app source |
|---|---|---|
| **Game** | New game sheet: players (Human vs Computer, Computer vs Human, Human vs Human, Computer vs Computer), engine strength (Faster ↔ Stronger slider), variant (Normal, Crazyhouse, Suicide, Losers) | `Board.xib`, `startNewGame:`, `updatePlayers:` |
| | Documents: New, Open, Open Recent, Close, Save, Save As, autosave and versions; own game format and PGN import/export | `MBCDocument` (`.game`, `.pgn`) |
| | Edit Game Info: Event, City, Country, player names, saved into the PGN header | `Board.xib`, `MBCDocument pgnHeader` |
| **Moves** | Take Back Move | `takeback:` |
| | Resign, Offer Draw | `resign:`, Offer Draw menu item |
| | Show Hint (the engine's ponder move, drawn as an arrow) | `showHint:`, `ponder` lexer rule |
| | Show Last Move (arrow) | `showLastMove:` |
| **View** | Game Log: move list in SAN with game info, beside the board | `toggleLogView:`, `MBCMoveTableView` |
| | Edge Notation: file and rank letters on the board's frame | `toggleEdgeNotation:` |
| | Floating board window (stays above other windows) | `toggleFloating:`, `MBCFloatingBoardWindow` |
| | Full screen, zoom and minimise from the standard Window menu | AppKit |
| **Board** | 3D board with orbit (drag outside the board) and zoom; turns to the side to move when two humans play | `MBCBoardMTLView`, `MBCMetalCamera` |
| | Click-to-move and drag-to-move, legal targets highlighted, promotion choice | `MBCBoardMTLViewMouse`, `MBCInteractivePlayer` |
| | Crazyhouse pieces in hand beside the board, dropped onto squares | `MBCBoard` drop moves, `MBCEncodeDrop` |
| **Settings** | Board style and piece style (Wood, Marble, Metal) | Preferences panel, `MBCMetalMaterials` |
| **Accessibility** | VoiceOver: each square is an element ("e4, white knight"), and moves are made with VoiceOver actions | `MBCBoardMTLViewAccessibility` |

## 2. What the source gives us

### Frontend (Apple Sample Code License, permissive; see §10)

| Source | Lines | What it does | Plan |
|---|---|---|---|
| `MBCBoard.mm/.h`, `MBCBoardEnums.h` | ~1.6k | Position, `MBCMove`, make/unmake, drops for Crazyhouse, FEN, PGN movetext, game-over rules for all four variants | **Reference** for `ChessCore`, which is written fresh with the same square numbering, piece order and formats |
| `MBCMoveGenerator.mm/.h` | ~620 | **Pseudo-legal** moves for disambiguation and speech; castling ignores attacked squares, and legality is left to the engine | **Reference only**: `ChessCore` has its own complete legal generator, checked by perft |
| `MBCDocument.mm` | ~1k | `.game` property list and PGN writing (Chess never reads PGN), game info | **Formats** reimplemented in `ChessCore`; the document plumbing goes to SwiftUI `DocumentGroup` |
| `MBCEngine.mm/.h` | ~650 | Starts `sjeng` with `NSTask` and pipes, speaks xboard, maps levels to `sd N` | **Port** to `SjengEngine` on swift-subprocess |
| `MBCEngineCommands.l` | 14 rules | A flex lexer for engine output | **Replace** with a Swift line parser |
| `MBCPlayer`, `MBCInteractivePlayer`, `MBCController` (game flow parts) | ~1.1k | Turns, human input, hints, draw offers, resignation | **Port** into `GameController` |
| `MBCMoveAnimation`, `MBCBoardAnimation`, `MBCAnimation` | ~350 | Piece slide and board-turn animations | **Replace** with `SCNAction` / `SCNTransaction` |
| `MBCMetalCamera.mm` | ~260 | Orbit camera with limits | **Port its limits** into `CameraRig` |
| `MBCBoardMTLViewAccessibility.mm` | ~270 | VoiceOver for the board | **Port** onto the SceneKit view |
| `MBCMoveTableView.mm`, `MBCGameInfo.mm` | ~600 | Move list and game info display | **Replace** with SwiftUI views; port the text formatting |
| `Resources/Meshes/*.usdc` | 7 files | Meshes for the six pieces, the board slab and the shadow disk | **Reuse as is** (§6) |
| `Resources/MTL/**` | JPGs | PBR textures: board images and piece base colours per style; per-piece normal maps and roughness/AO maps | **Reuse** |
| `Styles/<style>/{Piece,Board}.plist` | plists | Roughness, metalness, AO and reflectivity values per style | **Reuse** |
| `Resources/irradiance.png`, `Textures/selected_piece_texture.png`, `Textures/Lettering.png` | PNGs | Image-based lighting, selection highlight, edge notation letters | **Reuse** |
| `MBCRenderable.mm`, `MBCMetalMaterials.mm`, `MBCBoardCommon.h`, `MBCShadersArrow.metal`, `MBCShadersDecal.metal` | — | Mesh placement, material set-up, arrow and decal looks | **Reference only**: copy the numbers and looks |
| `MBCBoardView*` (OpenGL), `MBCBoardMTLView*` rendering, `MBCMetalRenderer`, `MBCRenderable`, `MBCMetalMaterials`, `MBCMeshLoader`, `*.metal` | ~7k | OpenGL and Metal renderers | **Drop**: SceneKit replaces them |
| `MBCBoardViewModels.mm`, `MBCBoardViewDraw.mm`, `MBCBoardViewTextures.mm` | — | The old OpenGL renderer, **derived from glChess (GPL)** | **Drop, and don't port** (§10) |
| `MBCRemotePlayer`, `MBCSharePlay*.swift`, GameKit and speech code, `MBCRecordingController`, `MBCTuner`, debug menu | — | Excluded features | **Drop** |
| `AppIcon.icon`, `Resources/Icons`, the "Chess" name, `com.apple.chess.*` type identifiers | — | Apple branding | **Don't use** (§10) |

`MBCBoard.h` imports `<OpenGL/gl.h>` and `<Cocoa/Cocoa.h>`, and Part B needs Linux, so the model is ported to Swift rather than wrapped. Perft numbers check the port.

### Engine (GPL v2, separate program)

`Swift-System-Packages/sjeng` wraps the sjeng C sources as target `CSjeng` and builds an `sjeng` executable. Running it as its own process means stdin/stdout, `exit()` and its stack all behave as sjeng expects.
- Its sources match Apple's copy except in four files:
  - `sjeng.c`: the package's `sjeng_main` rename, its `st` command, and an `sd` parsing fix. Apple's version scans the whole line, so the depth never parses.
  - `utils.c`: the package renames `timeout` to `sjeng_timeout`.
  - `blob2.c`: commented out, which is correct. It is a single-file build that includes every other `.c` file, and SwiftPM would compile them twice.
  - `search.c`: Apple's newer pondering time management. This was the one file to resync.
- `config.h` already defines `HAVE_SELECT`, so "move now" (`?`) interrupts a search.
- It opens `sjeng.rc`, opening books (`normal.opn`…) and learning files (`*.lrn`) relative to its working directory. The app sets that directory when it launches the engine.

## 3. Architecture

```
swift-chess/
├── Package.swift                  # local package, macOS 15+ (Linux later)
├── Sources/
│   ├── ChessCore/                 # pure Swift, Foundation at most; Linux-ready
│   │   ├── Piece, Square, Move, Variant, ChessError
│   │   ├── Position.swift         # board, castling and en passant rights, clocks
│   │   ├── MoveGenerator.swift    # legal moves, attacks, making moves, perft
│   │   ├── FEN.swift, SAN.swift
│   │   ├── Outcome.swift          # results, mate, stalemate, draws
│   │   ├── Game.swift             # moves, undo, result, game info, Codable
│   │   ├── PGN.swift              # read and write, with Apple's tag layout
│   │   └── GameFile.swift         # the app's own game format
│   ├── ChessEngine/               # swift-subprocess; Linux-ready
│   │   ├── SjengEngine.swift      # the engine process, commands in, events out
│   │   ├── EngineLocator.swift
│   │   ├── EngineCommand.swift, EngineEvent.swift  # xboard commands and output parser
│   │   └── EngineLevel.swift      # strength → `sd N` (from movesForTime)
│   ├── ChessGame/                 # Linux-ready game flow
│   │   ├── GameController.swift   # players, turns, hints, draws, resign, take-back
│   │   ├── GameDisplay.swift, EngineConnection.swift  # board and engine seams
│   │   └── Players.swift          # the four pairings
│   └── ChessBoard3D/              # SceneKit; the only renderer-specific module
│       ├── BoardLayout.swift, BoardStyle.swift  # Chess's units; style plists
│       ├── MeshLibrary.swift      # Chess's USDC meshes through ModelIO
│       ├── Materials.swift        # PBR materials from MTL/* + Styles plists
│       ├── BoardScene.swift       # board, pieces, overlays, arrows, lights, animation
│       ├── CameraRig.swift        # orbit limits from MBCMetalCamera
│       ├── BoardPicking.swift     # piece hit tests, ray-plane squares
│       ├── ChessBoardView.swift   # SwiftUI view: click, drag, orbit, zoom
│       ├── PiecesInHand.swift, BoardAccessibility.swift  # steps 8 and 9
│       └── Resources/             # copied from Chess-570.1 (see below)
├── SwiftChess.xcodeproj           # targets: SwiftChess (app), sjeng (helper)
├── Helper/sjeng/                  # main.c + sandbox-inherit entitlements
├── App/                           # the macOS app's sources
│   ├── ChessApp.swift             # DocumentGroup, Settings, commands (menus)
│   ├── GameDocument.swift         # FileDocument: own JSON, PGN, Chess.app .game
│   ├── GameSession.swift, GameWindow.swift  # per-window board + controller
│   ├── NewGameSheet.swift, GameInfoSheet.swift, GameLogView.swift, SettingsView.swift
│   └── Info.plist, SwiftChess.entitlements, Assets.xcassets (own icon, A6)
├── External/sjeng/                # git submodule at tag 11.2.1
├── Resources/sjeng/               # normal.opn, sjeng.rc from Chess-570.1 (GPL)
├── LICENSE, LICENSES/, NOTICE.md  # §10
├── Docs/SceneKitAPIUsage.md       # what Part B must add to swift-scene
└── Tests/  (ChessCoreTests, ChessEngineTests, ChessGameTests, ChessBoard3DTests)
```

**Rules that keep Part B cheap:**
- `ChessCore`, `ChessEngine` and `ChessGame` import no AppKit, SwiftUI or SceneKit, and CI builds them on Linux from the start.
- `ChessBoard3D` uses SceneKit with the `SCN` names. Every SceneKit API it calls goes into `Docs/SceneKitAPIUsage.md`, so the Linux port knows exactly what swift-scene must provide.
- `GameController` talks to the board through a small protocol (show position, animate move, highlight squares, show arrow, ask for promotion). The board talks back through events (square clicked, piece dropped). No game logic lives in the view.

## 4. Phase A1: the sjeng helper

**Status: done (2026-11-30).**

Changes to `Swift-System-Packages/sjeng`, on `main` and tagged `11.2.1`:
1. **Fix the build with current Swift.** A module map exposes only `sjeng.h`; the generated umbrella module failed because `extvars.h` and `protos.h` don't compile on their own.
2. **Resync `search.c`** with Apple's Chess-570.1, the only file that differed apart from the package's own changes.
3. **Swift tools 5.9:** `sjeng` becomes an `.executableTarget`, and a `sjengTests` target is added. The old `LinuxMain.swift` and `XCTestManifests.swift` are removed.
4. **Replace the template test** with xboard tests that launch the built `sjeng`: an opening move, a reply to a human move, an illegal move, the three variants, `?` interrupting a depth-40 search, and a clean `quit`.
5. **Add `AUTHORS`** from Apple's copy. `LICENSE` is already the GPL v2 text, so no `COPYING` is needed.

In this repo:
- **Submodule:** `External/sjeng`, at tag `11.2.1`.
- **`SwiftChess.xcodeproj`** with two targets:
  - **`sjeng`**, a command-line tool. It compiles `External/sjeng/Sources/CSjeng/*.c` with `Helper/sjeng/main.c`, which calls `sjeng_main`. It is built `-O3` in every configuration so debug builds play at full speed, with the engine's C warnings silenced.
  - **`SwiftChess`**, the app (`com.colemancda.chess`). An "Embed Engine Helper" Copy Files phase signs the tool on copy into `Contents/Helpers/sjeng`.
- **Signing:**
  - Both targets use the hardened runtime and are signed ad hoc ("Sign to Run Locally"), so anyone can build without a team. Developer ID signing belongs to the release step (§9).
  - The helper (`com.colemancda.chess.sjeng`) has `app-sandbox` + `com.apple.security.inherit`. The app has `app-sandbox` + user-selected file read/write.
- **App shell:** a placeholder `App/ChessApp.swift` launches the helper once at start-up, with its working directory in the container's Application Support, and shows the engine's reply. Phase A3 replaces it with `SjengEngine`.

**Verified:**
- The sjeng package tests pass (6 tests).
- `xcodebuild -scheme SwiftChess` builds, and `codesign --verify --deep --strict` passes.
- Running the app, the helper replies with a move from inside the sandbox; its learning files land in `~/Library/Containers/com.colemancda.chess/…/engine`.

## 5. Phase A2: ChessCore and ChessGame

**ChessCore status: standard chess done (2026-11-30).** It's fresh code, not a line-by-line port: Apple's move generator is only pseudo-legal and Chess.app left legality to sjeng, so ChessCore has its own complete rules and uses Apple's code as a reference for conventions and file formats. That makes it plain MIT (§10).
- **Model:**
  - `Piece`/`PieceColor`/`PieceKind`/`Square`/`Variant` follow Apple's numbering: a1 = 0, h8 = 63; king, queen, bishop, knight, rook, pawn.
  - `Move` is a move or a Crazyhouse drop, with xboard coordinate notation (`e7e8q`, `P@e4`). It reads Apple's uppercase promotion letters.
  - `Position` is a value type with no heap storage. It holds the board, side to move, castling and en passant rights, and both clocks.
- **Rules:** `MoveGenerator` produces fully legal moves: castling through or out of check is refused, en passant needs a pawn to capture, and pins are respected. Game-over detection covers checkmate, stalemate, insufficient material, the fifty-move rule and threefold repetition. The en passant square only counts for repetition when a capture is legal.
- **Notation:** FEN read and write; SAN with minimal disambiguation, check and mate marks. The SAN reader also accepts `0-0`, `e8Q` and `!?` marks.
- **`Game`:** the move list, positions, undo, game info and result. It is `Codable` and replays its moves when decoded, so a saved game can't hold an illegal move. Rule draws end the game automatically, since sjeng doesn't claim them.
- **Game files:**
  - `PGN` writes Apple's tag layout (Seven Tag Roster, Site as "City, Country", Time, Variant, plus SetUp/FEN for a custom start) and wraps lines at 79 characters. It reads PGN with comments, variations, glyphs and Apple's `[WhiteType: …]` tags.
  - `GameFile` is the app's own format: JSON with the game, the player kinds and the engine level.
  - Chess.app's `.game` property lists are **imported**, with moves replayed from the start or the saved position.
- **Variants (step 8, done 2026-12-01):** all four, as sjeng and Chess play them:
  - **Crazyhouse:** captured pieces change sides and can be dropped on any empty square, pawns not on the first or last rank. A captured promoted piece is held as a pawn. FEN holds the hand as `[QNp]` after the board and marks promoted pieces with `~`; SAN writes drops as `P@e5`. There is no insufficient-material draw.
  - **Suicide:** captures are compulsory, the king is an ordinary piece (capturable, a promotion choice), and there is no castling and no check. A side with no pieces left wins; with no legal move, the side with fewer pieces wins, as FICS rules it, or it's a draw.
  - **Losers:** normal rules with compulsory captures. A side reduced to its bare king, checkmated or stalemated wins, following Chess's `outcome`.
  - **State:** `Position` carries the variant, the hand (one packed word) and the promoted squares, and stays free of heap storage. New `Outcome` cases: `lostAllPieces`, `stalemateWin`.
  - **Checks:** Suicide's perft matches published antichess counts (20 / 400 / 8,067 / 153,299). Crazyhouse matches chess up to depth 4, as it must. sjeng plays each variant against itself to the end in `ChessEngineTests` (Crazyhouse mate after 27 plies, Suicide and Losers won by losing pieces after 52 and 68). ChessCore accepted every one of its moves and agreed on how each game ended.
- **Tests:** 43 Swift Testing tests, about 1 s in a debug build:
  - **perft** matches published node counts for 7 positions (start to depth 4; Kiwipete, positions 3–6 and mirrored 4 to depth 3–4).
  - **Round-trips:** FEN, SAN for every legal move in three positions, PGN (including the Opera Game) and JSON.
  - **Chess.app import:** property lists shaped as `MBCDocument` writes them.
  - **Rules:** game-over detection.
- **GameController: done (2026-12-01).** It's in the `ChessGame` module (ChessCore + ChessEngine only; Linux-ready). It does the job of `MBCPlayer`, `MBCInteractivePlayer`, `MBCEngine` and the game flow in `MBCController`, written fresh against those.
  - **Players:** all four pairings (`Players`). The engine is launched only when a side needs it, and stopped when a new game no longer does.
  - **Seams:** the board on screen is a `GameDisplay`; `ChessBoardScene` conforms in the app. The engine is an `EngineConnection`; `SjengEngine` conforms. Tests use stand-ins for both.
  - **State machine:** `stopped`, `waitingForHuman`, `engineThinking`, `animating`, `gameOver`. Engine events are handled one at a time on the main actor, so moves never overlap animations.
  - **Engine protocol, as Chess uses it:**
    - After `new` the engine stays in `force` mode, and `go` is sent on its turn.
    - It then keeps playing that colour and answers moves by itself, so `go` is resent only to switch sides, as in Computer vs Computer, after `automaticMoveDelay` (1 s; Chess waits 4 s).
    - Engine output is ignored until it confirms each `new`, as Chess's `fWaitForStart` does.
  - **ChessCore referees every move.** An illegal engine move or an `Illegal move` reply resynchronises the engine (`?`, `new`, settings, `force`, the move list). An engine that dies is restarted, up to three times, and the game replayed.
  - **Take back:** rewinds to the last position where a person is to move: one move between two people, two against the engine. It then resynchronises the engine rather than sending `remove`, which is simpler and can't drift.
  - **Hint:** the engine's latest `ponder` move while a person is to move. sjeng ponders after its own move (`hard`).
  - **Offer draw:** a person always accepts. On sjeng's behalf the offer is accepted when its last evaluation (`post` turns on `tellics whisper d4 +0.25 …` lines, parsed as `EngineEvent.evaluation`) shows it isn't ahead.
  - **Resign:** the person to move, or the only person playing, loses.
  - **Promotion:** a pawn move to the last rank waits in `pendingPromotion` until the app supplies a piece, or cancels and puts the pawn back.
  - **Settings:** `setLevel` changes the depth at once; `file` gives the `GameFile` to save.
  - **In Chess.app, Resign and Offer Draw only applied to Game Center matches.** Here they apply against the engine and between people.
  - **App:** the placeholder app is now a real game against sjeng on the 3D board. It has New Game (all four pairings), Take Back, Hint, Offer Draw, Resign, Flip, strength and style, and a promotion dialog. It shuts the engine down when the window closes. Checked: launched through LaunchServices, it opens its window and runs exactly one engine helper, which exits with the app.
  - **Tests:** 23.
    - **Fake engine (19):** every pairing; the engine as White; ignoring output before the new game is confirmed; resync after an illegal engine move; hints from pondering; take-back against the engine and between people; no take-back of the engine's opening move; draw offers by evaluation; resigning; an engine-declared result; restart after a crash; mate ending the game; new games starting and stopping the engine; promotion and cancelling it; rejecting wrong-side and illegal drops; saving settings.
    - **Real sjeng (4):** four rounds against it; take-back mid-game; sjeng as White; sjeng playing both sides for 16 moves.
- Each file ported line by line from Apple's code starts with a header naming its Apple source (§10).
- **Variants in the game and the app (step 8):**
  - **`GameController`:** `newGame(…, variant:)` sends the variant to the engine. In Crazyhouse a person picks a piece from hand (`selectInHand`) and clicks a square, or drags it (`dropFromHand`); the display shows the drop targets.
  - **Board:** the held pieces stand on a shelf beside the frame at x = 55, as in Chess's Metal view, with a count beside each kind held more than once. They can be clicked or dragged, and a dropped piece slides in from the shelf.
  - **App:** the New Game sheet offers all four variants, each with a one-line summary of its rules. The status text covers the new endings.

**Done when:** all tests pass on macOS, and CI also builds and tests these modules on Linux.

## 6. Phase A3: ChessEngine

**Status: done for standard chess (2026-11-30).** Variant tests come with step 8.

- **`SjengEngine`** is an actor that launches sjeng with swift-subprocess 1.0.2:
  - **Working directory:** `Application Support/<bundle id>/engine`. In the sandbox that is `~/Library/Containers/com.colemancda.chess/Data/Library/Application Support/com.colemancda.chess/engine`. `normal.opn` and `sjeng.rc` (from `Resources/sjeng/`, copied from Chess-570.1) are copied there if missing, as Chess copies them to `~/Library/Application Support/Chess`. sjeng's `.lrn` learning files land there too.
  - **Start-up:** `start()` sends `xboard` and `confirm_moves`, as Chess does.
  - **Commands and events:** `send(_:)` writes commands in order. Each output line arrives on `events` as an `EngineEvent`, and the stream ends with `.exited(status)`.
  - **Stopping:** `stop()` sends `quit`, closes stdin, and terminates the process if it hasn't exited within 5 seconds.
  - **SIGPIPE:** the app ignores it, so a write to an engine that just died fails instead of ending the app. swift-subprocess doesn't guard against it.
- **`EngineEvent`** parses the `MBCEngineCommands.l` rules: `move` (including drops), `ponder`, `Legal move`, `Illegal move`, `pong`, `tellics set 1 Sjeng` (new game), and `1-0` / `0-1` / `1/2-1/2` with their reason. Any other line is `.output`.
- **`EngineCommand`** covers what `MBCEngine` sends (`xboard`, `confirm_moves`, `new`, `variant`, `force`, `go`, moves, `remove`, `undo`, `?` without a newline, `sd`, `setboard`), plus `ping`, `hard`/`easy` and `quit`.
- **sjeng has no `hint` or `draw` command.** Chess's hint is the engine's latest `ponder` move, and draw offers have to be decided by `GameController` (step 5), not the engine.
- **`EngineLocator`** checks `SJENG_PATH` first (to try another engine build), then `Contents/Helpers/sjeng`, then `libexec/sjeng` beside the executable, then `PATH`, then `/usr/games/sjeng`.
- **`EngineLevel`** copies `movesForTime`: levels 1–10 → depth 1–10, 11 → 20, 12 → 30. It also copies `secondsForTime`, the times Chess shows on the slider.
- **App:** the placeholder app now runs its check through `SjengEngine`, with the book and config bundled as resources. `SwiftChess.xcodeproj` references the repository's own Swift package for `ChessEngine`.
- **Tests:** 17 tests, about 1 s, stable over repeated runs:
  - **Real engine:** the test target depends on the submodule's `sjeng` executable product, so `swift test` builds sjeng and runs it as a separate process. Nothing links its code.
  - **Coverage:** an opening move; confirming and answering a human move; rejecting an illegal move; `ping`; 20 plies of engine-vs-engine play checked move by move with ChessCore; `?` interrupting a depth-30 search; quit with exit status 0; starting twice failing; and the book and config loading, then a restart in the same directory.
- **`GameController` (step 5) now handles:** resync on any disagreement, restarting a dead engine, and one engine per game, stopped when the window closes.
- **Added in step 5:** `EngineCommand.post` and `EngineEvent.evaluation`, for the engine's score. `SjengEngine.stop()` has no default argument any more, so it can satisfy `EngineConnection`.

## 7. Phase A4: SceneKit board

**Status: done (2026-11-30), except the Crazyhouse reserve (step 8), accessibility (step 9) and floor reflections.**
- **What it does:** `ChessBoardScene` draws Chess's board, pieces and lighting in three styles, from Chess's own meshes and textures. It shows a `Position`, animates moves, and draws the overlays: selection ring, target dots and capture rings, check ring, a last-move arrow, a pulsing hint arrow, and edge notation that follows the viewer's side. `CameraRig` orbits and zooms within Chess's limits. `ChessBoardView` is the SwiftUI view: click, drag a piece, drag elsewhere to orbit, scroll or pinch to zoom.
- **What changed from the plan below:**
  - **Asset location:** the assets live in `Sources/ChessBoard3D/Resources` as SwiftPM resources, not in a top-level `Resources/`. Xcode embeds them as `swift-chess_ChessBoard3D.bundle`. `LICENSES/Apple-Sample-Code.txt` carries Apple's licence text for them.
  - **Mesh loading:** meshes are read with **ModelIO** (`MDLAsset` → `SCNGeometry(mdlMesh:)`), as Chess's own loader does. SceneKit's USD import keeps `.polygon` elements, which render but which SceneKit's hit testing skips.
  - **Picking:** pieces are hit-tested against their meshes. Squares come from intersecting the ray with the plane y = 0, since the board mesh doesn't hit-test cleanly.
  - **Edge notation:** cut from Chess's `MTL/Digit Grid/DigitGrid.png` atlas, not `Lettering.png`.
  - **Selection:** the ring is `MTL/Piece Selection/PieceSelection.png`.
  - **Arrows:** flat `SCNShape`s, not Chess's stretched arrow textures.
  - **Contact shadows:** drawn with a generated radial gradient on Chess's shadow-disk mesh.
  - **Animation timing:** `animate(_:)` waits for the duration rather than for SceneKit action completion, because actions only advance while a view renders.
  - **Not yet:** `SCNFloor` reflections; the ground is Chess's `BoardShadow.jpg` plane.
- **App:** the placeholder app is now a two-player board, with moves checked by ChessCore. It has New Game, Undo, Flip Board, style and edge-notation controls. Promotions become queens until the picker (A5). `GameController` (step 5) replaces this with real players and the engine.
- **SceneKit inventory:** `Docs/SceneKitAPIUsage.md` lists every SceneKit, ModelIO and AppKit graphics API the module uses, for Part B.
- **Tests:** 27 tests, about 1 s:
  - **Meshes:** sizes match the table below, every mesh is triangles, geometry is shared.
  - **Textures:** present for every style.
  - **Board math:** every square round-trips through the layout.
  - **Animation:** a move, castling, en passant and promotion each end in the right position.
  - **Picking:** squares, pieces and the frame through an offscreen `SCNView`; the ray-plane picking inverts the projection.
  - **Input:** clicks, drags and drops, and off-board orbiting, through the real view with synthetic mouse events.
  - **Snapshots:** offscreen renders of each style, and of the overlays from Black's side, written to `$TMPDIR/ChessBoard3DSnapshots`.

### Meshes
I loaded every Chess mesh with SceneKit:

| File | Mesh node | Vertices | Bounds (units) | Extra nodes to drop |
|---|---|---|---|---|
| `king.usdc` | `king/king` | 1,621 | r 4.06, h 21.0 | `_materials` |
| `queen.usdc` | `queen/queen` | 1,910 | r 4.32, h 19.0 | `Camera`, `Light` |
| `bishop.usdc` | `bishop/bishop` | 1,361 | r 3.46, h 16.2 | `_materials`, `Camera`, `Light` |
| `knight.usdc` | `knight/knight` | 1,662 | r 3.85, h 15.3, faces +z | — |
| `rook.usdc` | `rook/rook` | 1,148 | r 3.38, h 11.5 | `Camera` |
| `pawn.usdc` | `pawn/pawn` | 1,315 | r 3.09, h 11.1 | `Camera`, `Light` |
| `board.usdc` | `Board/Board` | 36 | 100 × 4 × 100, top face at y = 0 | `Camera`, `Light` |
| `shadowDisk.usdc` | `Cylinder/Cylinder_003` | 258 | 2 × 2 × 0.1 disc in XY | `Camera`, `Light` |

- Every mesh is Y-up with its origin at the centre of its base, and has position, normal and UV data.
- `MeshLibrary` loads each file once with `SCNScene(url:)`, finds the mesh node **by name** and keeps its `SCNGeometry`.
- White and black each get a `geometry.copy()` with their own materials; the vertex data is shared. A test checks names and bounds.

### Layout (from `MBCBoardCommon.h` and `MBCRenderable.mm`)
- `kBoardRadius = 40` gives 8 squares of 10 units, from −40 to +40. `kBorderWidthMTL = 10` adds a frame out to ±50, matching `board.usdc`.
- The centre of a square is `x = (file − 3.5) × 10`, `z = (3.5 − rank) × 10` on y = 0. Pieces sit there unscaled.
- The black knight and the white bishop are turned 180° about Y.
- Crazyhouse pieces in hand stand in two rows beside each player's side of the frame, with a count label when there's more than one of a kind.

### Materials and lighting
- `lightingModel = .physicallyBased`, with maps put together as `MBCMetalMaterials.mm` does:
  - **Base colour:** `MTL/PiecesWhite|PiecesBlack/<colour>Piece<Style>.jpg`; the board gets `MTL/Board/Board<Style>.jpg` (2048², squares and frame included).
  - **Normal:** `MTL/Piece PBR Maps/<piece>N.jpg`.
  - **Roughness:** `<piece>R_AO.jpg` with `textureComponents = .red`, and `intensity` 0.8 as Chess's shader scales it. **AO:** the same image with `textureComponents = .green`.
  - **Plist values:** metalness and the roughness/AO values without a map come from `Styles/<style>/Piece.plist` and `Board.plist`.
- **Lighting:**
  - A directional key light with soft shadows (`shadowMode = .deferred`).
  - `scene.lightingEnvironment.contents = irradiance.png`.
  - Board reflections from `Board.plist`'s `Reflectivity`, through an `SCNFloor` at y = 0 under the board.
  - A `shadowDisk` under each piece, for contact shadows.

### Overlays
- **Squares:** selection (`selected_piece_texture.png`), legal targets, the king in check, and a drag target. These are quads floated about 0.05 above y = 0.
- **Hint and last-move arrows:** flat arrow meshes built in code, in the colours and transparency of `MBCShadersArrow.metal`. The hint arrow pulses, as Chess's does.
- **Edge notation:** file and rank letters from `Lettering.png` on the frame, shown or hidden from the View menu.

### Camera, input, animation
- **Camera:**
  - A pivot node with the camera at (azimuth, elevation, distance), clamped to `MBCMetalCamera.mm`'s limits.
  - Dragging outside the board orbits; scroll or pinch zooms.
  - With two humans, the camera turns to the side to move.
- **Input:**
  - `SCNView.hitTest` with category masks for pieces, the board and the reserve. A board hit's local point gives the file and rank.
  - Click-click and drag-and-drop both work; a dragged piece follows the ray where it meets the board plane.
  - The promotion picker is a SwiftUI popover.
- **Animation:**
  - A move slides the piece with `SCNAction.move(to:)` over about 0.25 s; the knight lifts in an arc.
  - Captures fade out. Castling moves the rook, en passant removes the passed pawn, and drops come in from the reserve.
  - After undo or opening a document, the scene is rebuilt from `Position`.

### Accessibility

**Status: done (2026-12-01).** Implemented in `ChessBoard3D/BoardAccessibility.swift`:
- **Elements:** the board view is a "Chess board" group of 64 button elements. They are ordered as the viewer sees them: a8 to h1 from White's side, h1 to a8 from Black's.
- **Labels:** each names its square and piece ("e2, white pawn", "e4, empty") and its state: selected, a possible move or capture, or in check.
- **Frames:** each covers the square's projection on screen, so the frames move with the camera.
- **Pressing** an element acts as a click.
- **Crazyhouse:** each held kind is an element too ("white pawn in hand, 2").
- **Announcements:** every animated move, the engine's included, is described to VoiceOver as it happens ("Black knight from b8 to c6, check", "White castles kingside", "White drops a knight on f6"), through `Position.spokenDescription(of:)`.
- **Tests:** 6, covering order, labels, pressing, frames, held pieces and the descriptions.
- **Not tried with VoiceOver itself:** that still needs a person, along with the app's other untried interactions.
- The `SCNView` exposes 64 accessibility elements, one per square. Each has a label ("e4, white knight") and a frame projected from the square's corners.
- Pressing a square selects it, then moves to it, as `MBCBoardMTLViewAccessibility` does.

**Done when:** snapshot tests render the start position in each style, input tests map known view points to the right squares, and a VoiceOver pass can play a full game.

## 8. Phase A5: The macOS app

**Status: done (2026-12-01), except the app's own icon and the About box's licences (both A6), VoiceOver (step 9) and the variants (step 8).**

- **Documents:** SwiftUI `DocumentGroup` with a value-type `FileDocument` (`GameDocument`); each window writes `GameController.file` back into it on every change.
  - **Own type:** `com.colemancda.chess.game` (`.chessgame`, JSON `GameFile`), exported in `App/Info.plist`.
  - **PGN:** read and written. Save As offers it as a format. Player kinds travel as `WhiteType`/`BlackType` tags (`GameFile.pgn()` / `GameFile(pgn:)` in ChessCore).
  - **Chess.app `.game` files:** opened, but not saved in that format.
  - **Type identifiers:** PGN and `.game` are declared as *imported* types under the identifiers Chess.app owns (`com.apple.chess.pgn`, `com.apple.chess.game`), as §10 requires.
  - **For free:** autosave, versions, Open Recent and the edited state come with `DocumentGroup`.
  - **New documents:** a game against the computer, stamped with the date and time and the "Casual Game" event, as Chess does.
- **Window (`GameWindow`):** the board, with the **Game Log** inspector beside it (players, event, SAN moves two to a row from the game's own move number, result). The status shows in the window subtitle. The toolbar has New Game, Take Back, Hint, Flip Board and Game Log. The promotion dialog is a confirmation dialog.
- **Sessions:** each window has a `GameSession` (board + controller + window state) and its own engine, stopped when the window closes. The camera faces the person playing; between two people it can turn to the side to move after each move.
- **Menus** (Chess's `MainMenu.xib`), through a focused-scene value:
  - **File:** New Game… (⇧⌘N) and Edit Game Info… (⌘I), beside `DocumentGroup`'s New/Open/Save.
  - **Edit:** Take Back Move replaces Undo (⌘Z).
  - **Moves:** Take Back Move, Show Hint (⇧⌘H), Show Last Move (a toggle for the arrow, ⇧⌘L), Offer Draw, Resign.
  - **View:** Game Log (⌥⌘L), Edge Notation, Floating Board, Flip Board (⌥⌘F).
- **Sheets:**
  - **New Game:** the four pairings, the 1–12 strength slider ("Faster" to "Stronger", with the depth and Chess's approximate seconds), and the variant picker, with Crazyhouse/Suicide/Losers shown but not selectable until step 8.
  - **Game Info:** Event, City, Country, White, Black (`GameController.setInfo`).
- **Settings:** board style and piece style separately (`ChessBoardScene.pieceStyle`), edge notation, and turning the board between two people. Open windows pick up changes at once. The default strength is the last one chosen.
- **Floating board:** the window's level is set to `.floating`, as `MBCFloatingBoardWindow` does.
- **App sandbox** on, with user-selected file read/write; the `sjeng` helper inherits it.
- **Checked:** the app builds without warnings, and `Info.plist` declares the three types. Opening a `.pgn` and a Chess.app `.game` through LaunchServices opened two document windows, each with its own engine. Both engines exit when the app quits. The document formats are covered by ChessCore's tests (45 now, including the PGN round trip with player kinds and Chess.app's `[BlackType: …]` tag).
- **Not checked:** clicking through menus, sheets and saving. Screen access wasn't available, so these still need a person to try them.

## 9. Phase A6: Verification and release

**Status (2026-12-01):** notices, About box and CI are done. The icon and the signed release wait on decisions and credentials only the project's owner has.
- **Done:**
  - **Notices:** `NOTICE.md` lists the MIT, Apple Sample Code and GPL parts file by file. `LICENSES/GPL-2.0.txt` sits beside `LICENSES/Apple-Sample-Code.txt`, and the README has a Licences section.
  - **About box:** the standard About panel shows `App/Credits.html` (licences, the sjeng 11.2.1 source link, and that the app is not affiliated with Apple) and an `NSHumanReadableCopyright` line.
  - **CI:** `.github/workflows/ci.yml` runs `swift test` and the app build on `macos-26`, and `swift test` in the `swift:6.2-noble` container on Linux. Snapshot tests skip where there is no Metal device.
  - **The first CI run failed in sjeng, so the engine moved to tag `11.2.2`:**
    - **macOS (Xcode 26.6):** SwiftPM renames a testable executable's entry point to `<target>_main`, which for the target `sjeng` collided with the engine's own `sjeng_main`. The target is now `SjengCommand`; the product and binary are still `sjeng`.
    - **Linux:** three macOS-only assumptions. `<machine/endian.h>` is now portable. The ndbm binary opening book is stubbed out where `ndbm.h` is missing; the text book still works. Duplicate global definitions that only macOS's linker merged are now single definitions.
  - **The second run found two more problems:**
    - **Linux x86_64:** sjeng's `floorf` needs `libm`, which arm64 never calls. sjeng 11.2.3 links it on Linux.
    - **macOS:** CI's SwiftPM uses the older "native" build system, whose resource bundle is flat. `ChessResources` now finds the copied folder in either layout, and the board tests pass with `--build-system native` locally.
  - **Linux checked locally:** in Docker (`swift:6.4-trixie`, arm64) the whole package passes: ChessGame 26, ChessEngine 18 (real sjeng games and the variant self-play), ChessCore 64, and ChessBoard3D's 4 non-SceneKit tests.
  - **App icon:** drawn in code by `Scripts/make-icon.swift`: a walnut tile, a wooden board in perspective and an ivory pawn, with no Chess artwork and no SF Symbols. Re-run it to regenerate `App/Assets.xcassets/AppIcon.appiconset`, all ten macOS sizes. It reads down to 16 px.
- **Still open:**
  - **The release build:** archive with Developer ID, notarise and staple, then check that the helper runs in the sandbox on a clean Mac. This needs the owner's team and credentials.
  - **Manual checks** of the interactions no test reaches: menus, sheets, saving, VoiceOver.
- **Project maintenance:** the script that generated `SwiftChess.xcodeproj` is gone, so the project is now edited in Xcode or by hand like any other.

- **Unit tests** for every module. CI runs everything on macOS 15 and builds and tests `ChessCore`, `ChessEngine` and `ChessGame` on Debian 13 from the start.
- **Manual checklist:**
  - Each player pairing, each variant and each style.
  - Castling, en passant, promotion, Crazyhouse drops, checkmate, stalemate, a draw offer, resigning, take back and hints.
  - Save and reopen as the app's own format and as PGN; import a Chess.app `.game`.
  - Floating board, full screen, and a game played with VoiceOver.
- **Release build:** archive, sign with Developer ID, notarise, and staple. Check that `Contents/Helpers/sjeng` is signed and runs in the sandbox on a clean Mac.

## 10. Licensing and notices

The project is open source and stays MIT.

| Part | Licence | What this project does |
|---|---|---|
| Code written for this project | **MIT** (`LICENSE`) | Normal |
| Swift ports of Apple's Chess source, where code is translated rather than rewritten (likely `MBCEngine`, `MBCPlayer`, `MBCInteractivePlayer`, `MBCController` game flow, accessibility, camera limits). `ChessCore` is not one: it's written fresh, with Apple's code as a reference for formats only | **Apple Sample Code License**: you may use, modify and redistribute; it doesn't grant sublicensing, so these files stay under Apple's terms alongside MIT | Each file's header names its Apple source; `LICENSES/Apple-Sample-Code.txt` carries Apple's text |
| Assets copied from Chess (`Resources/Meshes`, `Resources/MTL`, `Styles` plists, the PNGs) | **Apple Sample Code License** (Chess's README: everything outside `sjeng/`) | Listed in `NOTICE.md`; paths kept as in Chess-570.1 |
| sjeng engine | **GPL v2** | A separate program, run as a helper process and spoken to over the public xboard protocol. Not linked |

Rules that follow from it:
- **No Apple branding:**
  - The app has its own name, icon and type identifiers.
  - Don't use Chess's icon (`AppIcon.icon`, `Resources/Icons`), "Apple Chess" in marketing, or `com.apple.chess.*` as exported types.
  - Importing Chess.app's `.game` files is fine; declare their type as *imported*, not exported.
  - Saying factually in `NOTICE.md` that the app is derived from Apple's Chess is fine.
- **No glChess code.** Chess's README says some files came from glChess (GPL), with Apple holding permission to relicense them. Those are `MBCBoardViewModels.mm`, `MBCBoardViewDraw.mm` and `MBCBoardViewTextures.mm`, the old OpenGL renderer. This project doesn't port them; that permission was Apple's and doesn't pass to you.
- **Keep the engine separate.** Nothing in the app links `CSjeng` or the sjeng package's libraries. The helper is its own target with its own `main`, and the app talks to it only through the xboard text protocol. That keeps sjeng a separate work, so the MIT frontend doesn't become GPL.
- **GPL duties when shipping the helper:**
  - Include `LICENSES/GPL-2.0.txt`.
  - Make the corresponding source available: the pinned sjeng tag, linked from `NOTICE.md` and About, kept available.
  - Add no extra restrictions on sjeng.
- **Files:**
  - `LICENSE` stays MIT.
  - `LICENSES/` holds `Apple-Sample-Code.txt` and `GPL-2.0.txt`.
  - `NOTICE.md` lists the Apple-derived sources, the copied assets with their Chess-570.1 paths, and the sjeng source URL and tag.
  - The README has a "Licences" section pointing at these.

This is the usual reading of these licences, not legal advice.

## 11. Order of work (Part A)

| Step | Phase | Rough size | Depends on |
|---|---|---|---|
| 1 | A1 sjeng: build fix, resync, tests, tag; helper target in Xcode (**done**) | S | — |
| 2 | A2 ChessCore (standard chess) + perft (**done**) | M | — |
| 3 | A4 assets, MeshLibrary, Materials, a static board in a SceneKit view (**done**) | S–M | — |
| 4 | A3 ChessEngine (**done**) | S | 1, 2 |
| 5 | A2 ChessGame: GameController, hints, draws, resign, undo (**done**) | M | 2, 4 |
| 6 | A4 board input, animation, overlays, arrows, camera (**done**; hooking it to `GameController` is part of step 5) | M | 3 |
| 7 | A5 app: documents, PGN, menus, sheets, settings, game log, floating board (**done**; icon and About in A6) | M–L | 5, 6 |
| 8 | A2 + A4 variants: Crazyhouse, Suicide, Losers, reserve UI (**done**) | M | 7 |
| 9 | A4 accessibility (**done**) | S–M | 6 |
| 10 | A6 verification, notices, release build (notices, About, CI and icon **done**; signed release open) | S–M | all |

Steps 1, 2 and 3 don't depend on each other and can run in parallel. Standard chess is playable end to end after step 7; steps 8 and 9 complete the feature list.

## 12. Part B (after the MVP): Linux

**Superseded by [PLAN-Linux.md](PLAN-Linux.md),** which builds on swift-scene and Cacao and adds a PortMaster port. The notes below are kept for history.

The plan is to reuse everything except the macOS app target, and to add what's missing to swift-scene rather than working around it here.

- **Already portable:** `ChessCore`, `ChessEngine` and `ChessGame`, which CI builds on Linux from Part A on.
- **Missing in swift-scene** (from reading it on 2026-11-30); `Docs/SceneKitAPIUsage.md` keeps the full list:
  - `hitTest` on the view.
  - `textureComponents` on material properties.
  - Shadow maps in the GL backend.
  - `lightingEnvironment` (image-based lighting).
  - `SCNFloor` reflections.
  - An NSView-like host with accessibility.
  - SceneKit's `SCN` names, or a thin shim mapping them to `Scene`/`Node`.
- **What swift-scene already covers:** its `SceneGraph` (nodes, actions, PBR materials), `SceneUSD` (USDC import) and `SceneSDL` (SDL3 window) cover the rest. Its USDC reader needs checking against the mesh table in §7.
- **App shell:** an SDL3 executable in place of SwiftUI. Menus become keyboard shortcuts and an in-scene HUD. Documents become `--open file.pgn`, with autosave to `$XDG_DATA_HOME`.
- **Engine:** the bundled `libexec/sjeng` built from the same submodule, or Debian's `apt install sjeng` (11.2, `/usr/games/sjeng`, in Debian main through trixie and sid) as a fallback or a `.deb` dependency. Homebrew and MacPorts have no sjeng, and Buildroot has no package.
- **Packaging:** a tarball and an optional `.deb`, with the same `LICENSES/` and `NOTICE.md`.

## 13. Risks

- **SceneKit is deprecated.** Apple deprecated it at WWDC 2025 in favour of RealityKit. It still works on macOS 15 and later. Keeping SceneKit inside `ChessBoard3D` behind the board protocol limits the cost of a later move, whether to RealityKit or to swift-scene on macOS too.
- **Asset drift.** The USDC files include stray cameras and lights, and later Chess releases may rename nodes. `MeshLibrary` looks up nodes by name, and its test checks names and bounds.
- **Normal maps.** Chess's shader uses its own tangent setup (ModelIO adds tangents in `MBCMeshLoader.mm`). If the normal maps look inverted or seamed in SceneKit, flip their green channel once in a small asset script, or drop them; the meshes look fine without.
- **sjeng's Suicide and Losers endgames are slow.** It switches to a proof-number search that ignores the depth limit, so a move can take tens of seconds there whatever the strength setting. The engine tests show it; a person playing those variants will feel it. A time limit per move (sjeng's `st`) is the likely fix.
- **Engine and draws.** sjeng's handling of draw offers and the variants is older and less exercised than its standard play. The engine-vs-engine variant tests and a fake-engine GameController test cover the app's side. Engine misbehaviour is reported upstream to the sjeng package.
- **Sandboxed helper.** The helper must be signed with `com.apple.security.inherit` and must only write inside the container. The release check in §9 runs it in the sandbox on a clean Mac.

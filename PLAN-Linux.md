# Linux port plan

The goal is SwiftChess on Linux, on the `feature/linux` branch, and then as a [PortMaster](https://portmaster.games) port for Linux handhelds. The handheld it is tested on is the **Retroid Pocket 5**, running ROCKNIX. The engine is **sjeng** everywhere on Linux, as on the Mac.

- **The board:** [PureSwift/swift-scene](https://github.com/PureSwift/swift-scene) draws it in place of SceneKit.
- **The app:** [PureSwift/Cacao](https://github.com/PureSwift/Cacao)'s SwiftUI, drawn with SDL3, runs it in place of Apple's SwiftUI.
- **Builds:** the Static Linux SDK for `x86_64` and `aarch64`.

This replaces Part B (§12) of [PLAN.md](PLAN.md). Here, as in Part B, **what swift-scene or Cacao lacks is added there first**, upstream, and is not worked around in this repository.

The branch starts from `ios-port`. It needs the `EngineConnection` seam in `ChessEngine` and the platform split in `ChessBoard3D` and the app, both of which are on that branch.

## Where things stand (read on 2026-12-02)

| Area | Today | What changes |
|---|---|---|
| `ChessCore`, `ChessEngine`, `ChessGame`, `ChessSearch` | Build and pass on Linux (CI, `swift:6.2-noble`) | The toolchain moves to Swift 6.4, which Cacao and swift-scene need |
| `ChessBoard3D` | SceneKit only; builds empty on Linux | Builds on swift-scene, with a Cacao host view |
| App (`App/`) | Built only by `SwiftChess.xcodeproj`, with macOS and iOS branches | Also built by a SwiftPM executable on Linux, with a Linux branch |
| sjeng | Builds on Linux (11.2.3), run with swift-subprocess | Built static and bundled as a separate program, on the desktop and on PortMaster |

### swift-scene (master `cb18ca1`)

**Already there:**
- **`SceneGraph`:** `Scene`, `Node`, `Material`, `Light`, `Camera`, `Action` and the primitives. It covers almost the whole node API the board uses: position, Euler angles, scale, opacity, `isHidden`, `categoryBitMask`, `look(at:up:)`, child nodes and `clone()`.
- **Actions:** `move`, `fadeIn`/`fadeOut`/`fadeOpacity`, `customAction`, `wait`, `sequence`, `repeatForever` and `removeFromParent`, with `.easeInEaseOut`, keys, completions and `removeAllActions`.
- **Materials:** physically based, with diffuse, normal, metalness, roughness and ambient-occlusion maps, `contentsTransform`, clamp wrapping, `isDoubleSided`, `writesToDepthBuffer` and blend modes, including `multiply`.
- **Lights and camera:** directional, spot and omni lights with attenuation and spot angles; field of view, projection direction, `zNear` and `zFar`.
- **`SceneUSD`:** reads USDC (Crate) and USDZ in pure Swift.
- **`SceneSDL`:** an SDL3 window with an OpenGL 3.3 Core or ES 3.0 context, and `OpenGLRenderer`, which draws in any current GL context. It loads GL through `SDL_GL_GetProcAddress`, so it links no GL library.
- **Picking:** `Scene.hitTest(_ ray:)`, nearest first.

**Missing** for the uses listed in [Docs/SceneKitAPIUsage.md](Docs/SceneKitAPIUsage.md):

| Gap | Board feature that needs it |
|---|---|
| A `SceneKit` module with the `SCN` names, over `SceneGraph` (as `USDKit` is over `SceneUSD`); empty on Apple platforms | `ChessBoard3D` compiles unchanged |
| `MaterialProperty.textureComponents`: choose the channel a scalar map is read from. The GL shader reads roughness from G, as glTF does, and occlusion from R | Chess's `R_AO` maps: roughness in R, occlusion in G |
| Shadow maps for directional and spot lights: `shadowMapSize`, `shadowSampleCount`/`shadowRadius` (PCF), `shadowColor`, the orthographic shadow projection and `Node.castsShadow` | The board's soft shadows |
| `Scene.lightingEnvironment`: image-based lighting from a cube map, including a vertical 1×6 strip | Lighting from `irradiance.png` |
| `Node.renderingOrder` | Contact shadows and decals drawn after the board |
| `SCNShape`: a flat or extruded 2D path, triangulated with `SceneCore`'s `Triangulation` | Move arrows |
| Point picking on a renderer or view: `hitTest(point, options:)` (category mask, closest, ignore hidden), `projectPoint` and `unprojectPoint` | Picking pieces and squares, dragging |
| Camera `wantsHDR` and exposure: tone mapping, with exposure adaptation optional | Chess's look; without it, highlights clip |
| Offscreen rendering: a GL framebuffer with MSAA, read back as RGBA, or exported as a dma-buf | Showing the board inside Cacao, and snapshot tests |
| A Model I/O-style mesh path, or `SceneUSD` checked against `MeshLibrary`: triangles not polygons, node names, normals, UVs and tangents | Loading Chess's `.usdc` meshes |

### Cacao (develop `0074c0c`)

**Already there:**
- **The SwiftUI API:** a `SwiftUI` module re-exports it on Linux, so `import SwiftUI` compiles unchanged.
- **Every view and modifier the app uses except three:** sheets, `confirmationDialog`, toolbars, `Settings`, `@AppStorage`, `Toggle`, `Slider`, `Picker`, `Menu`, `TextField`, `Form`, `LabeledContent`, `NavigationStack`, `ScrollViewReader`, `keyboardShortcut` and the accessibility modifiers.
- **The board's way in:** `ExternalSurfaceView`, with `onInput`, shows frames drawn outside Cacao, published from any thread as pixels or dma-bufs. Pointer, touch, scroll and key input go back to the frame's producer.

**Missing or partial:**

| Gap | Status | App feature that needs it |
|---|---|---|
| `DocumentGroup`, `FileDocument` | Partial: New, Open, Save and Save As | Open Recent and autosave; check against `GameDocument` |
| `commands`, `CommandMenu`, `CommandGroup` | Partial: shortcuts work; on Linux the menus are served over D-Bus | Game, Move and View menus. In-window menus are needed where no desktop shows global menus, as on PortMaster |
| `inspector` | Missing | The move log beside the board |
| `focusedSceneValue`, `@FocusedValue` | Missing | Menu commands reaching the front window's game |
| Gamepad focus navigation | Missing | PortMaster without gptokeyb (L6) |

## Phases

### L0: spikes — the build and the GPU (S–M)

The Static Linux SDK links everything statically against musl. A fully static musl program cannot `dlopen`, and SDL3 loads its video drivers that way: X11, Wayland, KMSDRM, and EGL, GL, GLES and Vulkan from the system's Mesa or `libmali`. **This step must settle whether a static binary can open a GL window at all, before anything else is built on it.**

- **Hello-world spikes,** one for each target (`x86_64` and `aarch64` musl):
  - an SDL3 window with a GLES 3.0 context that clears the screen;
  - swift-scene's `scene-viewer` drawing one of Chess's meshes;
  - Cacao's `CacaoDemo`.

  SDL3, Cairo, fontconfig, FreeType and HarfBuzz are built static for musl.
- **Where to try them:**
  - Debian 13 under X11 and Wayland, with Mesa;
  - the Retroid Pocket 5 under ROCKNIX: KMSDRM, with Mesa's Freedreno driver for its Adreno 650.
- **sjeng:** also build it with the same SDK for both architectures, and check that swift-subprocess launches it and talks to it.
- **If static musl can't reach the GPU,** fall back to one of these, in order:
  1. **SDK `-static-stdlib` on glibc:** build with Swift's Linux SDK and `-static-stdlib`, against an old sysroot (for example Debian 11, glibc 2.31). Swift and every library we build are static; glibc, libdl and the GPU stack stay dynamic. This is what PortMaster's `min_glibc` field expects.
  2. **Static musl with a dynamic loader shim:** most likely not worth it.

  Write the decision and its measurements into this plan.
- **The SDK:** pin one Swift 6.4 toolchain and its matching Static Linux SDK. Record both in a script, `Scripts/linux-sdk.sh`, which installs them.

**Done when:** the decision is recorded, and the spike window shows on Debian `x86_64` and on the Retroid Pocket 5, built by the chosen method, and sjeng answers a move on both.

### L1: the package on Linux with Swift 6.4 (S)

- **`Package.swift`:** `swift-tools-version: 6.4`. Add `swift-scene` (`SceneGraph`, `SceneUSD`, `SceneSDL`, and the new `SceneKit` module) and `Cacao` (`CacaoSDL`, `SwiftUI`) as Linux-only dependencies, so the Apple builds don't change.
- **A `SwiftChess` executable target for Linux,** built from `App/`:
  - Xcode keeps building the Mac and iOS apps from the same sources.
  - On Apple platforms the target builds empty, or the manifest excludes it.
- **CI:** the Linux job moves to a Swift 6.4 image. It cross-compiles with the Static Linux SDK (or the L0 fallback) for both architectures from one `x86_64` runner, and runs `swift test` natively.
- **Done when:** `swift build --swift-sdk <x86_64 and aarch64>` succeeds with `ChessBoard3D` and the app still empty on Linux, and CI is green on every job.

### L2: swift-scene, the missing pieces (L, upstream)

**Prerequisite for L3.** Each item is its own pull request to PureSwift/swift-scene, with tests. Where SceneKit is available, a test also compares against SceneKit, as `SceneUSDTests` already does. In order of need:

1. **`SceneKit` compatibility module:**
   - The `SCN` names and value types (`SCNVector3`, `SCNMatrix4`, the `SCNNode`, `SCNMaterial` and `SCNAction` methods), each mapped onto `SceneGraph`.
   - The surface is exactly what [SceneKitAPIUsage.md](Docs/SceneKitAPIUsage.md) lists, no more.
   - `Color` and `BezierPath` stand-ins where SceneKit takes `NSColor` or `NSBezierPath`.
2. **Mesh loading:**
   - Load the `.usdc` files in `Sources/ChessBoard3D/Resources/Meshes` through `SceneUSD`.
   - Check node names, bounds, triangles, normals, UVs and tangents against `MeshLibraryTests`.
   - Add `SCNGeometry(mdlMesh:)`'s equivalent, or have `MeshLibrary` read `SceneUSD` directly on Linux, whichever is the smaller change.
3. **Material channels:** `textureComponents`, so roughness and occlusion each come from their own channel of one texture.
4. **Point picking and projection:**
   - `hitTest(_ point:options:)` with a category mask, closest-only and ignore-hidden.
   - `projectPoint` and `unprojectPoint`.
5. **`renderingOrder`** and per-node `castsShadow`.
6. **`SCNShape`:** a flat or extruded path.
7. **Shadow maps** in `OpenGLRenderer`, for directional and spot lights, with PCF soft edges:
   - Must run on GLES 3.0.
   - A quality setting chooses the map size, from 1024 to 2048.
8. **Image-based lighting:**
   - Diffuse irradiance from the cube strip.
   - Specular from prefiltered mipmaps, with a GLES 3.0 path.
9. **HDR and tone mapping:** `wantsHDR`, exposure, and a float or half-float target with a resolve pass, plus an LDR path for GPUs that can't render to half floats.
10. **Offscreen target:**
    - An FBO with MSAA, and a read-back of RGBA for `ExternalSurface.Frame`.
    - Later, a dma-buf export, so frames reach Cacao without a copy.
    - Headless rendering through EGL surfaceless (Mesa llvmpipe) for CI snapshot tests.

**Done when:**
- each item is merged upstream;
- this repository pins the swift-scene revision that has them all;
- `Docs/SceneKitAPIUsage.md` marks each API as covered.

### L3: the board on swift-scene and Cacao (M)

- **`ChessBoard3D` builds on Linux** through the `SceneKit` module from L2. `#if canImport(SceneKit)` no longer empties it.
  - The `NSColor`, `UIColor` and `NSBezierPath` uses in `BoardScene` and `Materials` go through `Platform.swift`'s typealiases, as they do for iOS.
- **`BoardSceneView+Cacao.swift`, a third host beside AppKit and UIKit:**
  - **Rendering:** draws the scene with `OpenGLRenderer` into the L2 offscreen target, on a render thread with its own GL context, and publishes each frame to an `ExternalSurface`. It draws continuously only while actions run; otherwise only when the scene changes.
  - **Pointer:** `onInput` maps the pointer to `BoardPicking`: click selects, drag moves a piece, drag off the pieces or the right button orbits.
  - **Scroll and pinch** zoom through `CameraRig`.
  - **Touch** behaves as on iOS.
- **`ChessBoardView` on Linux:** a SwiftUI view wrapping `ExternalSurfaceView`, with the same `BoardInteraction`.
- **Keyboard play,** new on every platform and needed for PortMaster:
  - Arrow keys move a square cursor drawn on the board.
  - Return selects or drops.
  - Escape cancels.
  - VoiceOver on Apple platforms also gains from this.
- **Accessibility:** the AT-SPI equivalents of `BoardAccessibility`'s square elements, through Cacao's accessibility tree where it can carry them. Otherwise a follow-up, recorded here.
- **Tests:**
  - The existing `ChessBoard3DTests` run on Linux.
  - Snapshot tests render the opening position headless and compare it, within a tolerance, with the macOS SceneKit snapshot.
- **Done when:** a test harness on Linux shows the board, a piece can be dragged, and the snapshot matches.

### L4: Cacao, the missing pieces (M, upstream)

**Prerequisite for L5, and can run in parallel with L2 and L3.** Each item is a pull request to PureSwift/Cacao:

1. **`inspector(isPresented:content:)`:** a trailing column on wide windows, a sheet on narrow ones, as SwiftUI does.
2. **`focusedSceneValue` and `@FocusedValue`:** focused values per window, which commands read.
3. **`DocumentGroup` completion:**
   - Open Recent and autosave.
   - Opening a file passed on the command line.
   - Saving under `$XDG_DATA_HOME` where there is no file chooser portal.
4. **In-window menus:** a menu bar inside the window where no desktop shows the D-Bus global menu, such as PortMaster, KMSDRM, and desktops without a global-menu bar.

**Done when:** each is merged and covered by Cacao's tests, and this repository pins that revision.

### L5: the Linux app (M)

- **The app sources compile on Linux** with `import SwiftUI` (Cacao). `#if os(macOS)` branches get `os(Linux)` counterparts where the AppKit code has no SwiftUI equivalent:
  - `WindowAccessor` and the floating window;
  - `NSAccessibility.post`;
  - the About panel, whose credits become a Licences page as on iOS.
- **Engine:**
  - sjeng, as on the Mac: `GameSession.makeEngine` takes its sjeng branch on Linux too (`os(macOS) || os(Linux)`).
  - A static `sjeng` is bundled in `libexec/` and found by `EngineLocator`, with `normal.opn` and `sjeng.rc` copied into its working directory, as on the Mac.
  - It keeps running as a separate process, which keeps the app MIT. The GPL text and a link to sjeng's source ship beside it.
- **Data:** settings, the engine's working directory and autosaves go under the XDG directories.
- **Packaging:**
  - **Tarball:** `swiftchess-<version>-linux-<arch>.tar.gz` with `bin/swiftchess`, `libexec/sjeng`, `share/swiftchess/` (resources), and `LICENSES/` and `NOTICE.md`.
  - **Desktop integration:** a `.desktop` file, the icon at standard sizes, and a MIME type for `.chessgame` and `.pgn`.
  - **`.deb`:** optional, once the tarball works.
- **CI:** builds both tarballs. A smoke test under Xvfb with Mesa launches the app, waits for the first frame, saves `CACAO_SCREENSHOT`, and checks that it isn't blank.
- **Manual checks:**
  - full games against both engines;
  - all four variants, including Crazyhouse drops;
  - save, open and PGN import;
  - resizing;
  - X11 and Wayland.
- **Done when:** the tarball runs on a clean Debian 13 and Ubuntu 24.04, `x86_64` and `aarch64`.

### L6: PortMaster (M, after L5 works)

- **Port layout,** following PortMaster-New's structure, checked with `tools/build_release.py --do-check`:
  - `ports/swiftchess/` holds `port.json`, `README.md`, `screenshot.png`, `gameinfo.xml`, `SwiftChess.sh`, and `swiftchess/` with the binaries for each architecture and `licenses/`.
  - **`port.json`:**
    - `arch` lists `aarch64`, the Retroid Pocket 5's. `x86_64` can follow. The Static Linux SDK has no `armhf`.
    - `rtr` is true, since nothing else is needed.
    - `min_glibc` is set only if L0 chose the glibc fallback.
    - `reqs` notes GLES 3.0, and that the port is tested only on the Retroid Pocket 5.
- **`SwiftChess.sh`:**
  - Sources `control.txt`, sets `SDL_GAMECONTROLLERCONFIG`, and points `XDG_DATA_HOME` and `XDG_CONFIG_HOME` into `$GAMEDIR/conf`.
  - Runs under `pm_platform_helper` and ends with `pm_finish`, as the DreamChess port does.
- **Controls:** first through `gptokeyb2` with a `.gptk` map onto L3's keyboard play:
  - D-pad: the cursor.
  - A: select. B: cancel.
  - L1 and R1: turn the board. L2 and R2: zoom.
  - Start: the game menu. Select: a hint.

  Native gamepad navigation in Cacao (L4 follow-up) can replace gptokeyb later.
- **Screen:** the Retroid Pocket 5's 5.5-inch 1920×1080 panel, landscape. The move log is hidden by default, and the status line overlays the board. Text and touch targets are sized for the small, dense screen. Its touch screen works as on iOS.
- **Performance:** the Snapdragon 865 and Adreno 650 can run the full look, but 1080p is a lot of pixels to read back each frame. Use the dma-buf path from L2, or render the board at 720p and scale it up. Measure frame time and battery against the desktop preset.
- **Engine:** sjeng, bundled as a static `aarch64` program beside the app, as on the desktop. Its working directory and learning files go into `$GAMEDIR/conf`. The port's `licenses/` folder carries the GPL v2 and the sjeng source link.
- **Licences:** MIT for this code; the Apple Sample Code Licence for Chess's meshes and textures; and the licences of SDL3, Cairo, fontconfig, FreeType and HarfBuzz, which are statically linked. Also sjeng's GPL v2. Check with the PortMaster crew that Apple's licence is acceptable before submitting.
- **Submit:** a pull request to `PortsMaster/PortMaster-New` from a fork with Actions disabled, after testing on the Retroid Pocket 5 under ROCKNIX.
- **Done when:** the port installs from PortMaster and plays a full game against sjeng on the Retroid Pocket 5.

## Order

| Step | Depends on | Size |
|---|---|---|
| L0 spikes | — | S–M |
| L1 package on Swift 6.4 | L0 | S |
| L2 swift-scene | L0 | L |
| L4 Cacao | L0 | M |
| L3 board | L1, L2 | M |
| L5 Linux app | L3, L4 | M |
| L6 PortMaster | L5 | M |

L2 and L4 are in separate repositories and can run at the same time. Within L2, items 1–5 unblock a flat-lit board in L3. Items 7–9 (shadows, IBL and HDR) are needed only for the board to look as it does on macOS, so L3 can start before they land.

## Risks

- **GPU access from a static binary** (L0). This is the biggest unknown; the fallback costs a sysroot and a `min_glibc`.
- **Other handhelds.** The Retroid Pocket 5's Adreno 650 has GLES 3.2 and Vulkan through Mesa. Other PortMaster devices are untested: some have only GLES 2.0, which swift-scene doesn't target, and smaller screens. The port lists GLES 3.0 as a requirement and doesn't claim them.
- **Frame copy cost.** Reading back 1080p RGBA each frame is about 8 MB. That is the Retroid Pocket 5's own resolution, which is why the dma-buf path is in L2.
- **Two GL users in one process.** Cacao's SDL renderer and swift-scene's GL context share one SDL instance. L0 checks this with Cacao on its OpenGL and Vulkan backends.
- **Upstream timing.** L2 and L4 land in other repositories. This repository pins revisions, never branches, once each step is done.
- **Apple asset licence on PortMaster.** If it isn't accepted, the port ships without Chess's meshes and textures, using swift-scene primitives or new meshes.

- **sjeng's slow Suicide and Losers endgames** (PLAN.md §13) last longer on a handheld CPU. A time limit per move (`st`) is the likely fix, on every platform.
- **ROCKNIX on the Retroid Pocket 5.** Its support for the SM8250 is newer than for the Rockchip devices, so check the Mesa version, display and input there early in L0.

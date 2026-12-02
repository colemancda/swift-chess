# Notices

SwiftChess is a port of Apple's Chess for macOS to Swift and SceneKit, for the Mac and for iOS. It is not affiliated with or endorsed by Apple. Its parts come under three licences.

## What each app contains

- **The Mac app:** SwiftChess's code, Apple's assets, and sjeng as a separate helper program with its two data files.
- **The iOS app:** SwiftChess's code and Apple's assets only. Its engine is SwiftEngine (`Sources/ChessSearch`), written for SwiftChess under the MIT License. No sjeng code or files are in the iOS target, so the GPL doesn't apply to it. The app shows its two licences under Settings → Licences.

## SwiftChess code — MIT

Everything in this repository not listed below is © 2026 Alsey Coleman Miller, under the MIT License in [LICENSE](LICENSE). That includes `ChessCore`, which was written fresh, using Apple's Chess sources only as a reference for conventions and file formats, and `ChessSearch`, whose search and evaluation were written from scratch rather than translated from sjeng.

## From Apple's Chess — Apple Sample Code License

These files are copied from [Apple's Chess](https://github.com/apple-oss-distributions/Chess), release Chess-570.1, and are © Apple Inc. under the Apple Sample Code License in [LICENSES/Apple-Sample-Code.txt](LICENSES/Apple-Sample-Code.txt). They keep their paths from Chess under `Sources/ChessBoard3D/Resources/`:

- `Meshes/king.usdc`, `queen.usdc`, `bishop.usdc`, `knight.usdc`, `rook.usdc`, `pawn.usdc`, `board.usdc`, `shadowDisk.usdc` (Chess's `Resources/Meshes`)
- `MTL/Board/`, `MTL/PiecesWhite/`, `MTL/PiecesBlack/`, `MTL/Piece PBR Maps/`, `MTL/Digit Grid/DigitGrid.png`, `MTL/Piece Selection/PieceSelection.png` (Chess's `Resources/MTL`)
- `irradiance.png` (Chess's `Resources`)
- `Styles/Wood`, `Styles/Marble`, `Styles/Metal`: `Board.plist` and `Piece.plist` (Chess's `Styles`)

Numbers and behaviour taken from Chess's sources are credited where they're used. Examples: board units and piece radii (`MBCBoardCommon.h`), camera limits (`MBCMetalCamera.mm`), lights (`MBCMetalRenderer.mm`), strength levels (`MBCEngine.mm`) and the `.game` and PGN formats (`MBCDocument.mm`).

None of Chess's glChess-derived files (`MBCBoardViewModels.mm`, `MBCBoardViewDraw.mm`, `MBCBoardViewTextures.mm`) are used. Neither are Apple's name, the Chess icon or Apple's type identifiers as exported types.

## The sjeng engine — GPL version 2

The chess engine is [sjeng](https://github.com/Swift-System-Packages/sjeng) 11.2 by Gian-Carlo Pascutto, based on work by Adrien Regimbald, under the GNU General Public License version 2 in [LICENSES/GPL-2.0.txt](LICENSES/GPL-2.0.txt).

- **Source:** the app runs the version tagged [`11.2.3`](https://github.com/Swift-System-Packages/sjeng/tree/11.2.3), included here as the `External/sjeng` submodule. That tag is the complete source of the `sjeng` helper in the app (`Contents/Helpers/sjeng`), with `Helper/sjeng/main.c` as its entry point.
- **Data files:** `Resources/sjeng/normal.opn` and `Resources/sjeng/sjeng.rc` come from the sjeng copy in Apple's Chess-570.1 and are part of sjeng, under the same licence.
- **A separate program:** sjeng runs as its own process, and the app talks to it only through the xboard text protocol. No SwiftChess code links sjeng's code, so the GPL covers the engine and its files, not the rest of the app.

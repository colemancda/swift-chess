// Draws SwiftChess's app icon and writes the app icon set: the macOS sizes, and one 1024 × 1024
// iOS icon.
//
//     swift Scripts/make-icon.swift [output directory]
//
// The output directory defaults to App/Assets.xcassets/AppIcon.appiconset. The iOS icon is
// drawn full bleed and opaque, without the Mac tile's rounded corners and shadow: iOS masks the
// corners itself and rejects icons with transparency. The icon is drawn
// entirely in code: a rounded tile, a wooden board in perspective and an ivory pawn. It uses no
// artwork from Apple's Chess and no SF Symbols.

import AppKit
import CoreGraphics
import Foundation

let canvas: CGFloat = 1024

// MARK: Drawing

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

func linearGradient(_ context: CGContext, _ colors: [CGColor], from start: CGPoint, to end: CGPoint) {
    let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: nil)!
    context.drawLinearGradient(gradient, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}

/// The tile: macOS icons sit on an 824-point rounded square inside the 1024 canvas.
func tilePath() -> CGPath {
    CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 185, cornerHeight: 185, transform: nil)
}

/// A point on the board in perspective: `u` across and `v` into the distance, both 0…1.
func boardPoint(_ u: CGFloat, _ v: CGFloat) -> CGPoint {
    let nearY: CGFloat = 60, farY: CGFloat = 470
    let nearHalfWidth: CGFloat = 560, farHalfWidth: CGFloat = 270
    // Ease v so far rows are shorter, as perspective makes them.
    let depth = 1 - pow(1 - v, 1.35)
    let y = nearY + (farY - nearY) * depth
    let halfWidth = nearHalfWidth + (farHalfWidth - nearHalfWidth) * depth
    return CGPoint(x: 512 + (u - 0.5) * 2 * halfWidth, y: y)
}

func drawBoard(_ context: CGContext) {
    let squares = 6
    for row in 0..<squares {
        for column in 0..<squares {
            let u0 = CGFloat(column) / CGFloat(squares), u1 = CGFloat(column + 1) / CGFloat(squares)
            let v0 = CGFloat(row) / CGFloat(squares), v1 = CGFloat(row + 1) / CGFloat(squares)
            let path = CGMutablePath()
            path.move(to: boardPoint(u0, v0))
            path.addLine(to: boardPoint(u1, v0))
            path.addLine(to: boardPoint(u1, v1))
            path.addLine(to: boardPoint(u0, v1))
            path.closeSubpath()
            let light = (row + column) % 2 == 0
            context.addPath(path)
            context.setFillColor(light ? color(0xE8C99A) : color(0x8A5A34))
            context.fillPath()
        }
    }
    // Fade the far edge into the tile, so the board recedes rather than ending in a line.
    context.saveGState()
    let far = CGMutablePath()
    far.move(to: boardPoint(0, 0.55))
    far.addLine(to: boardPoint(1, 0.55))
    far.addLine(to: boardPoint(1, 1))
    far.addLine(to: boardPoint(0, 1))
    far.closeSubpath()
    context.addPath(far)
    context.clip()
    linearGradient(context, [color(0x2B1A10, 0), color(0x2B1A10, 0.85)], from: CGPoint(x: 0, y: boardPoint(0, 0.55).y), to: CGPoint(x: 0, y: boardPoint(0, 1).y))
    context.restoreGState()
}

/// The pawn's outline, symmetric about x = 512: a wide foot, a tapering stem, a collar and a ball.
func pawnPath() -> CGPath {
    let cx: CGFloat = 512
    let path = CGMutablePath()
    // Right half from the foot up to the collar; the left half mirrors it.
    let right: [(CGPoint, CGPoint, CGPoint)] = [
        (CGPoint(x: cx + 175, y: 300), CGPoint(x: cx + 178, y: 330), CGPoint(x: cx + 140, y: 345)),
        (CGPoint(x: cx + 120, y: 355), CGPoint(x: cx + 125, y: 380), CGPoint(x: cx + 100, y: 392)),
        (CGPoint(x: cx + 70, y: 430), CGPoint(x: cx + 55, y: 520), CGPoint(x: cx + 58, y: 585)),
        (CGPoint(x: cx + 105, y: 592), CGPoint(x: cx + 108, y: 622), CGPoint(x: cx + 62, y: 628)),
    ]
    path.move(to: CGPoint(x: cx - 175, y: 290))
    path.addLine(to: CGPoint(x: cx + 175, y: 290))
    for (control1, control2, end) in right {
        path.addCurve(to: end, control1: control1, control2: control2)
    }
    path.addLine(to: CGPoint(x: cx - 62, y: 628))
    // Left half, walking back down: the mirror of each right-hand segment, reversed.
    let starts = [CGPoint(x: cx + 175, y: 290)] + right.map(\.2)
    for index in stride(from: right.count - 1, through: 0, by: -1) {
        let (control1, control2, _) = right[index]
        let start = starts[index]
        func mirror(_ p: CGPoint) -> CGPoint { CGPoint(x: 2 * cx - p.x, y: p.y) }
        path.addCurve(to: mirror(start), control1: mirror(control2), control2: mirror(control1))
    }
    path.closeSubpath()
    // The underside of the foot, so the base reads as a round disc rather than a flat edge.
    path.addEllipse(in: CGRect(x: cx - 175, y: 268, width: 350, height: 44))
    // The ball.
    path.addEllipse(in: CGRect(x: cx - 112, y: 600, width: 224, height: 224))
    return path
}

func drawPawn(_ context: CGContext) {
    let pawn = pawnPath()

    // Contact shadow on the board.
    context.saveGState()
    context.setFillColor(color(0x1A0E06, 0.45))
    context.fillEllipse(in: CGRect(x: 512 - 215, y: 262, width: 430, height: 70))
    context.restoreGState()

    // Ivory body, lit from the upper left, with a soft drop shadow.
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -14), blur: 30, color: color(0x000000, 0.45))
    context.addPath(pawn)
    context.setFillColor(color(0xF3E8D4))
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    context.addPath(pawn)
    context.clip()
    linearGradient(context, [color(0xFFFBF2), color(0xEADBC0), color(0xB89F7C)], from: CGPoint(x: 380, y: 760), to: CGPoint(x: 660, y: 330))
    // A highlight down the left of the ball and stem.
    context.setFillColor(color(0xFFFFFF, 0.55))
    context.fillEllipse(in: CGRect(x: 455, y: 715, width: 60, height: 80))
    context.restoreGState()

}

/// The iOS icon: the tile's contents, scaled up so the tile fills the square.
func drawFullBleedIcon(in context: CGContext) {
    let scale = canvas / 824
    context.translateBy(x: canvas / 2, y: canvas / 2)
    context.scaleBy(x: scale, y: scale)
    context.translateBy(x: -canvas / 2, y: -canvas / 2)
    linearGradient(context, [color(0x5B3A24), color(0x2E1C11)], from: CGPoint(x: 0, y: 924), to: CGPoint(x: 0, y: 100))
    drawBoard(context)
    drawPawn(context)
    linearGradient(context, [color(0xFFFFFF, 0.10), color(0xFFFFFF, 0)], from: CGPoint(x: 0, y: 924), to: CGPoint(x: 0, y: 700))
}

func drawIcon(in context: CGContext) {
    // Drop shadow of the tile, as macOS icons have.
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: color(0x000000, 0.35))
    context.addPath(tilePath())
    context.setFillColor(color(0x3A2416))
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    context.addPath(tilePath())
    context.clip()
    linearGradient(context, [color(0x5B3A24), color(0x2E1C11)], from: CGPoint(x: 0, y: 924), to: CGPoint(x: 0, y: 100))
    drawBoard(context)
    drawPawn(context)
    // A faint sheen across the top of the tile.
    linearGradient(context, [color(0xFFFFFF, 0.10), color(0xFFFFFF, 0)], from: CGPoint(x: 0, y: 924), to: CGPoint(x: 0, y: 700))
    context.restoreGState()
}

// MARK: Output

func render(size: Int, fullBleed: Bool = false) -> Data {
    let context = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: fullBleed ? CGImageAlphaInfo.noneSkipLast.rawValue : CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    context.interpolationQuality = .high
    context.scaleBy(x: CGFloat(size) / canvas, y: CGFloat(size) / canvas)
    if fullBleed {
        drawFullBleedIcon(in: context)
    } else {
        drawIcon(in: context)
    }
    let image = context.makeImage()!
    return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
}

let output = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "App/Assets.xcassets/AppIcon.appiconset")
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

var images = [[String: String]]()
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try render(size: pixels).write(to: output.appendingPathComponent(name))
        images.append(["idiom": "mac", "size": "\(points)x\(points)", "scale": "\(scale)x", "filename": name])
    }
}
try render(size: 1024, fullBleed: true).write(to: output.appendingPathComponent("icon_ios_1024.png"))
images.append(["idiom": "universal", "platform": "ios", "size": "1024x1024", "filename": "icon_ios_1024.png"])

let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
let json = try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
try json.write(to: output.appendingPathComponent("Contents.json"))

let catalog = output.deletingLastPathComponent()
let catalogContents = try JSONSerialization.data(withJSONObject: ["info": ["author": "xcode", "version": 1]], options: [.prettyPrinted, .sortedKeys])
try catalogContents.write(to: catalog.appendingPathComponent("Contents.json"))
print("Wrote \(images.count) icon images to \(output.path)")

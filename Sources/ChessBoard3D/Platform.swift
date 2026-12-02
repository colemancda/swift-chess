#if canImport(SceneKit)
import CoreGraphics
import SceneKit
#if canImport(AppKit)
import AppKit

/// The color type SceneKit takes on this platform.
public typealias PlatformColor = NSColor
/// The font type `SCNText` takes on this platform.
typealias PlatformFont = NSFont
/// The bezier path type `SCNShape` takes on this platform.
typealias PlatformBezierPath = NSBezierPath
/// The type of `SCNVector3`'s components: `CGFloat` on the Mac, `Float` on iOS.
typealias SceneFloat = CGFloat
#elseif canImport(UIKit)
import UIKit

/// The color type SceneKit takes on this platform.
public typealias PlatformColor = UIColor
/// The font type `SCNText` takes on this platform.
typealias PlatformFont = UIFont
/// The bezier path type `SCNShape` takes on this platform.
typealias PlatformBezierPath = UIBezierPath
/// The type of `SCNVector3`'s components: `CGFloat` on the Mac, `Float` on iOS.
typealias SceneFloat = Float
#endif

extension PlatformColor {

    /// An sRGB color, the same on the Mac and on iOS.
    static func sRGB(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, alpha: CGFloat = 1) -> PlatformColor {
        #if canImport(AppKit)
        NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
        #else
        UIColor(red: red, green: green, blue: blue, alpha: alpha)
        #endif
    }

    /// An sRGB gray.
    static func sRGB(white: CGFloat, alpha: CGFloat = 1) -> PlatformColor {
        sRGB(white, white, white, alpha: alpha)
    }
}

/// A bezier path for `SCNShape`, made from a Core Graphics path.
func scenePath(_ path: CGPath) -> PlatformBezierPath {
    PlatformBezierPath(cgPath: path)
}

/// Where y points in a view's coordinates: up on the Mac, down on iOS.
let viewYPointsUp: Bool = {
    #if canImport(AppKit)
    true
    #else
    false
    #endif
}()
#endif

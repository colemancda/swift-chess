#if canImport(SceneKit)
import CoreGraphics
import SceneKit

extension SCNVector3 {
    /// The x and y of a projected point, as a point in the view: their type differs between the
    /// Mac and iOS.
    var viewPoint: CGPoint {
        CGPoint(x: CGFloat(x), y: CGFloat(y))
    }
}
#endif

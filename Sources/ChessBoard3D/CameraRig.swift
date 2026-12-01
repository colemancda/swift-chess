#if canImport(SceneKit)
import ChessCore
import SceneKit

/// The camera, orbiting the board's center as in Chess (MBCMetalCamera.mm).
///
/// `azimuth` turns around the board: 180° looks from White's side, 0° from Black's.
/// `elevation` tilts from 10° (nearly level) to 80° (nearly overhead). Chess keeps the camera
/// 185 units away with a 35° vertical field of view; here the distance can also be zoomed.
@MainActor
public final class CameraRig {

    public static let elevationRange: ClosedRange<Float> = 10...80
    public static let distanceRange: ClosedRange<Float> = 110...300
    public static let defaultElevation: Float = 60
    public static let defaultDistance: Float = 185

    /// The camera node; set it as a view's point of view.
    public let node = SCNNode()

    public private(set) var azimuth: Float = 180
    public private(set) var elevation: Float = defaultElevation
    public private(set) var distance: Float = defaultDistance

    public init() {
        let camera = SCNCamera()
        camera.fieldOfView = 35
        camera.projectionDirection = .vertical
        camera.zNear = 1
        camera.zFar = 1000
        camera.wantsHDR = true
        camera.wantsExposureAdaptation = false
        node.camera = camera
        node.name = "Camera"
        update()
    }

    /// The azimuth that looks at the board from `color`'s side.
    public static func azimuth(facing color: PieceColor) -> Float {
        color == .white ? 180 : 0
    }

    /// The side the camera currently looks from.
    public var facingColor: PieceColor {
        let angle = (azimuth.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        return angle > 90 && angle < 270 ? .white : .black
    }

    /// Turns and tilts the camera by the given angles in degrees; elevation is clamped.
    public func orbit(azimuth deltaAzimuth: Float, elevation deltaElevation: Float) {
        azimuth += deltaAzimuth
        elevation = min(max(elevation + deltaElevation, Self.elevationRange.lowerBound), Self.elevationRange.upperBound)
        update()
    }

    /// Moves the camera closer (factor below 1) or farther (above 1), within the zoom range.
    public func zoom(by factor: Float) {
        distance = min(max(distance * factor, Self.distanceRange.lowerBound), Self.distanceRange.upperBound)
        update()
    }

    /// Turns the camera to look from `color`'s side, by the shorter way round.
    public func face(_ color: PieceColor, duration: TimeInterval = 0.6) {
        let target = Self.azimuth(facing: color)
        var delta = (target - azimuth).truncatingRemainder(dividingBy: 360)
        if delta > 180 { delta -= 360 }
        if delta < -180 { delta += 360 }
        guard delta != 0 else { return }
        guard duration > 0 else {
            orbit(azimuth: delta, elevation: 0)
            return
        }
        // The rig's state jumps to the target; the action, which SceneKit runs on its render
        // thread, only moves the camera node there along the way.
        let start = azimuth
        let elevation = elevation
        let distance = distance
        let turnBy = delta
        azimuth = start + turnBy
        let turn = SCNAction.customAction(duration: duration) { node, elapsed in
            let t = Float(elapsed / duration)
            let eased = t * t * (3 - 2 * t)
            Self.place(node, azimuth: start + turnBy * eased, elevation: elevation, distance: distance)
        }
        node.runAction(turn, forKey: "face")
    }

    private func update() {
        node.removeAction(forKey: "face")
        Self.place(node, azimuth: azimuth, elevation: elevation, distance: distance)
    }

    private nonisolated static func place(_ node: SCNNode, azimuth: Float, elevation: Float, distance: Float) {
        let azimuthRadians = azimuth * .pi / 180
        let elevationRadians = elevation * .pi / 180
        let horizontal = distance * cos(elevationRadians)
        node.position = SCNVector3(
            CGFloat(horizontal * sin(azimuthRadians)),
            CGFloat(distance * sin(elevationRadians)),
            CGFloat(-horizontal * cos(azimuthRadians))
        )
        node.look(at: SCNVector3(0, 0, 0), up: SCNVector3(0, 1, 0), localFront: SCNVector3(0, 0, -1))
    }
}
#endif

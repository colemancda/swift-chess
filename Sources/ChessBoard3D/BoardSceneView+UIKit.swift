#if canImport(SceneKit) && canImport(UIKit) && !canImport(AppKit)
import SceneKit
import UIKit

/// iOS's input, with gesture recognizers:
/// - **Tap** a square or piece to report it: the main way to move on a phone is tap the piece,
///   then tap where it goes. Tap a held piece, then a square, to drop it.
/// - **Drag** a piece with one finger to move it; a one-finger drag off the pieces turns the
///   board.
/// - **Drag with two fingers** to turn the board, and **pinch** to zoom.
/// - **Double-tap** off the board to put the camera back where it started.
extension BoardSceneView: UIGestureRecognizerDelegate {

    func setUpInput() {
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(doubleTapped(_:)))
        doubleTap.numberOfTapsRequired = 2
        let drag = UIPanGestureRecognizer(target: self, action: #selector(dragged(_:)))
        drag.maximumNumberOfTouches = 1
        let turn = UIPanGestureRecognizer(target: self, action: #selector(turned(_:)))
        turn.minimumNumberOfTouches = 2
        turn.maximumNumberOfTouches = 2
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched(_:)))
        for recognizer in [tap, doubleTap, drag, turn, pinch] {
            recognizer.delegate = self
            addGestureRecognizer(recognizer)
        }
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        fitCamera()
    }

    /// A tap reports at once rather than waiting to see whether a second follows, so moves
    /// don't lag; a double tap only resets the camera off the board, where a tap does nothing.
    /// Turning and pinching go together too.
    public func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool {
        let bothTaps = gestureRecognizer is UITapGestureRecognizer && other is UITapGestureRecognizer
        let turnAndPinch = gestureRecognizer is UIPinchGestureRecognizer || other is UIPinchGestureRecognizer
        return bothTaps || turnAndPinch
    }

    @objc private func tapped(_ recognizer: UITapGestureRecognizer) {
        tap(at: recognizer.location(in: self))
    }

    @objc private func doubleTapped(_ recognizer: UITapGestureRecognizer) {
        doubleTap(at: recognizer.location(in: self))
    }

    @objc private func dragged(_ recognizer: UIPanGestureRecognizer) {
        let location = recognizer.location(in: self)
        let translation = recognizer.translation(in: self)
        drag(recognizer.state, from: CGPoint(x: location.x - translation.x, y: location.y - translation.y), to: location)
    }

    @objc private func turned(_ recognizer: UIPanGestureRecognizer) {
        let translation = recognizer.translation(in: self)
        recognizer.setTranslation(.zero, in: self)
        turn(by: translation)
    }

    @objc private func pinched(_ recognizer: UIPinchGestureRecognizer) {
        pinch(by: recognizer.scale)
        recognizer.scale = 1
    }

    // MARK: Gestures, reduced to points for testing

    func tap(at point: CGPoint) {
        pointerDown(at: point)
        pointerUp(at: point)
    }

    func doubleTap(at point: CGPoint) {
        switch board.hit(at: point, in: self) {
        case .square, .inHand:
            break
        case .frame, nil:
            board.camera.reset()
            board.orientNotation(towards: board.camera.facingColor)
        }
    }

    /// A one-finger drag that started at `start` and is now at `location`.
    func drag(_ state: UIGestureRecognizer.State, from start: CGPoint, to location: CGPoint) {
        switch state {
        case .began:
            pointerDown(at: start)
            pointerMoved(to: location)
        case .changed:
            pointerMoved(to: location)
        case .ended:
            pointerMoved(to: location)
            pointerUp(at: location)
        default:
            pointerCancelled()
        }
    }

    /// A two-finger drag by `translation` since the last call.
    func turn(by translation: CGPoint) {
        gesture = .orbiting(last: .zero)
        orbit(to: translation)
        gesture = nil
    }

    /// A pinch: spreading the fingers (a scale above 1) brings the camera closer.
    func pinch(by scale: CGFloat) {
        guard scale > 0 else { return }
        board.camera.zoom(by: Float(1 / scale))
    }
}
#endif

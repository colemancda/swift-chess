#if canImport(SceneKit) && canImport(AppKit)
import AppKit
import SceneKit

/// The Mac's input: the left mouse button picks, drags and turns; the right button always
/// turns; the scroll wheel and a trackpad pinch zoom.
extension BoardSceneView {

    func setUpInput() {}

    public override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        fitCamera()
    }

    public override func mouseDown(with event: NSEvent) {
        pointerDown(at: convert(event.locationInWindow, from: nil))
    }

    public override func mouseDragged(with event: NSEvent) {
        pointerMoved(to: convert(event.locationInWindow, from: nil))
    }

    public override func mouseUp(with event: NSEvent) {
        pointerUp(at: convert(event.locationInWindow, from: nil))
    }

    public override func rightMouseDown(with event: NSEvent) {
        gesture = .orbiting(last: convert(event.locationInWindow, from: nil))
    }

    public override func rightMouseDragged(with event: NSEvent) {
        orbit(to: convert(event.locationInWindow, from: nil))
    }

    public override func rightMouseUp(with event: NSEvent) {
        gesture = nil
    }

    public override func scrollWheel(with event: NSEvent) {
        let delta = Float(event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 8)
        board.camera.zoom(by: 1 - delta / 400)
    }

    public override func magnify(with event: NSEvent) {
        board.camera.zoom(by: 1 - Float(event.magnification))
    }
}
#endif

import UIKit
import UIKit.UIGestureRecognizerSubclass

/// What the canvas needs from the editor to run the smudge tool.
struct SmudgeHooks {
    /// Touch down: bake the active layer into a session (nil = the layer
    /// can't be smudged: locked, hidden, reference). The editor hides the
    /// layer's own raster + strokes while the session shows it.
    var begin: () -> SmudgeSession?
    /// Touch up: write the session's pixels into its layer (one undo step).
    var commit: (SmudgeSession) -> Void
    /// The session's display is going away: show the layer itself again.
    var finish: () -> Void
}

/// One-touch smudge input: begins on touch down, reports coalesced samples
/// with pressure (Pencil force; fingers count as a firm press), and cancels
/// when a second touch lands early (the drag was the start of a pinch or a
/// two-finger tap). Observes only, like `StrokeCaptureRecognizer`.
final class SmudgeRecognizer: UIGestureRecognizer {
    struct Sample { var location: CGPoint; var pressure: CGFloat }

    /// Touch down at a location in the view. Return false to ignore the touch.
    var onBegin: ((Sample) -> Bool)?
    var onMove: (([Sample]) -> Void)?
    /// `cancelled`: discard the stroke.
    var onEnd: ((_ cancelled: Bool) -> Void)?

    /// A second touch this soon after the first cancels the smudge.
    private let pinchWindow: TimeInterval = 0.35
    private weak var tracked: UITouch?
    private var beganAt: TimeInterval = 0

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }

    private func sample(_ touch: UITouch) -> Sample {
        let pressure: CGFloat
        if touch.type == .pencil, touch.maximumPossibleForce > 0 {
            pressure = min(max(touch.force / touch.maximumPossibleForce * 1.6, 0.05), 1)
        } else {
            pressure = 0.8
        }
        return Sample(location: touch.location(in: view), pressure: pressure)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if let tracked {
            // Another touch joined: early on it's a pinch / two-finger tap.
            if tracked.type != .pencil && event.timestamp - beganAt < pinchWindow {
                onEnd?(true)
                self.tracked = nil
                state = .cancelled
            } else {
                touches.filter { $0 !== tracked }.forEach { ignore($0, for: event) }
            }
            return
        }
        guard touches.count == 1, let touch = touches.first,
              onBegin?(sample(touch)) == true else {
            state = .failed
            return
        }
        tracked = touch
        beganAt = touch.timestamp
        state = .began
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let tracked, touches.contains(tracked) else { return }
        let all = event.coalescedTouches(for: tracked) ?? [tracked]
        onMove?(all.map(sample))
        state = .changed
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let tracked, touches.contains(tracked) else { return }
        // Keep the last coalesced contact samples without drawing a tail
        // to an airborne Pencil position.
        let samples = (event.coalescedTouches(for: tracked) ?? [tracked])
            .filter { $0.type != .pencil || $0.maximumPossibleForce == 0 || $0.force > 0 }
        if !samples.isEmpty { onMove?(samples.map(sample)) }
        onEnd?(false)
        self.tracked = nil
        state = .ended
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let tracked, touches.contains(tracked) else { return }
        onEnd?(true)
        self.tracked = nil
        state = .cancelled
    }

    override func reset() {
        super.reset()
        // Disabled mid-touch (tool changed): UIKit resets without a cancel.
        if tracked != nil { onEnd?(true) }
        tracked = nil
    }
}

/// Shows a smudge session inside the canvas scroll view, in register with
/// the zoomed content. The layer as it was at touch down is one image;
/// tiles a dab has touched are cut out of it and shown as their own,
/// re-uploaded each frame, so a frame costs a few 256² tiles, not the canvas.
final class SmudgeDisplayView: UIView {
    private let session: SmudgeSession
    private let base = CALayer()
    private let baseMask = CAShapeLayer()
    private var tiles: [Int: CALayer] = [:]
    private let holes = CGMutablePath()

    init(session: SmudgeSession, canvasSize: CGSize) {
        self.session = session
        super.init(frame: CGRect(origin: .zero, size: canvasSize))
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        layer.anchorPoint = .zero
        bounds = CGRect(origin: .zero, size: canvasSize)
        layer.position = .zero
        base.frame = bounds
        base.contents = session.makeImage()
        baseMask.frame = bounds
        baseMask.fillRule = .evenOdd
        baseMask.path = CGPath(rect: bounds, transform: nil)
        base.mask = baseMask
        layer.addSublayer(base)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Match the canvas zoom (the view sits in the scroll view's content).
    func setZoom(_ zoom: CGFloat) {
        transform = CGAffineTransform(scaleX: zoom, y: zoom)
        layer.position = .zero
    }

    /// Upload the tiles the dabs since the last refresh touched.
    func refresh() {
        let dirty = session.takeDirtyTiles()
        guard !dirty.isEmpty else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        var newHoles = false
        let s = session.scale
        for index in dirty {
            let tile: CALayer
            if let t = tiles[index] {
                tile = t
            } else {
                let px = session.tileRect(index)
                let rect = CGRect(x: px.minX / s, y: px.minY / s, width: px.width / s, height: px.height / s)
                tile = CALayer()
                tile.frame = rect
                layer.addSublayer(tile)
                tiles[index] = tile
                holes.addRect(rect)
                newHoles = true
            }
            tile.contents = session.tileImage(index)
        }
        if newHoles {
            let path = CGMutablePath()
            path.addRect(bounds)
            path.addPath(holes)
            baseMask.path = path
        }
        CATransaction.commit()
    }
}

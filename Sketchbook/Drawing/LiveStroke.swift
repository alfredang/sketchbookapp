import PencilKit
import UIKit

// Live stroke rendering (1.10). PencilKit draws its own live ink and only
// hands the app the finished stroke, so brush dynamics, smoothing and effects
// used to appear when the Pencil lifted: the line visibly changed. Now the
// canvas captures the raw touch samples itself, runs the SAME pipeline on
// them every frame and shows the result in an overlay, with PencilKit's own
// ink hidden; on lift the last frame's strokes are committed. What you see
// while drawing is what you get (like Procreate).

/// One raw touch sample in drawing coordinates.
struct StrokeSample {
    var location: CGPoint
    /// Touch timestamp (system uptime, seconds).
    var time: TimeInterval
    var force: CGFloat
    var maximumForce: CGFloat
    var altitude: CGFloat
    var azimuth: CGFloat
    var isPencil: Bool
}

/// The strokes to show / commit for one stroke in progress.
struct LiveStrokeOutput {
    var strokes: [PKStroke]
    /// true: `strokes` replace PencilKit's stroke; false: they are added on
    /// top of it (pencil / crayon / watercolor extras such as sketchy copies).
    var replacesLine: Bool
    var snapped: ShapeRecognizer.Kind?
    /// Shown in the overlay but never committed: a brush eraser hides
    /// PencilKit's own line, so the overlay previews it (the commit keeps
    /// PencilKit's stroke).
    var preview: [PKStroke] = []
}

/// What the canvas needs from the editor to render strokes live.
struct LiveStrokePipeline {
    /// PencilKit's live ink is hidden (its colour made transparent) because
    /// the overlay draws the whole stroke.
    var hidesInk: Bool

    // Only a recognised closed loop may supersede the last visible frame.
    var closeLoop: (([StrokeSample], Date, ShapeRecognizer.Result) -> LiveStrokeOutput)? = nil

    func constrainHeldOval(_ samples: [StrokeSample], date: Date) -> LiveStrokeOutput? {
        guard let closeLoop, let loop = ShapeRecognizer.roundLoop(samples.map(\.location)),
              loop.kind == .ellipse else { return nil }
        return closeLoop(samples, date, ShapeRecognizer.constrainedCircle(loop))
    }

    func committedFrame(_ visible: LiveStrokeOutput?, samples: [StrokeSample],
                        now: TimeInterval, date: Date) -> LiveStrokeOutput {
        if let visible, visible.snapped != nil { return visible }
        if let closeLoop, let loop = ShapeRecognizer.roundLoop(samples.map(\.location)) {
            return closeLoop(samples, date, loop)
        }
        return visible ?? build(samples, now, date, true)
    }
    /// Build the output for the samples so far. `now` is the current (or
    /// tool-up) time on the touch clock; `final` is true once, on lift.
    var build: (_ samples: [StrokeSample], _ now: TimeInterval, _ creationDate: Date,
                _ final: Bool) -> LiveStrokeOutput
}

extension PKInkingTool {
    /// Alpha of the ink colour used while the overlay draws the stroke: low
    /// enough to be invisible, and a marker for strokes the app must recolour.
    static let hiddenInkAlpha: CGFloat = 0.004

    /// The same tool with PencilKit's live ink hidden.
    var hidingInk: PKInkingTool {
        PKInkingTool(inkType, color: color.withAlphaComponent(PKInkingTool.hiddenInkAlpha), width: width)
    }
}

extension PKStroke {
    /// Drawn with `PKInkingTool.hidingInk` (only if the live commit was missed).
    var hasHiddenInk: Bool {
        var a: CGFloat = 1
        ink.color.getRed(nil, green: nil, blue: nil, alpha: &a)
        return a < 0.008
    }
}

/// A lifted stroke's live output, waiting for PencilKit to append the stroke
/// it belongs to. PencilKit appends a stroke only after the tool lifts, and
/// when strokes follow each other quickly, after the NEXT one has begun:
/// matching by start point (not "the last stroke") keeps each output on its
/// own stroke, so none is lost or left doubled.
struct FinishedLive {
    /// Seconds an output waits for its stroke.
    static let lifetime: CFTimeInterval = 2.5

    var start: CGPoint
    var date: Date
    var tolerance: CGFloat
    var output: LiveStrokeOutput
    /// The output's image, shown until PencilKit renders the commit.
    var view: UIImageView?
    var time: CFTimeInterval

    func matches(_ stroke: PKStroke) -> Bool {
        abs(stroke.path.creationDate.timeIntervalSince(date)) < 1
            && Self.starts(stroke, near: start, tolerance: tolerance)
    }

    static func starts(_ stroke: PKStroke, near point: CGPoint?, tolerance: CGFloat = 12) -> Bool {
        guard let point, let first = stroke.path.first else { return false }
        let p = first.location.applying(stroke.transform)
        return hypot(p.x - point.x, p.y - point.y) <= tolerance
    }
}

// MARK: - Building a stroke from samples

enum LiveStrokeBuilder {

    /// A zero-pressure Pencil release can report a position beyond the
    /// last contact. Keep actual coalesced movement, including light strokes.
    static func isReleaseOnly(_ sample: StrokeSample, ending: Bool) -> Bool {
        ending && sample.isPencil && sample.force <= 0
    }

    /// The point width the app's own rendering gives a tool width, per ink.
    /// Measured against PencilKit (1.10, simulator): a marker draws at about
    /// 2/3 of its tool width and monoline adds ~2 pt.
    static func baseWidth(ink: PKInkingTool.InkType, toolWidth w: CGFloat) -> CGFloat {
        switch ink {
        case .marker: return w * 0.667
        case .monoline: return w + 2
        default: return w
        }
    }

    /// A stroke from raw samples, with Pen Feel (pressure curve, pressure
    /// smoothing, motion filtering, stabilization) applied. `force` on each
    /// point is the brush pressure 0…1, for `BrushDynamicsEngine.apply(…,
    /// absolutePressure: true)`.
    static func stroke(from samples: [StrokeSample], ink: PKInk, base: CGFloat,
                       creationDate: Date, feel: PenFeel) -> PKStroke {
        guard let first = samples.first else {
            return PKStroke(ink: ink, path: PKStrokePath(controlPoints: [], creationDate: creationDate))
        }
        let times = samples.map(\.time)
        var locs = samples.map(\.location)
        locs = motionFiltered(locs, amount: feel.motionFiltering, expression: feel.motionExpression)
        locs = stabilized(locs, times: times, amount: feel.stabilization)

        // Pressure smoothing: a forward exponential average, so earlier
        // points never change as the stroke grows.
        let keep = 1 - 0.9 * min(max(feel.pressureSmoothing, 0), 1)
        var p = feel.pressure(force: first.force, maximumForce: first.maximumForce, isPencil: first.isPencil)
        let pts: [PKStrokePoint] = samples.indices.map { i in
            let s = samples[i]
            let raw = feel.pressure(force: s.force, maximumForce: s.maximumForce, isPencil: s.isPencil)
            p = i == 0 ? raw : p + CGFloat(keep) * (raw - p)
            // Match what PencilKit records: secondaryScale = 1 / point width
            // (the default 1 renders marker ink far thinner), and for finger
            // touches its fixed nib azimuth (0 turns the marker's chisel
            // edge-on: a thin line).
            return PKStrokePoint(location: locs[i], timeOffset: s.time - first.time,
                                 size: CGSize(width: base, height: base), opacity: 1, force: p,
                                 azimuth: s.isPencil ? s.azimuth : fingerAzimuth(ink.inkType),
                                 altitude: s.altitude, secondaryScale: 1 / max(base, 0.1))
        }
        return PKStroke(ink: ink, path: PKStrokePath(controlPoints: pts, creationDate: creationDate))
    }

    /// The azimuth PencilKit records for finger strokes (measured, 1.10).
    static func fingerAzimuth(_ ink: PKInkingTool.InkType) -> CGFloat {
        ink == .fountainPen ? -.pi : 1.6438293077629904
    }

    /// Seconds the tool rested at the end of the samples (Shape Snap), like
    /// `StrokeProcessing.endHoldDuration` but on the touch clock.
    static func holdDuration(_ samples: [StrokeSample], now: TimeInterval) -> TimeInterval {
        guard let last = samples.last else { return 0 }
        var stillSince = last.time
        for s in samples.reversed() {
            if hypot(s.location.x - last.location.x, s.location.y - last.location.y) > 6 { break }
            stillSince = s.time
        }
        return max(0, now - last.time) + (last.time - stillSince)
    }

    /// Motion Filtering: shrink each point's deviation from a short moving
    /// average, hardest on the largest wobbles; Expression lets some back.
    static func motionFiltered(_ p: [CGPoint], amount: Double, expression: Double) -> [CGPoint] {
        guard amount > 0.001, p.count >= 5 else { return p }
        let ref = movingAverage(p) { _ in 4 }
        let limit = CGFloat(0.35 + 6 * (1 - amount))
        let back = CGFloat(min(max(expression, 0), 1)) * 0.7
        return p.indices.map { i in
            if i == 0 || i == p.count - 1 { return p[i] }
            let dx = p[i].x - ref[i].x, dy = p[i].y - ref[i].y
            let d = hypot(dx, dy)
            guard d > 0.0001 else { return p[i] }
            let squeezed = limit * tanh(d / limit)
            let k = (squeezed + (d - squeezed) * back) / d
            return CGPoint(x: ref[i].x + dx * k, y: ref[i].y + dy * k)
        }
    }

    /// Stabilization: a centred moving average whose window widens with
    /// drawing speed (more smoothing the faster you draw). The ends stay
    /// where the Pencil was, so the line never trails behind it.
    static func stabilized(_ p: [CGPoint], times: [TimeInterval], amount: Double) -> [CGPoint] {
        guard amount > 0.001, p.count >= 3 else { return p }
        let n = p.count
        return movingAverage(p) { i in
            let a = max(i - 2, 0), b = min(i + 2, n - 1)
            let dt = max(times[b] - times[a], 0.001)
            let speed = Double(hypot(p[b].x - p[a].x, p[b].y - p[a].y)) / dt
            return min(Int((amount * (1.5 + speed / 90)).rounded()), 30)
        }
    }

    /// Centred average with radius `radius(i)`, shrunk near the ends so the
    /// first and last points stay put.
    private static func movingAverage(_ p: [CGPoint], radius: (Int) -> Int) -> [CGPoint] {
        let n = p.count
        var sx = [CGFloat](repeating: 0, count: n + 1), sy = sx
        for i in 0..<n { sx[i + 1] = sx[i] + p[i].x; sy[i + 1] = sy[i] + p[i].y }
        return (0..<n).map { i in
            let r = min(radius(i), i, n - 1 - i)
            guard r > 0 else { return p[i] }
            let c = CGFloat(2 * r + 1)
            return CGPoint(x: (sx[i + r + 1] - sx[i - r]) / c, y: (sy[i + r + 1] - sy[i - r]) / c)
        }
    }
}

// MARK: - Capturing samples

/// Observes the touches PencilKit draws with, without interfering: it never
/// recognizes, never cancels or delays touches, and runs alongside every
/// other recognizer.
final class StrokeCaptureRecognizer: UIGestureRecognizer {
    /// Called on every new sample (and once when the touch ends / cancels).
    var onUpdate: (() -> Void)?
    var onModifierTouch: (() -> Void)?
    // PencilKit takes ownership of drawing fingers before a UIKit tap
    // recognizer can finish. Observe those fingers here without delaying ink.
    var prepareFingerUndo: (() -> (() -> Void)?)?
    private var fingerUndo: (() -> Void)?
    private var firstTapEnd: TimeInterval?
    private var tapStart = CGPoint.zero
    private var tapTime: TimeInterval = 0
    private var secondTap = false

    private func cancelTap() {
        fingerUndo = nil
        firstTapEnd = nil
        secondTap = false
    }

    private func beginTap(_ touch: UITouch) {
        let point = touch.location(in: nil)
        secondTap = firstTapEnd.map { touch.timestamp - $0 < 0.34 } == true
            && hypot(point.x - tapStart.x, point.y - tapStart.y) < 32
        if !secondTap { fingerUndo = prepareFingerUndo?() }
        firstTapEnd = nil
        tapTime = touch.timestamp
        tapStart = point
    }

    private func checkTap(_ touch: UITouch, ended: Bool) {
        guard let undo = fingerUndo else { return }
        let point = touch.location(in: nil)
        guard touch.timestamp - tapTime < 0.28,
              hypot(point.x - tapStart.x, point.y - tapStart.y) < 9 else {
            cancelTap()
            return
        }
        guard ended else { return }
        let session = startDate
        if secondTap {
            cancelTap()
            // Allow PencilKit to finish publishing the second dot first.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
                guard let self, self.startDate == session, self.view != nil else { return }
                undo()
            }
        } else {
            firstTapEnd = touch.timestamp
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                if self?.startDate == session { self?.cancelTap() }
            }
        }
    }

    var pencilOnly = false
    private(set) var samples: [StrokeSample] = []
    private(set) var isTracking = false
    private(set) var wasCancelled = false
    /// Touch-clock time the tool lifted.
    private(set) var endTime: TimeInterval?
    private(set) var startDate = Date()
    private weak var tracked: UITouch?

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if tracked != nil {
            cancelTap()
            if touches.contains(where: { $0.type == .direct }) { onModifierTouch?() }
            return
        }
        // A finger can constrain a held Pencil oval even in Pencil-only
        // mode. A finger on its own must never start a stroke in that mode.
        guard let touch = touches.first(where: { $0.type == .pencil }) ??
                (pencilOnly ? nil : touches.first) else {
            touches.forEach { ignore($0, for: event) }
            return
        }
        if touch.type == .direct && touches.count == 1 && !pencilOnly {
            beginTap(touch)
        } else {
            cancelTap()
        }
        tracked = touch
        samples = []
        wasCancelled = false
        endTime = nil
        isTracking = true
        startDate = Date()
        append(touch, event: event)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = tracked, touches.contains(touch) else { return }
        checkTap(touch, ended: false)
        append(touch, event: event)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = tracked, touches.contains(touch) else { return }
        checkTap(touch, ended: true)
        // A lift is not another drawing event. Only use the end sample
        // for a short flick that never delivered a move.
        if samples.count < 2 { append(touch, event: event, ending: true) }
        endTime = touch.timestamp
        finish()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = tracked, touches.contains(touch) else { return }
        cancelTap()
        wasCancelled = true
        endTime = touch.timestamp
        finish()
    }

    private func finish() {
        tracked = nil
        isTracking = false
        onUpdate?()
        state = .failed
    }

    override func reset() {
        super.reset()
        // Samples are kept until the next touch: the canvas commits the
        // stroke after the touch sequence ends.
        tracked = nil
        isTracking = false
    }

    private func append(_ touch: UITouch, event: UIEvent, ending: Bool = false) {
        guard let view else { return }
        let zoom = max((view as? UIScrollView)?.zoomScale ?? 1, 0.0001)
        func sample(_ t: UITouch) -> StrokeSample {
            let p = t.preciseLocation(in: view)
            let pencil = t.type == .pencil
            return StrokeSample(location: CGPoint(x: p.x / zoom, y: p.y / zoom), time: t.timestamp,
                                force: t.force, maximumForce: t.maximumPossibleForce,
                                altitude: pencil ? t.altitudeAngle : .pi / 2,
                                azimuth: pencil ? t.azimuthAngle(in: view) : 0, isPencil: pencil)
        }
        let coalesced = event.coalescedTouches(for: touch) ?? [touch]
        for t in coalesced {
            let s = sample(t)
            if !samples.isEmpty && LiveStrokeBuilder.isReleaseOnly(s, ending: ending) { continue }
            // Skip exact repeats (no movement, no new pressure).
            if let last = samples.last, last.location == s.location, last.force == s.force { continue }
            samples.append(s)
        }
        if samples.isEmpty { samples.append(sample(touch)) }
        onUpdate?()
    }
}

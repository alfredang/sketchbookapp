import CoreGraphics
import Foundation

/// App-wide Apple Pencil feel, after Procreate's Actions → Prefs → Pressure
/// and Smoothing: a pressure curve plus Stabilization, Motion Filtering
/// (with Expression) and Pressure Smoothing. Applies to every brush whose
/// strokes the app renders itself (all but pencil / crayon / watercolor ink,
/// which PencilKit draws natively).
struct PenFeel: Codable, Equatable {
    /// Pressure curve handles in 0…1 (x = Pencil pressure, y = brush
    /// pressure), sorted by x. The first and last handles stay at x 0 and 1.
    var curve: [CGPoint] = PenFeel.linear
    /// More smoothing the faster you draw (Procreate "Stabilization"), 0…1.
    var stabilization: Double = 0
    /// Removes the extremes of shakes and wobbles, 0…1.
    var motionFiltering: Double = 0
    /// Adds some of the filtered character back, 0…1.
    var motionExpression: Double = 0
    /// Evens out sudden pressure changes, 0…1.
    var pressureSmoothing: Double = 0.25
    /// Two-finger tap undo / three-finger tap redo.
    var touchUndoGestures: Bool = true
    /// What a double-tap on Apple Pencil (2nd generation / Pro) does.
    var pencilDoubleTap: PencilTapAction = .undo
    var doubleTap: PencilTapAction = .undo
    var twoFingerTap: PencilTapAction = .undo
    var threeFingerTap: PencilTapAction = .redo
    var fourFingerTap: PencilTapAction = .fullScreen
    var squeeze: PencilTapAction = .eraser


    static let linear: [CGPoint] = [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 1)]
    static let maxHandles = 6

    /// Fraction of the Pencil's maximum force that counts as full pressure.
    /// A firm stroke rarely passes ~60% of `maximumPossibleForce`, so the
    /// curve's input is rescaled to make a firm (not crushing) press reach 1.
    static let fullPressureFraction: CGFloat = 0.6

    /// Brush pressure 0…1 for a Pencil touch. Finger touches have no pressure
    /// and count as full pressure (the curve's top).
    func pressure(force: CGFloat, maximumForce: CGFloat, isPencil: Bool) -> CGFloat {
        guard isPencil, maximumForce > 0 else { return evaluate(1) }
        let input = min(max(force / (maximumForce * PenFeel.fullPressureFraction), 0), 1)
        return evaluate(input)
    }

    /// The curve at `x`: a monotone cubic (Fritsch–Carlson) through the
    /// handles, so the curve never overshoots between them.
    func evaluate(_ x: CGFloat) -> CGFloat {
        let pts = PenFeel.normalised(curve)
        let x = min(max(x, 0), 1)
        guard pts.count >= 2 else { return x }
        let n = pts.count
        var d = [CGFloat](repeating: 0, count: n - 1)
        for i in 0..<(n - 1) {
            let dx = max(pts[i + 1].x - pts[i].x, 0.0001)
            d[i] = (pts[i + 1].y - pts[i].y) / dx
        }
        var m = [CGFloat](repeating: 0, count: n)
        m[0] = d[0]; m[n - 1] = d[n - 2]
        if n > 2 {
            for i in 1..<(n - 1) { m[i] = d[i - 1] * d[i] <= 0 ? 0 : (d[i - 1] + d[i]) / 2 }
        }
        for i in 0..<(n - 1) where d[i] == 0 { m[i] = 0; m[i + 1] = 0 }
        for i in 0..<(n - 1) where d[i] != 0 {
            let a = m[i] / d[i], b = m[i + 1] / d[i]
            let s = a * a + b * b
            if s > 9 { let t = 3 / s.squareRoot(); m[i] = t * a * d[i]; m[i + 1] = t * b * d[i] }
        }
        var k = 0
        while k < n - 2 && x > pts[k + 1].x { k += 1 }
        let h = max(pts[k + 1].x - pts[k].x, 0.0001)
        let t = (x - pts[k].x) / h
        let t2 = t * t, t3 = t2 * t
        let y = (2 * t3 - 3 * t2 + 1) * pts[k].y + (t3 - 2 * t2 + t) * h * m[k]
            + (-2 * t3 + 3 * t2) * pts[k + 1].y + (t3 - t2) * h * m[k + 1]
        return min(max(y, 0), 1)
    }

    /// Handles sorted, clamped to the unit square, with the ends pinned to
    /// x = 0 and x = 1.
    static func normalised(_ pts: [CGPoint]) -> [CGPoint] {
        var p = pts.map { CGPoint(x: min(max($0.x, 0), 1), y: min(max($0.y, 0), 1)) }
            .sorted { $0.x < $1.x }
        if p.count < 2 { return linear }
        p[0].x = 0
        p[p.count - 1].x = 1
        return p
    }

    var isLinear: Bool { PenFeel.normalised(curve) == PenFeel.linear }
}

/// Load / save the Pen Feel settings (UserDefaults, one JSON blob).
extension PenFeel {
    /// Every field is optional on decode, so settings saved by an older
    /// build keep their values when a new setting is added.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = PenFeel()
        curve = try c.decodeIfPresent([CGPoint].self, forKey: .curve) ?? d.curve
        stabilization = try c.decodeIfPresent(Double.self, forKey: .stabilization) ?? d.stabilization
        motionFiltering = try c.decodeIfPresent(Double.self, forKey: .motionFiltering) ?? d.motionFiltering
        motionExpression = try c.decodeIfPresent(Double.self, forKey: .motionExpression) ?? d.motionExpression
        pressureSmoothing = try c.decodeIfPresent(Double.self, forKey: .pressureSmoothing) ?? d.pressureSmoothing
        touchUndoGestures = try c.decodeIfPresent(Bool.self, forKey: .touchUndoGestures) ?? d.touchUndoGestures
        doubleTap = (try? c.decodeIfPresent(PencilTapAction.self, forKey: .doubleTap)) ?? d.doubleTap
        twoFingerTap = (try? c.decodeIfPresent(PencilTapAction.self, forKey: .twoFingerTap)) ?? d.twoFingerTap
        threeFingerTap = (try? c.decodeIfPresent(PencilTapAction.self, forKey: .threeFingerTap)) ?? d.threeFingerTap
        fourFingerTap = (try? c.decodeIfPresent(PencilTapAction.self, forKey: .fourFingerTap)) ?? d.fourFingerTap
        squeeze = (try? c.decodeIfPresent(PencilTapAction.self, forKey: .squeeze)) ?? d.squeeze
        pencilDoubleTap = (try? c.decodeIfPresent(PencilTapAction.self, forKey: .pencilDoubleTap)) ?? d.pencilDoubleTap
    }
}

/// Apple Pencil double-tap action (Procreate: Prefs → Gesture controls).
enum PencilTapAction: String, Codable, CaseIterable, Identifiable {
    case undo, redo, eraser, brush, smudge, fill, eyedropper, layers, colours, quickMenu, fullScreen, off
    var id: String { rawValue }
    var title: String {
        switch self {
        case .undo: return "Undo"
        case .eraser: return "Toggle eraser"
        case .redo: return "Redo"
        case .brush: return "Brush"
        case .smudge: return "Smudge"
        case .fill: return "Fill"
        case .eyedropper: return "Eyedropper"
        case .layers: return "Layers"
        case .colours: return "Colours"
        case .quickMenu: return "QuickMenu"
        case .fullScreen: return "Full screen"
        case .off: return "Do Nothing"
        }
    }
}

enum PenFeelStore {
    private static let key = "penFeel.v1"
    private static var cache: PenFeel?
    static let didChange = Notification.Name("PenFeelStore.didChange")

    static var current: PenFeel {
        get {
            if let cache { return cache }
            var loaded = PenFeel()
            if let data = UserDefaults.standard.data(forKey: key),
               let decoded = try? JSONDecoder().decode(PenFeel.self, from: data) {
                loaded = decoded
            }
            cache = loaded
            return loaded
        }
        set {
            cache = newValue
            if let data = try? JSONEncoder().encode(newValue) {
                UserDefaults.standard.set(data, forKey: key)
            }
            NotificationCenter.default.post(name: didChange, object: nil)
        }
    }

    static func reset() { current = PenFeel() }
}

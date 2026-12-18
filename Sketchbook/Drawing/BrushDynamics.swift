import PencilKit
import UIKit

/// How a brush responds to the hand, modelled on Procreate's Brush Studio
/// (Properties → Max/Min Size, Apple Pencil → Pressure, Dynamics → Speed and
/// Jitter, Taper, StreamLine). PencilKit gives only seven ink types, so these
/// are what make e.g. a Gel Pen (bold, even) look different from a Brush Pen
/// (hairline-to-bold swells) even though both are `.pen` ink.
struct BrushDynamics {
    /// The brush's own size limits in points: the global size slider maps onto
    /// this range (Procreate "Maximum / Minimum Size"). nil = derived from the
    /// brush's characteristic width.
    var sizeRange: ClosedRange<CGFloat>? = nil
    /// Pressure → Size, 0 = uniform width … 1 = hairline at light pressure.
    var pressureSize: CGFloat = 0.3
    /// Pressure → Opacity, 0 = none … 1 = faint at light pressure.
    var pressureOpacity: CGFloat = 0
    /// Speed → Size: + = thinner the faster you draw, − = thinner when slow.
    var speedSize: CGFloat = 0
    /// Speed → Opacity: + = fainter the faster you draw.
    var speedOpacity: CGFloat = 0
    /// Random, smoothly varying size / opacity along the stroke.
    var sizeJitter: CGFloat = 0
    var opacityJitter: CGFloat = 0
    /// Default Pressure Taper (0…1) for this brush's Brush Settings.
    var taper: Double = 0.1
    /// Default StreamLine (Stroke Smoothing, 0…1).
    var streamline: Double = 0.15
}

extension PKInk {
    /// Inks whose finished strokes must never be rebuilt point by point.
    /// PencilKit keeps hidden per-point texture state for them that the public
    /// `PKStrokePoint` initializer drops: even an exact copy renders about 30%
    /// thinner and fainter. Transform them with `PKStroke.transform` instead.
    var keepsNativePoints: Bool {
        switch inkType {
        case .pencil, .crayon, .watercolor: return true
        default: return false
        }
    }
}

extension PKStroke {
    /// Ruler and fallback strokes must match the opaque live monoline.
    func solidLine(ink: PKInk, diameter: CGFloat) -> PKStroke {
        let points = path.map { point in
            PKStrokePoint(location: point.location, timeOffset: point.timeOffset,
                          size: CGSize(width: diameter, height: diameter), opacity: 1,
                          force: 1, azimuth: 0, altitude: .pi / 2, secondaryScale: 1 / diameter)
        }
        return PKStroke(ink: ink, path: PKStrokePath(controlPoints: points, creationDate: path.creationDate),
                        transform: transform, mask: mask)
    }

    /// Expand nib dimensions without moving the stroke path. Captured samples
    /// carry force separately, while PencilKit fallback points already reflect it.
    func broadened(by factor: CGFloat, respondToPressure: Bool = false) -> PKStroke {
        let points = path.map { point -> PKStrokePoint in
            let pressure = respondToPressure ? 0.45 + 0.55 * min(1, max(0, point.force)) : 1
            let k = 1 + (factor - 1) * pressure
            let size = CGSize(width: point.size.width * k, height: point.size.height * k)
            return PKStrokePoint(location: point.location, timeOffset: point.timeOffset,
                                 size: size, opacity: point.opacity, force: point.force,
                                 azimuth: point.azimuth, altitude: point.altitude,
                                 secondaryScale: point.secondaryScale / k)
        }
        return PKStroke.rebuilt(ink: ink, points: points, creationDate: path.creationDate,
                                transform: transform, mask: mask)
    }

    /// Width and opacity factors that make a stroke built from NEW points of a
    /// textured ink (pencil / crayon / watercolor) cover the same area as the
    /// stroke PencilKit drew. Measured with the DEBUG probe: a rebuilt copy
    /// covers ~68% of the original's pixels; 1.4× width restores the coverage,
    /// 0.92× opacity keeps the total ink within a few percent.
    static let texturedRebuildWidth: CGFloat = 1.4
    static let texturedRebuildOpacity: CGFloat = 0.92

    /// A stroke from freshly built points. Use this, not `PKStroke(ink:path:)`,
    /// whenever the points come from `PKStrokePoint(...)`: for textured inks it
    /// compensates the thinning the public initializer causes (Shape Snap,
    /// perspective distort, brush-effect copies).
    static func rebuilt(ink: PKInk, points: [PKStrokePoint], creationDate: Date,
                        transform: CGAffineTransform = .identity, mask: UIBezierPath? = nil) -> PKStroke {
        var pts = points
        if ink.keepsNativePoints {
            let k = texturedRebuildWidth, o = texturedRebuildOpacity
            pts = points.map { p in
                PKStrokePoint(location: p.location, timeOffset: p.timeOffset,
                              size: CGSize(width: p.size.width * k, height: p.size.height * k),
                              opacity: p.opacity * o, force: p.force, azimuth: p.azimuth,
                              altitude: p.altitude, secondaryScale: p.secondaryScale)
            }
        }
        return PKStroke(ink: ink, path: PKStrokePath(controlPoints: pts, creationDate: creationDate),
                        transform: transform, mask: mask)
    }
}

enum BrushDynamicsEngine {

    /// Rewrite each point's width and opacity from pressure, speed, jitter
    /// and taper. Positions and timing are untouched, so it composes with
    /// Stroke Smoothing (run before) and brush effects (run after).
    ///
    /// `absolutePressure`: the points' `force` already holds the brush
    /// pressure 0…1 (Pen Feel curve applied, see `LiveStrokeBuilder`), so a
    /// light stroke stays light. Otherwise pressure is relative to the
    /// stroke's firmest point (strokes PencilKit recorded itself).
    static func apply(_ stroke: PKStroke, _ d: BrushDynamics, taper: Double,
                      absolutePressure: Bool = false) -> PKStroke {
        guard !stroke.ink.keepsNativePoints else { return stroke }
        let t = stroke.transform
        let src = Array(stroke.path)
        guard src.count >= 2 else { return stroke }
        let n = src.count
        let locs = src.map { $0.location.applying(t) }

        // Pressure 0…1 relative to the stroke's firmest point. Finger input
        // (no pressure spread) counts as full pressure everywhere.
        let forces = src.map { max($0.force, 0) }
        var pressure: [Double]
        if absolutePressure {
            pressure = forces.map { Double(min($0, 1)) }
        } else {
            let fMax = forces.max() ?? 0, fMin = forces.min() ?? 0
            let hasPressure = fMax > 0.01 && (fMax - fMin) > fMax * 0.05
            pressure = forces.map { hasPressure ? Double(min($0 / fMax, 1)) : 1 }
            pressure = smoothed(pressure, passes: 2)
        }

        // Speed (canvas pt/s) from neighbouring points.
        var speed = (0..<n).map { i -> Double in
            let a = max(i - 1, 0), b = min(i + 1, n - 1)
            let dt = max(src[b].timeOffset - src[a].timeOffset, 0.001)
            return Double(hypot(locs[b].x - locs[a].x, locs[b].y - locs[a].y)) / dt
        }
        speed = smoothed(speed, passes: 3).map { max(0, min(($0 - 150) / 1350, 1)) }

        // Cumulative distance (taper, jitter).
        var cum: [CGFloat] = [0]
        for i in 1..<n { cum.append(cum[i - 1] + hypot(locs[i].x - locs[i - 1].x, locs[i].y - locs[i - 1].y)) }
        let total = cum.last ?? 0
        let sizeNoise = d.sizeJitter > 0 ? noise(cum, wavelength: 18) : []
        let alphaNoise = d.opacityJitter > 0 ? noise(cum, wavelength: 12) : []

        // Rebase on one width so the dynamics fully define the shape.
        let widths = src.map { max($0.size.width, $0.size.height) }.sorted()
        let base = widths[min(Int(Double(widths.count) * 0.9), widths.count - 1)]

        // Taper length follows the brush width, not the stroke's length, so
        // the start of a stroke keeps its shape while the stroke grows (the
        // live preview re-runs this every frame).
        let span = max(min(CGFloat(taper) * min(max(base * 9, 24), 220), total * 0.45), 1)
        let pts: [PKStrokePoint] = (0..<n).map { i in
            let p = src[i], pr = CGFloat(pressure[i]), sp = CGFloat(speed[i])
            var size: CGFloat = 1
            size *= 1 - d.pressureSize * (1 - pow(pr, 0.9)) * 0.92
            size *= d.speedSize >= 0 ? 1 - d.speedSize * 0.65 * sp : 1 + d.speedSize * 0.65 * (1 - sp)
            if !sizeNoise.isEmpty { size *= 1 + d.sizeJitter * 0.6 * sizeNoise[i] }
            if taper > 0.001 {
                let f = min(1, min(cum[i], total - cum[i]) / span)
                size *= 0.12 + 0.88 * (f * f * (3 - 2 * f))
            }
            var alpha: CGFloat = 1
            alpha *= 1 - d.pressureOpacity * (1 - pr) * 0.85
            alpha *= d.speedOpacity >= 0 ? 1 - d.speedOpacity * 0.6 * sp : 1 + d.speedOpacity * 0.6 * (1 - sp)
            if !alphaNoise.isEmpty { alpha *= 1 - d.opacityJitter * 0.5 * (alphaNoise[i] + 1) / 2 }

            let w = base * size, h = base * size
            return PKStrokePoint(location: locs[i], timeOffset: p.timeOffset,
                                 size: CGSize(width: max(w, 0.4), height: max(h, 0.4)),
                                 opacity: max(0.05, min(p.opacity * alpha, 1)), force: p.force,
                                 azimuth: p.azimuth, altitude: p.altitude,
                                 secondaryScale: p.secondaryScale)
        }
        return PKStroke(ink: stroke.ink,
                        path: PKStrokePath(controlPoints: pts, creationDate: stroke.path.creationDate),
                        transform: .identity, mask: t == .identity ? stroke.mask : nil)
    }

    private static func smoothed(_ v: [Double], passes: Int) -> [Double] {
        guard v.count >= 3 else { return v }
        var a = v, b = v
        for _ in 0..<passes {
            for i in 1..<(a.count - 1) { b[i] = (a[i - 1] + 2 * a[i] + a[i + 1]) / 4 }
            swap(&a, &b)
        }
        return a
    }

    /// Smooth value noise in −1…1 along the stroke's length.
    private static func noise(_ cum: [CGFloat], wavelength: CGFloat) -> [CGFloat] {
        let knots = Int((cum.last ?? 0) / wavelength) + 2
        let values = (0..<knots).map { _ in StrokeRandom.cgFloat(in: -1...1) }
        return cum.map { d in
            let x = d / wavelength, i = Int(x), f = x - CGFloat(i)
            let e = f * f * (3 - 2 * f)
            return values[min(i, knots - 1)] * (1 - e) + values[min(i + 1, knots - 1)] * e
        }
    }
}

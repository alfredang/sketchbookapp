import PencilKit
import UIKit

/// Post-processing for a stroke the user just finished: Stroke Smoothing,
/// taper and Shape Snap. Runs once on tool-up (never while the stroke is live,
/// see the CanvasView coordinator) and returns brand-new PKStrokes, so undo,
/// the eraser and selection treat the result exactly like ink.
enum StrokeProcessing {

    /// How long the finger/Pencil must stay still at the end of a stroke
    /// before Shape Snap replaces it with a clean shape.
    static let snapHoldDuration: TimeInterval = 0.45

    // MARK: - Hold detection (Shape Snap trigger)

    /// Seconds the tool rested at the end of `stroke` before lifting. Combines
    /// trailing points that barely move (the Pencil keeps reporting while held)
    /// with the gap between the last point and tool-up (a still finger stops
    /// producing points).
    static func endHoldDuration(_ stroke: PKStroke, toolUp: Date) -> TimeInterval {
        let pts = Array(stroke.path)
        guard let last = pts.last else { return 0 }
        let lastTime = stroke.path.creationDate.addingTimeInterval(last.timeOffset)
        let gap = max(0, toolUp.timeIntervalSince(lastTime))
        var stillSince = last.timeOffset
        for p in pts.reversed() {
            if hypot(p.location.x - last.location.x, p.location.y - last.location.y) > 6 { break }
            stillSince = p.timeOffset
        }
        return gap + (last.timeOffset - stillSince)
    }

    /// Points of the stroke (drawing coordinates) with the resting tail
    /// removed, so the hold doesn't distort the fitted shape.
    static func movingPoints(_ stroke: PKStroke) -> [CGPoint] {
        let t = stroke.transform
        var pts = stroke.path.interpolatedPoints(by: .distance(2)).map { $0.location.applying(t) }
        if let last = pts.last {
            while pts.count > 2, let p = pts.dropLast().last,
                  hypot(p.x - last.x, p.y - last.y) < 2 { pts.removeLast() }
        }
        return pts
    }

    // MARK: - Shape Snap

    static func roundLoop(_ stroke: PKStroke) -> PKStroke? {
        let points = stroke.path.map { $0.location.applying(stroke.transform) }
        guard let loop = ShapeRecognizer.roundLoop(points) else { return nil }
        return rebuild(stroke, along: loop.points)
    }

    /// Replace `stroke` with the fitted shape, keeping its ink, colour and
    /// typical width. nil when no shape fits.
    static func snap(_ stroke: PKStroke) -> (PKStroke, ShapeRecognizer.Kind)? {
        guard let result = ShapeRecognizer.recognize(movingPoints(stroke)) else { return nil }
        return (rebuild(stroke, along: result.points), result.kind)
    }

    /// A stroke along `points` with the original's ink and median point
    /// attributes. Timing is distance-based at the original drawing speed:
    /// PencilKit's pen thins ink for very fast point spacing (see
    /// `StampEngine.solid`).
    static func rebuild(_ original: PKStroke, along points: [CGPoint]) -> PKStroke {
        let src = Array(original.path)
        let sizes = src.map { max($0.size.width, $0.size.height) }.sorted()
        let w = sizes.isEmpty ? 4 : sizes[sizes.count / 2]
        let mid = src.isEmpty ? nil : src[src.count / 2]
        let force = mid?.force ?? 1, azimuth = mid?.azimuth ?? 0, altitude = mid?.altitude ?? .pi / 2
        let opacity = mid?.opacity ?? 1
        let secondaryScale = mid?.secondaryScale ?? 1
        // Original drawing speed (canvas px / s), clamped to a sane range.
        let length = ShapeRecognizer.pathLength(src.map(\.location))
        let duration = max((src.last?.timeOffset ?? 0) - (src.first?.timeOffset ?? 0), 0.05)
        let speed = max(120, min(Double(length) / duration, 1600))
        var t = 0.0
        let cps: [PKStrokePoint] = points.enumerated().map { i, p in
            if i > 0 { t += max(Double(hypot(p.x - points[i - 1].x, p.y - points[i - 1].y)) / speed, 0.001) }
            return PKStrokePoint(location: p, timeOffset: t, size: CGSize(width: w, height: w),
                                 opacity: opacity, force: force, azimuth: azimuth, altitude: altitude,
                                 secondaryScale: secondaryScale)
        }
        return PKStroke.rebuilt(ink: original.ink, points: cps, creationDate: original.path.creationDate)
    }

    // MARK: - Stroke Smoothing + taper

    /// Smooth the stroke's path (positions only — pressure/width, opacity and
    /// timing are preserved per point) and optionally taper its ends.
    /// `amount` 0…1; 0 with no taper returns the stroke unchanged.
    static func smooth(_ stroke: PKStroke, amount: Double, taper: Double = 0) -> PKStroke {
        guard !stroke.ink.keepsNativePoints else { return stroke }
        guard amount > 0.001 || taper > 0.001 else { return stroke }
        let t = stroke.transform
        var pts = stroke.path.interpolatedPoints(by: .distance(2)).map { p in
            PKStrokePoint(location: p.location.applying(t), timeOffset: p.timeOffset, size: p.size,
                          opacity: p.opacity, force: p.force, azimuth: p.azimuth, altitude: p.altitude,
                          secondaryScale: p.secondaryScale)
        }
        guard pts.count >= 3 else { return stroke }

        if amount > 0.001 {
            // Repeated [1 2 1] binomial passes ≈ a Gaussian; endpoints pinned
            // so the stroke still starts and ends where it was drawn.
            var xs = pts.map(\.location.x), ys = pts.map(\.location.y)
            let passes = Int((amount * amount * 140).rounded())
            if passes > 0 {
                var nx = xs, ny = ys
                for _ in 0..<passes {
                    for i in 1..<(xs.count - 1) {
                        nx[i] = (xs[i - 1] + 2 * xs[i] + xs[i + 1]) / 4
                        ny[i] = (ys[i - 1] + 2 * ys[i] + ys[i + 1]) / 4
                    }
                    swap(&xs, &nx); swap(&ys, &ny)
                }
            }
            pts = pts.indices.map { i in
                let p = pts[i]
                return PKStrokePoint(location: CGPoint(x: xs[i], y: ys[i]), timeOffset: p.timeOffset,
                                     size: p.size, opacity: p.opacity, force: p.force,
                                     azimuth: p.azimuth, altitude: p.altitude,
                                     secondaryScale: p.secondaryScale)
            }
        }

        if taper > 0.001 {
            let locs = pts.map(\.location)
            var cum: [CGFloat] = [0]
            for i in 1..<locs.count {
                cum.append(cum[i - 1] + hypot(locs[i].x - locs[i - 1].x, locs[i].y - locs[i - 1].y))
            }
            let total = cum.last ?? 0
            let span = max(CGFloat(taper) * min(total * 0.35, 220), 1)
            pts = pts.indices.map { i in
                let p = pts[i]
                let f = min(1, min(cum[i], total - cum[i]) / span)
                let e = f * f * (3 - 2 * f)        // smoothstep
                let k = 0.12 + 0.88 * e
                return PKStrokePoint(location: p.location, timeOffset: p.timeOffset,
                                     size: CGSize(width: max(p.size.width * k, 0.5),
                                                  height: max(p.size.height * k, 0.5)),
                                     opacity: p.opacity, force: p.force,
                                     azimuth: p.azimuth, altitude: p.altitude,
                                     secondaryScale: p.secondaryScale)
            }
        }

        // Thin the dense resample back out (every other point is plenty).
        let thinned = pts.enumerated().filter { $0.offset % 2 == 0 || $0.offset == pts.count - 1 }.map(\.element)
        return PKStroke(ink: stroke.ink,
                        path: PKStrokePath(controlPoints: thinned, creationDate: stroke.path.creationDate),
                        transform: .identity, mask: t == .identity ? stroke.mask : nil)
    }
}

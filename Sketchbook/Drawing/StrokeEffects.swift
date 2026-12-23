import PencilKit
import UIKit

/// Post-processing a brush applies to each stroke when the Pencil lifts.
/// PencilKit only knows seven flat ink types; these effects turn one finished
/// stroke into several real `PKStroke`s (halo, bristle strands, particles …),
/// so the result stays vector ink — undo, lasso and the eraser all still work.
enum StrokeEffect {
    case naturalCloud(density: Double, softness: Double)
    /// User-selected grain and second tip, evaluated once per original path.
    case texture(BrushSettings)
    /// Soft translucent halo under the line; `core` adds a hot white centre.
    case glow(spread: CGFloat, core: Bool)
    /// Replace the line with `count` thin parallel strands (bristles, rails).
    case strands(count: Int, spread: CGFloat, jitter: CGFloat)
    /// Keep the line and add loose, wobbly copies (sketchy / charcoal).
    case sketchy(copies: Int, wobble: CGFloat)
    /// Bubble-letter look: the line with a lighter inner line.
    case outline(inner: UIColor)
    /// Offset darker copy underneath.
    case shadow(dx: CGFloat, dy: CGFloat, alpha: CGFloat)
    /// Break the line into dashes (lengths × width).
    case dashed(dash: CGFloat, gap: CGFloat)
    /// Hue shifts along the line; `range` 1 = full rainbow.
    case rainbow(segment: CGFloat, range: CGFloat)
    /// Zig-zag the path (lightning).
    case jagged(amplitude: CGFloat, step: CGFloat)
    /// Sprinkle particles (stars, hearts, leaves …) along the line.
    case sprinkle(StampStyle, every: CGFloat, size: CGFloat)
}

extension StrokeEffect {
    /// The effect replaces the drawn line rather than adding to it.
    var replacesLine: Bool {
        switch self {
        case .naturalCloud, .strands, .dashed, .rainbow, .jagged, .texture: return true
        case .glow, .sketchy, .outline, .shadow, .sprinkle: return false
        }
    }
}

enum StrokeEffects {

    static func apply(_ effects: [StrokeEffect], to strokes: [PKStroke]) -> [PKStroke] {
        if case let .texture(settings)? = effects.last {
            let base = apply(Array(effects.dropLast()), to: strokes)
            return textured(base, originals: strokes, settings: settings)
        }
        // Generate bristle offsets before particle bursts. Otherwise a new
        // burst advances the generator and moves every strand already drawn.
        let inked = effects.reduce(strokes) { current, effect in
            if case .sprinkle = effect { return current }
            if case let .naturalCloud(density, softness) = effect {
                return current.flatMap { NaturalCloud.render($0, density: density, softness: softness) }
            }
            return current.flatMap { apply(effect, to: $0) }
        }
        // Particle trails are computed ONCE from the original line (not once
        // per glow/strand copy) and laid on top of the transformed ink.
        var particles: [PKStroke] = []
        for case let .sprinkle(style, every, size) in effects {
            for stroke in strokes {
                let pts = samples(stroke)
                guard pts.count >= 2 else { continue }
                let width = averageWidth(pts)
                let found = StampEngine.along(pts.map(\.location), style: style,
                                              brushSize: max(width * size, 16),
                                              color: stroke.ink.color, every: every)
                particles += StampEngine.strokes(for: found)
            }
        }
        return inked + particles
    }

    // MARK: - Per-effect

    private static func apply(_ effect: StrokeEffect, to stroke: PKStroke) -> [PKStroke] {
        let pts = samples(stroke)
        guard pts.count >= 2 else { return [stroke] }
        let color = stroke.ink.color
        let width = averageWidth(pts)

        switch effect {
        case let .glow(spread, core):
            // Pen ink, not marker (1.12): marker halos multiplied with the
            // paint beneath once committed. Matched to the old marker look:
            // ~0.7× the width, ~0.62× the alpha.
            let wide = rebuild(stroke, pts, color: color.withAlphaComponent(alpha(color) * 0.1),
                               ink: .pen, widthScale: (1 + spread * 2.2) * 0.7)
            let mid = rebuild(stroke, pts, color: color.withAlphaComponent(alpha(color) * 0.19),
                              ink: .pen, widthScale: (1 + spread) * 0.7)
            var out = [wide, mid, stroke]
            if core {
                out.append(rebuild(stroke, pts, color: color.mixed(with: .white, amount: 0.85),
                                   ink: .pen, widthScale: 0.38))
            }
            return out

        case let .strands(count, spread, jitter):
            let normals = normalsOf(pts)
            return (0..<max(count, 1)).map { k in
                let f = count > 1 ? CGFloat(k) / CGFloat(count - 1) - 0.5 : 0
                let base = f * spread * width
                let off = base + StrokeRandom.cgFloat(in: -jitter...jitter) * width * 0.3
                let wScale = (2.2 / CGFloat(max(count, 1))) * (1 + StrokeRandom.cgFloat(in: -jitter...jitter) * 0.5)
                let a = alpha(color) * (jitter > 0 ? StrokeRandom.cgFloat(in: 0.55...1) : 1)
                // Bristles drop out at slightly different points.
                let trimStart = jitter > 0 ? Int(CGFloat(pts.count) * StrokeRandom.cgFloat(in: 0...0.08)) : 0
                let trimEnd = jitter > 0 ? Int(CGFloat(pts.count) * StrokeRandom.cgFloat(in: 0...0.12)) : 0
                let range = trimStart..<max(trimStart + 2, pts.count - trimEnd)
                let moved = range.map { i in
                    offset(pts[i], by: CGVector(dx: normals[i].dx * off, dy: normals[i].dy * off))
                }
                return rebuild(stroke, moved, color: color.withAlphaComponent(a),
                               ink: stroke.ink.inkType, widthScale: max(wScale, 0.08))
            }

        case let .sketchy(copies, wobble):
            let normals = normalsOf(pts)
            var out = [stroke]
            for _ in 0..<copies {
                let phase = StrokeRandom.cgFloat(in: 0...(2 * .pi))
                let freq = StrokeRandom.cgFloat(in: 0.01...0.03)
                let amp = wobble * width
                let moved = pts.enumerated().map { i, p -> PKStrokePoint in
                    let o = amp * sin(CGFloat(i) * freq * 6 + phase)
                    return offset(p, by: CGVector(dx: normals[i].dx * o, dy: normals[i].dy * o))
                }
                out.append(rebuild(stroke, moved, color: color.withAlphaComponent(alpha(color) * 0.45),
                                   ink: stroke.ink.inkType, widthScale: 0.6))
            }
            return out

        case let .outline(inner):
            return [stroke, rebuild(stroke, pts, color: inner.multiplyingAlpha(alpha(color)),
                                    ink: stroke.ink.inkType, widthScale: 0.5)]

        case let .shadow(dx, dy, a):
            let moved = pts.map { offset($0, by: CGVector(dx: dx * width, dy: dy * width)) }
            let shade = UIColor.black.withAlphaComponent(a * alpha(color))
            return [rebuild(stroke, moved, color: shade, ink: stroke.ink.inkType, widthScale: 1), stroke]

        case let .dashed(dash, gap):
            return segments(pts, on: dash * max(width, 2), off: gap * max(width, 2)).map {
                rebuild(stroke, $0, color: color, ink: stroke.ink.inkType, widthScale: 1)
            }

        case let .rainbow(segment, range):
            var (h, s, b, a) = color.hsba
            if range >= 0.5 { s = max(s, 0.8); b = max(b, 0.95) }
            let pieces = segments(pts, on: segment * max(width, 3), off: 0, overlap: true)
            return pieces.enumerated().map { i, piece in
                let t = CGFloat(i) / CGFloat(max(pieces.count, 8))
                let hue = (h + t * range).truncatingRemainder(dividingBy: 1)
                let c = UIColor(hue: hue, saturation: s, brightness: b, alpha: a)
                return rebuild(stroke, piece, color: c, ink: stroke.ink.inkType, widthScale: 1)
            }

        case let .jagged(amplitude, step):
            let normals = normalsOf(pts)
            let every = max(Int(step), 2)
            var moved: [PKStrokePoint] = []
            for i in stride(from: 0, to: pts.count, by: every) {
                let o = (i / every).isMultiple(of: 2) ? amplitude * width : -amplitude * width
                let jitter = o * StrokeRandom.cgFloat(in: 0.4...1.2)
                moved.append(offset(pts[i], by: CGVector(dx: normals[i].dx * jitter, dy: normals[i].dy * jitter)))
            }
            if let last = pts.last { moved.append(last) }
            return [rebuild(stroke, moved, color: color, ink: stroke.ink.inkType, widthScale: 1)]

        case .sprinkle, .texture, .naturalCloud:
            return [stroke]   // handled once in apply(_:to:)
        }
    }

    /// Fade the base ink as the textured ink takes over. Generate at most
    /// two additional paths even when the base has many bristle strands.
    private static func textured(_ base: [PKStroke], originals: [PKStroke], settings: BrushSettings) -> [PKStroke] {
        let amount = settings.grain == nil ? 0 : CGFloat(min(max(settings.grainAmount ?? 0.5, 0), 1))
        var output = base
        if amount > 0 {
            output = base.map { stroke in
                let color = stroke.ink.color.multiplyingAlpha(1 - amount * 0.9)
                return PKStroke(ink: PKInk(stroke.ink.inkType, color: color), path: stroke.path,
                                transform: stroke.transform, mask: stroke.mask)
            }
        }
        for original in originals {
            let points = samples(original)
            guard points.count >= 2 else {
                if amount > 0 { output.append(original) }
                continue
            }
            let color = original.ink.color
            if amount > 0 {
                let ink: PKInkingTool.InkType = settings.grain == .coarse ? .crayon : .pencil
                output.append(rebuild(original, points, color: color.multiplyingAlpha(amount), ink: ink, widthScale: 1))
            }
            if let tip = settings.secondTip {
                let ink: PKInkingTool.InkType
                switch tip {
                case .pen: ink = .pen
                case .marker: ink = .marker
                case .pencil: ink = .pencil
                case .crayon: ink = .crayon
                case .watercolor: ink = .watercolor
                }
                let distance = CGFloat(min(max(settings.tipOffset ?? 0.5, -1), 1))
                let width = CGFloat(min(max(settings.tipWidth ?? 0.5, 0.1), 1.5))
                let normals = normalsOf(points)
                let shifted = points.enumerated().map { i, p -> PKStrokePoint in
                    let d = distance * max(p.size.width, p.size.height)
                    return offset(p, by: CGVector(dx: normals[i].dx * d, dy: normals[i].dy * d))
                }
                output.append(rebuild(original, shifted, color: color, ink: ink, widthScale: width))
            }
        }
        return output
    }

    // MARK: - Path helpers

    /// Evenly spaced points along the stroke, in drawing coordinates.
    static func samples(_ stroke: PKStroke) -> [PKStrokePoint] {
        let t = stroke.transform
        return stroke.path.interpolatedPoints(by: .distance(3)).map { p in
            PKStrokePoint(location: p.location.applying(t), timeOffset: p.timeOffset,
                          size: p.size, opacity: p.opacity, force: p.force,
                          azimuth: p.azimuth, altitude: p.altitude, secondaryScale: p.secondaryScale)
        }
    }

    private static func averageWidth(_ pts: [PKStrokePoint]) -> CGFloat {
        pts.map { max($0.size.width, $0.size.height) }.reduce(0, +) / CGFloat(max(pts.count, 1))
    }

    private static func alpha(_ c: UIColor) -> CGFloat {
        var a: CGFloat = 1
        c.getRed(nil, green: nil, blue: nil, alpha: &a)
        return a
    }

    private static func normalsOf(_ pts: [PKStrokePoint]) -> [CGVector] {
        pts.indices.map { i in
            let a = pts[max(i - 2, 0)].location, b = pts[min(i + 2, pts.count - 1)].location
            let dx = b.x - a.x, dy = b.y - a.y
            let len = max(hypot(dx, dy), 0.0001)
            return CGVector(dx: -dy / len, dy: dx / len)
        }
    }

    private static func offset(_ p: PKStrokePoint, by v: CGVector) -> PKStrokePoint {
        PKStrokePoint(location: CGPoint(x: p.location.x + v.dx, y: p.location.y + v.dy),
                      timeOffset: p.timeOffset, size: p.size, opacity: p.opacity,
                      force: p.force, azimuth: p.azimuth, altitude: p.altitude,
                      secondaryScale: p.secondaryScale)
    }

    /// Split into pieces of length `on` separated by `off` (canvas px).
    private static func segments(_ pts: [PKStrokePoint], on: CGFloat, off: CGFloat,
                                 overlap: Bool = false) -> [[PKStrokePoint]] {
        var out: [[PKStrokePoint]] = []
        var current: [PKStrokePoint] = [pts[0]]
        var drawing = true
        var run: CGFloat = 0
        for i in 1..<pts.count {
            let d = hypot(pts[i].location.x - pts[i - 1].location.x,
                          pts[i].location.y - pts[i - 1].location.y)
            run += d
            if drawing { current.append(pts[i]) }
            if drawing && run >= on {
                if current.count >= 2 { out.append(current) }
                current = overlap ? [pts[i]] : []
                run = 0
                drawing = off <= 0
            } else if !drawing && run >= off {
                current = [pts[i]]
                run = 0
                drawing = true
            }
        }
        if drawing && current.count >= 2 { out.append(current) }
        return out
    }

    /// A new stroke over `pts` with a new colour / ink and scaled point widths.
    private static func rebuild(_ original: PKStroke, _ pts: [PKStrokePoint], color: UIColor,
                                ink: PKInkingTool.InkType, widthScale: CGFloat) -> PKStroke {
        let scaled = pts.map { p in
            PKStrokePoint(location: p.location, timeOffset: p.timeOffset,
                          size: CGSize(width: max(p.size.width * widthScale, 0.6),
                                       height: max(p.size.height * widthScale, 0.6)),
                          opacity: p.opacity, force: p.force,
                          azimuth: p.azimuth, altitude: p.altitude, secondaryScale: p.secondaryScale)
        }
        return PKStroke.rebuilt(ink: PKInk(ink, color: color), points: scaled,
                                creationDate: original.path.creationDate)
    }
}

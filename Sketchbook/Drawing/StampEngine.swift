import PencilKit
import SwiftUI
import UIKit

/// Recipe for a particle ("stamp") brush: which little shapes it scatters
/// along the drag, how densely, how big, how much they vary in colour.
/// Sizes, spacing and scatter are multiples of the brush size.
struct StampStyle {
    enum Shape: CaseIterable {
        case dot, sparkle, star6, star5, heart, ring, petal, leaf, flower,
             blade, dash, cross, flake, square, triangle, drop, ridge, puff
    }

    var shapes: [Shape]
    /// Relative weights (same order as `shapes`); empty = equal.
    var weights: [Double] = []
    /// Distance between bursts along the path.
    var spacing: CGFloat = 1.1
    /// Jitter radius around the path.
    var scatter: CGFloat = 2.2
    var perBurst: ClosedRange<Int> = 1...2
    /// Particle size range (× brush size). Dots use 15% of this.
    var size: ClosedRange<CGFloat> = 0.45...1.0
    var alpha: ClosedRange<CGFloat> = 0.35...1.0
    /// Random rotation either side of the base angle (radians).
    var rotationJitter: CGFloat = 0.6
    /// Base angle (radians). nil = 0; ignored when `followDirection`.
    var angle: CGFloat? = nil
    /// Rotate each particle to the stroke direction (plus `angle`).
    var followDirection = false
    /// 0 = brush colour only … 1 = any hue.
    var hueJitter: CGFloat = 0
    var brightnessJitter: CGFloat = 0
    var saturationJitter: CGFloat = 0
    var spacingJitter: CGFloat = 0
    var lateralJitter: CGFloat = 0
    var linearJitter: CGFloat = 0
    var falloff: CGFloat = 0
    /// Random mix toward white, 0…1 (glitter highlights, snow).
    var whiteMix: CGFloat = 0
    /// Lay particles on an even grid along the path (halftone, pixels).
    var regular = false

    static let cloudBank = StampStyle(shapes: [.puff], spacing: 0.32, scatter: 0.48,
        perBurst: 2...3, size: 0.48...1.42, alpha: 0.22...0.56, rotationJitter: 0, whiteMix: 0.24)

    /// The original Stardust sprinkle.
    static let stardust = StampStyle(shapes: [.dot, .sparkle, .star6], weights: [0.5, 0.35, 0.15])
}

/// One scattered particle, in canvas coordinates.
struct StampParticle: Identifiable {
    let id = UUID()
    var shape: StampStyle.Shape
    var center: CGPoint
    var size: CGFloat
    var rotation: CGFloat
    var color: UIColor
    /// The PencilKit strokes this particle is baked into, built once when it
    /// is sprinkled, and the live preview rendered from exactly those strokes
    /// (canvas-space rect), so lifting the pen changes nothing.
    var strokes: [PKStroke] = []
    var preview: UIImage?
    var previewRect: CGRect = .zero
}

/// The particle brush engine (generalised from the 1.4 Stardust brush).
/// While the finger/Pencil drags, particles render in a SwiftUI overlay; on
/// release they are baked into the active layer as ordinary PencilKit strokes,
/// so undo, lasso and the eraser treat them exactly like ink.
enum StampEngine {

    /// Hard cap so one long scrub can't produce an unmanageable drawing.
    static let maxParticlesPerStroke = 400

    /// Scatter particles between two drag points. `brushSize` is in canvas px.
    static func scatter(_ style: StampStyle, from previous: CGPoint?, to point: CGPoint,
                        brushSize: CGFloat, color: UIColor, emitted: Int = 0) -> [StampParticle] {
        let color = style.falloff > 0 ? color.multiplyingAlpha(exp(-style.falloff * CGFloat(emitted) / 32)) : color
        let jitter = style.spacingJitter > 0 ? StrokeRandom.cgFloat(in: -0.85...0.85) * style.spacingJitter : 0
        let spacing = max(brushSize * style.spacing * (1 + jitter), style.regular ? 3 : 6)
        guard let prev = previous else {
            return burst(style, at: point, direction: 0, brushSize: brushSize, color: color)
        }
        let dist = hypot(point.x - prev.x, point.y - prev.y)
        guard dist >= spacing else { return [] }
        let direction = atan2(point.y - prev.y, point.x - prev.x)
        let steps = min(Int(dist / spacing), 12)
        var out: [StampParticle] = []
        for s in 1...max(steps, 1) {
            let f = CGFloat(s) / CGFloat(max(steps, 1))
            let p = CGPoint(x: prev.x + (point.x - prev.x) * f,
                            y: prev.y + (point.y - prev.y) * f)
            out += burst(style, at: p, direction: direction, brushSize: brushSize, color: color)
        }
        return out
    }

    /// Particles along an existing path (used by "trail" ink brushes that
    /// sprinkle stars etc. beside the inked line).
    static func along(_ points: [CGPoint], style: StampStyle, brushSize: CGFloat,
                      color: UIColor, every: CGFloat) -> [StampParticle] {
        guard let first = points.first else { return [] }
        var out = burst(style, at: first, direction: 0, brushSize: brushSize, color: color)
        var travelled: CGFloat = 0
        let gap = max(brushSize * every, 6)
        for i in 1..<max(points.count, 1) {
            let a = points[i - 1], b = points[i]
            travelled += hypot(b.x - a.x, b.y - a.y)
            if travelled >= gap {
                travelled = 0
                out += burst(style, at: b, direction: atan2(b.y - a.y, b.x - a.x),
                             brushSize: brushSize, color: color)
            }
            if out.count >= maxParticlesPerStroke { break }
        }
        return out
    }

    private static func burst(_ style: StampStyle, at p: CGPoint, direction: CGFloat,
                              brushSize: CGFloat, color: UIColor) -> [StampParticle] {
        var particles: [StampParticle] = []
        let count = style.regular ? 1 : StrokeRandom.int(in: style.perBurst)
        for _ in 0..<count {
            let shape = pick(style)
            var c = p
            if !style.regular {
                let a = StrokeRandom.cgFloat(in: 0..<(2 * .pi))
                let r = brushSize * style.scatter * StrokeRandom.cgFloat(in: 0.15...1.0)
                c = CGPoint(x: p.x + r * cos(a), y: p.y + r * sin(a))
            }
            if style.lateralJitter > 0 || style.linearJitter > 0 {
                let a = StrokeRandom.cgFloat(in: -1...1) * style.linearJitter * brushSize
                let b = StrokeRandom.cgFloat(in: -1...1) * style.lateralJitter * brushSize
                c.x += a*cos(direction) - b*sin(direction)
                c.y += a*sin(direction) + b*cos(direction)
            }
            var size = brushSize * StrokeRandom.cgFloat(in: style.size)
            if shape == .dot && style.shapes.count > 1 { size *= 0.18 }
            let base = (style.followDirection ? direction : 0) + (style.angle ?? 0)
            let jitter = style.rotationJitter > 0
                ? StrokeRandom.cgFloat(in: -style.rotationJitter...style.rotationJitter) : 0
            particles.append(StampParticle(shape: shape, center: c, size: max(size, 2.5),
                                           rotation: base + jitter,
                                           color: vary(color, style: style)))
        }
        return particles
    }

    private static func pick(_ style: StampStyle) -> StampStyle.Shape {
        guard style.shapes.count > 1 else { return style.shapes.first ?? .dot }
        let w = style.weights.count == style.shapes.count
            ? style.weights : Array(repeating: 1, count: style.shapes.count)
        var roll = StrokeRandom.double(in: 0..<w.reduce(0, +))
        for (i, weight) in w.enumerated() {
            if roll < weight { return style.shapes[i] }
            roll -= weight
        }
        return style.shapes.last ?? .dot
    }

    /// Per-particle colour: hue/brightness jitter, white highlights, alpha.
    private static func vary(_ color: UIColor, style: StampStyle) -> UIColor {
        let (h0, s0, b0, a) = color.hsba
        var h = h0, s = s0, b = b0
        if style.hueJitter > 0 {
            h = (h + StrokeRandom.cgFloat(in: -style.hueJitter...style.hueJitter) + 1)
                .truncatingRemainder(dividingBy: 1)
            // Rainbow brushes must stay colourful even when the ink is black/grey.
            if style.hueJitter >= 0.5 { s = max(s, 0.75); b = max(b, 0.9) }
        }
        if style.saturationJitter > 0 {
            s = min(1, max(0, s + StrokeRandom.cgFloat(in: -style.saturationJitter...style.saturationJitter)))
        }
        if style.brightnessJitter > 0 {
            b = min(1, max(0, b + StrokeRandom.cgFloat(in: -style.brightnessJitter...style.brightnessJitter)))
        }
        var out = UIColor(hue: h, saturation: s, brightness: b, alpha: 1)
        if style.whiteMix > 0 {
            out = out.mixed(with: .white, amount: StrokeRandom.cgFloat(in: 0...style.whiteMix))
        }
        return out.withAlphaComponent(a * StrokeRandom.cgFloat(in: style.alpha))
    }

    // MARK: - Geometry

    /// Closed outline (canvas coordinates) for the filled shapes; nil for
    /// shapes drawn from strokes (dots, rays, rings, blades).
    static func outline(_ p: StampParticle) -> [CGPoint]? {
        let s = p.size
        var local: [CGPoint]
        switch p.shape {
        case .ridge:
            // Uneven, tapered notches leave broken edges on ridges and evergreen boughs.
            local = [CGPoint(x: 0, y: -0.56 * s)]
            for side: CGFloat in [1, -1] {
                let tiers = side > 0 ? [0, 1, 2, 3] : [3, 2, 1, 0]
                for tier in tiers {
                    let t = CGFloat(tier)
                    let reach = (0.19 + t * 0.095) * s * side
                    let y = (-0.24 + t * 0.21) * s
                    let tip = CGPoint(x: reach, y: y)
                    let notch = CGPoint(x: reach * 0.36, y: y - 0.06 * s)
                    local += side > 0 ? [tip, notch] : [notch, tip]
                }
                if side > 0 { local.append(CGPoint(x: 0, y: 0.47 * s)) }
            }
        case .star5:
            local = (0..<10).map { i in
                let r = (i.isMultiple(of: 2) ? 0.5 : 0.2) * s
                let a = CGFloat(i) * .pi / 5 - .pi / 2
                return CGPoint(x: r * cos(a), y: r * sin(a))
            }
        case .heart:
            local = (0..<28).map { i in
                let t = CGFloat(i) / 28 * 2 * .pi
                let x = 16 * pow(sin(t), 3)
                let y = -(13 * cos(t) - 5 * cos(2 * t) - 2 * cos(3 * t) - cos(4 * t))
                return CGPoint(x: x / 34 * s, y: y / 34 * s)
            }
        case .petal:
            local = ellipse(rx: s * 0.5, ry: s * 0.22, n: 18)
        case .leaf:
            // Almond: two arcs meeting at pointed tips.
            local = (0..<20).map { i in
                let t = CGFloat(i) / 20 * 2 * .pi
                return CGPoint(x: s * 0.5 * cos(t), y: s * 0.24 * sin(t) * abs(sin(t)).squareRoot())
            }
        case .square:
            let h = s * 0.35
            local = [CGPoint(x: -h, y: -h), CGPoint(x: h, y: -h), CGPoint(x: h, y: h), CGPoint(x: -h, y: h)]
        case .triangle:
            local = (0..<3).map { i in
                let a = CGFloat(i) * 2 * .pi / 3 - .pi / 2
                return CGPoint(x: s * 0.45 * cos(a), y: s * 0.45 * sin(a))
            }
        case .drop:
            // Teardrop pointing up (rotation 0).
            local = (0..<22).map { i in
                let t = CGFloat(i) / 22 * 2 * .pi
                let r = s * 0.3
                let x = r * sin(t) * (1 - cos(t)) * 0.55 / 0.55
                let y = -r * cos(t) * 1.3
                return CGPoint(x: x * 0.7, y: y)
            }
        default:
            return nil
        }
        let t = CGAffineTransform(rotationAngle: p.rotation)
        return local.map { $0.applying(t) }.map { CGPoint(x: $0.x + p.center.x, y: $0.y + p.center.y) }
    }

    private static func ellipse(rx: CGFloat, ry: CGFloat, n: Int) -> [CGPoint] {
        (0..<n).map { i in
            let t = CGFloat(i) / CGFloat(n) * 2 * .pi
            return CGPoint(x: rx * cos(t), y: ry * sin(t))
        }
    }

    /// The tapered rays (center, length, angle, maxWidth) for ray-built shapes.
    private static func rays(_ p: StampParticle) -> [(CGPoint, CGFloat, CGFloat, CGFloat)] {
        let s = p.size, c = p.center, r = p.rotation
        switch p.shape {
        case .sparkle:
            return [(c, s, r + .pi / 2, s * 0.22), (c, s * 0.7, r, s * 0.18)]
        case .star6:
            return (0..<3).map { (c, s, r + CGFloat($0) * .pi / 3, s * 0.16) }
        case .flake:
            var out = (0..<3).map { (c, s, r + CGFloat($0) * .pi / 3, max(s * 0.12, 1.8)) }
            // Little V branches on each of the six arms.
            for i in 0..<6 {
                let a = r + CGFloat(i) * .pi / 3
                let m = CGPoint(x: c.x + cos(a) * s * 0.28, y: c.y + sin(a) * s * 0.28)
                out.append((m, s * 0.28, a + .pi / 3, max(s * 0.09, 1.5)))
                out.append((m, s * 0.28, a - .pi / 3, max(s * 0.09, 1.5)))
            }
            return out
        case .dash:
            return [(c, s, r, max(s * 0.16, 2))]
        case .cross:
            return [(c, s, r, max(s * 0.14, 2)), (c, s, r + .pi / 2, max(s * 0.14, 2))]
        default:
            return []
        }
    }

    private static let puffBands: [(CGFloat, CGFloat)] = [
        (1, 0.06), (0.86, 0.13), (0.71, 0.22), (0.54, 0.27), (0.34, 0.24)
    ]

    // MARK: - Bake to PencilKit strokes

    static func strokes(for particles: [StampParticle]) -> [PKStroke] {
        var strokes: [PKStroke] = []
        for p in particles {
            switch p.shape {
            case .puff:
                // Concentric translucent dabs use the same falloff for preview and baked ink.
                for (diameter, opacity) in puffBands {
                    strokes.append(solid(points: [p.center, p.center],
                                         color: p.color.multiplyingAlpha(opacity), width: p.size * diameter))
                }
            case .dot:
                strokes.append(solid(points: [p.center, p.center],
                                                       color: p.color, width: p.size))
            case .ring:
                let r = p.size * 0.45
                let pts = (0...24).map { i -> CGPoint in
                    let t = CGFloat(i) / 24 * 2 * .pi
                    return CGPoint(x: p.center.x + r * cos(t), y: p.center.y + r * sin(t))
                }
                strokes.append(solid(points: pts, color: p.color,
                                                       width: max(p.size * 0.1, 2)))
                // Specular highlight dot.
                let hl = CGPoint(x: p.center.x - r * 0.45, y: p.center.y - r * 0.45)
                strokes.append(solid(points: [hl, hl],
                                                       color: p.color, width: max(p.size * 0.16, 2)))
            case .blade:
                strokes.append(blade(p))
            case .flower:
                for i in 0..<5 {
                    let a = p.rotation + CGFloat(i) * 2 * .pi / 5
                    let petal = StampParticle(shape: .petal,
                                              center: CGPoint(x: p.center.x + cos(a) * p.size * 0.28,
                                                              y: p.center.y + sin(a) * p.size * 0.28),
                                              size: p.size * 0.55, rotation: a, color: p.color)
                    strokes += filled(petal)
                }
                strokes.append(solid(points: [p.center, p.center],
                                                       color: p.color.mixed(with: .white, amount: 0.6),
                                                       width: p.size * 0.22))
            default:
                if outline(p) != nil {
                    strokes += filled(p)
                } else {
                    strokes += rayed(p)
                }
            }
        }
        return strokes
    }

    /// Solid shape fill as ONE stroke spiralling from the outline in to the
    /// centroid. One stroke matters: PencilKit composites each stroke on its
    /// own, so a translucent particle built from several overlapping strokes
    /// (the old concentric rings) went blotchy and soft where they overlapped,
    /// and looked "smudged" next to the flat live preview. Within one stroke
    /// overlaps do not build up (measured: 0.49 alpha vs 0.74 for two strokes).
    private static func filled(_ p: StampParticle) -> [PKStroke] {
        guard let poly = outline(p), poly.count >= 3 else { return [] }
        let cx = poly.map(\.x).reduce(0, +) / CGFloat(poly.count)
        let cy = poly.map(\.y).reduce(0, +) / CGFloat(poly.count)
        let w = max(p.size * 0.16, 1.4)
        // Outer ring inset by half the pen width, so the ink edge sits on the outline.
        let radius = max(p.size * 0.5, 1)
        var k = max(1 - (w * 0.5) / radius, 0.5)
        var path: [CGPoint] = []
        while k > 0.05 {
            let ring = poly.map { CGPoint(x: cx + ($0.x - cx) * k, y: cy + ($0.y - cy) * k) }
            path += ring + [ring[0]]
            k -= max(w * 0.7 / radius, 0.12)
        }
        path.append(CGPoint(x: cx, y: cy))
        return [solid(points: path, color: p.color, width: w, sharp: true)]
    }

    /// Ray-built shapes (sparkle, star6, flake, dash, cross): rays that cross
    /// at one centre become ONE stroke. Each ray is drawn tip to tip and the
    /// path returns along it to the centre before the next ray, so nothing
    /// shows between rays and no alpha builds up where they cross (see
    /// `filled`). Rays with their own centre (flake branches) get their own
    /// stroke. Tapers are linear, like the preview's diamonds.
    private static func rayed(_ p: StampParticle) -> [PKStroke] {
        let blunt = p.shape == .dash || p.shape == .cross
        let samples = 9
        var groups: [(center: CGPoint, locs: [CGPoint], ws: [CGFloat], maxW: CGFloat)] = []
        for (c, len, a, w) in rays(p) {
            let dir = CGVector(dx: cos(a), dy: sin(a))
            var ray: [(CGPoint, CGFloat)] = []
            for i in 0..<samples {
                let t = CGFloat(i) / CGFloat(samples - 1) * 2 - 1   // -1 ... 1
                let width = blunt ? w * (abs(t) > 0.8 ? 0.7 : 1) : max(w * (1 - abs(t)), 0.6)
                ray.append((CGPoint(x: c.x + dir.dx * len / 2 * t, y: c.y + dir.dy * len / 2 * t), width))
            }
            if let g = groups.indices.last, groups[g].center == c {
                // Back along the previous ray to the centre, then out to this ray's start.
                let prev = Array(zip(groups[g].locs, groups[g].ws).suffix(samples))
                let back = prev.reversed().prefix(samples / 2 + 1)
                let toStart = ray.prefix(samples / 2 + 1).reversed()
                groups[g].locs += back.map(\.0) + toStart.map(\.0) + ray.map(\.0)
                groups[g].ws += back.map(\.1) + toStart.map(\.1) + ray.map(\.1)
                groups[g].maxW = max(groups[g].maxW, w)
            } else {
                groups.append((c, ray.map(\.0), ray.map(\.1), w))
            }
        }
        return groups.map { solid(points: $0.locs, color: p.color, width: $0.maxW, widths: $0.ws, sharp: true) }
    }

    /// Pen stroke with slow, distance-based timing so PencilKit does not thin
    /// the ink as if it were a fast flick (dt = 1/240 made particles near
    /// invisible). A single point or a zero-length pair becomes a short segment,
    /// because a zero-length stroke renders as almost nothing.
    ///
    /// `sharp`: keep the corners. PencilKit draws a stroke as a smoothed
    /// (B-spline) curve through its points, which turned a 10-point star, a
    /// square or a triangle into a rounded blob and shortened sparkle rays
    /// (the "particles smudge on lift" report). Sharp strokes get a point
    /// every ~1 pt along each edge and every given point repeated three
    /// times, so the curve passes through the corners.
    static func solid(points: [CGPoint], color: UIColor, width: CGFloat,
                      widths: [CGFloat]? = nil, sharp: Bool = false) -> PKStroke {
        var pts = points
        var ws = widths
        if pts.count == 1 || (pts.count == 2 && pts[0] == pts[1]) {
            let c = pts[0], d = max(width * 0.12, 0.25)
            pts = [CGPoint(x: c.x - d, y: c.y), c, CGPoint(x: c.x + d, y: c.y)]
            ws = nil
        } else if sharp {
            (pts, ws) = sharpened(pts, widths: ws ?? Array(repeating: width, count: pts.count),
                                  step: max(min(width * 0.5, 1.5), 0.5))
        }
        var t = 0.0
        let cps: [PKStrokePoint] = pts.enumerated().map { i, pt in
            if i > 0 {
                let q = pts[i - 1]
                t += max(Double(hypot(pt.x - q.x, pt.y - q.y)) / 80, 0.02)
            }
            let w = ws.map { $0[min(i, $0.count - 1)] } ?? width
            return PKStrokePoint(location: pt, timeOffset: t, size: CGSize(width: w, height: w),
                                 opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        let ink = PKInkingTool(.pen, color: color, width: max(1, width)).ink
        return PKStroke(ink: ink, path: PKStrokePath(controlPoints: cps, creationDate: Date()))
    }

    /// Densify a polyline (a point every `step`) and triple each original
    /// vertex so PencilKit's smoothing keeps the shape's corners.
    private static func sharpened(_ pts: [CGPoint], widths: [CGFloat],
                                  step: CGFloat) -> ([CGPoint], [CGFloat]) {
        var outP: [CGPoint] = [], outW: [CGFloat] = []
        for i in pts.indices {
            let w = widths[min(i, widths.count - 1)]
            outP += [pts[i], pts[i], pts[i]]; outW += [w, w, w]
            guard i + 1 < pts.count else { break }
            let a = pts[i], b = pts[i + 1]
            let wb = widths[min(i + 1, widths.count - 1)]
            let n = Int((hypot(b.x - a.x, b.y - a.y) / step).rounded(.down))
            guard n > 1 else { continue }
            for k in 1..<n {
                let t = CGFloat(k) / CGFloat(n)
                outP.append(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
                outW.append(w + (wb - w) * t)
            }
        }
        return (outP, outW)
    }

    /// Grass blade: wide at the base (particle centre), curving to a hairline tip.
    private static func blade(_ p: StampParticle) -> PKStroke {
        let a = p.rotation - .pi / 2      // rotation 0 = pointing up
        let bend = StrokeRandom.cgFloat(in: -0.35...0.35)
        let samples = 10
        var locs: [CGPoint] = [], ws: [CGFloat] = []
        for i in 0..<samples {
            let t = CGFloat(i) / CGFloat(samples - 1)
            let ang = a + bend * t
            let along = p.size * t
            locs.append(CGPoint(x: p.center.x + cos(ang) * along, y: p.center.y + sin(ang) * along))
            ws.append(max(p.size * 0.2 * (1 - t), 1.4))
        }
        return solid(points: locs, color: p.color, width: p.size * 0.2, widths: ws)
    }

    /// One spike through `center`: hairline at both tips, `maxWidth` in the middle.
    static func taperedRay(center: CGPoint, length: CGFloat, angle: CGFloat,
                           maxWidth: CGFloat, color: UIColor, blunt: Bool = false) -> PKStroke {
        let dir = CGVector(dx: cos(angle), dy: sin(angle))
        let half = length / 2
        let samples = 9
        var locs: [CGPoint] = [], ws: [CGFloat] = []
        for i in 0..<samples {
            let t = CGFloat(i) / CGFloat(samples - 1) * 2 - 1   // -1 ... 1
            locs.append(CGPoint(x: center.x + dir.dx * half * t, y: center.y + dir.dy * half * t))
            ws.append(blunt ? maxWidth * (abs(t) > 0.8 ? 0.7 : 1)
                            : max(maxWidth * pow(1 - abs(t), 1.6), 1.2))
        }
        return solid(points: locs, color: color, width: maxWidth, widths: ws)
    }

    /// Build each particle's strokes and its preview image (rendered the way
    /// the canvas will draw it) at `pixelScale` pixels per canvas point.
    static func prepared(_ particles: [StampParticle], pixelScale: CGFloat) -> [StampParticle] {
        particles.map { p in
            var p = p
            p.strokes = strokes(for: [p])
            let drawing = PKDrawing(strokes: p.strokes)
            let rect = drawing.bounds.insetBy(dx: -1, dy: -1).integral
            if !p.strokes.isEmpty, rect.width > 0, rect.height > 0 {
                p.previewRect = rect
                p.preview = LayerCompositor.renderDrawing(drawing, rect: rect, scale: pixelScale)
            }
            return p
        }
    }

    // MARK: - Live preview (display coordinates)

    static func draw(_ p: StampParticle, in ctx: inout GraphicsContext, scale: CGFloat) {
        let color = Color(p.color)
        let c = CGPoint(x: p.center.x * scale, y: p.center.y * scale)
        let s = p.size * scale
        switch p.shape {
        case .puff:
            for (diameter, opacity) in puffBands {
                let d = s * diameter
                let rect = CGRect(x: c.x - d / 2, y: c.y - d / 2, width: d, height: d)
                ctx.fill(Path(ellipseIn: rect), with: .color(color.opacity(Double(opacity))))
            }
        case .dot:
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - s / 2, y: c.y - s / 2, width: s, height: s)),
                     with: .color(color))
        case .ring:
            let r = s * 0.45
            ctx.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)),
                       with: .color(color), lineWidth: max(s * 0.08, 1))
        case .blade:
            var path = Path()
            let a = p.rotation - .pi / 2
            path.move(to: CGPoint(x: c.x - cos(a + .pi / 2) * s * 0.07, y: c.y - sin(a + .pi / 2) * s * 0.07))
            path.addLine(to: CGPoint(x: c.x + cos(a) * s, y: c.y + sin(a) * s))
            path.addLine(to: CGPoint(x: c.x + cos(a + .pi / 2) * s * 0.07, y: c.y + sin(a + .pi / 2) * s * 0.07))
            path.closeSubpath()
            ctx.fill(path, with: .color(color))
        case .flower:
            for i in 0..<5 {
                let a = p.rotation + CGFloat(i) * 2 * .pi / 5
                let petal = StampParticle(shape: .petal,
                                          center: CGPoint(x: p.center.x + cos(a) * p.size * 0.28,
                                                          y: p.center.y + sin(a) * p.size * 0.28),
                                          size: p.size * 0.55, rotation: a, color: p.color)
                draw(petal, in: &ctx, scale: scale)
            }
        default:
            if let poly = outline(p) {
                var path = Path()
                path.addLines(poly.map { CGPoint(x: $0.x * scale, y: $0.y * scale) })
                path.closeSubpath()
                ctx.fill(path, with: .color(color))
            } else {
                var path = Path()
                for (rc, len, a, w) in rays(p) {
                    addSpike(&path, center: CGPoint(x: rc.x * scale, y: rc.y * scale),
                             length: len * scale, angle: a, width: w * scale)
                }
                ctx.fill(path, with: .color(color))
            }
        }
    }

    /// A slender diamond approximating one tapered ray.
    private static func addSpike(_ p: inout Path, center: CGPoint, length: CGFloat,
                                 angle: CGFloat, width: CGFloat) {
        let dir = CGVector(dx: cos(angle), dy: sin(angle))
        let norm = CGVector(dx: -dir.dy, dy: dir.dx)
        let half = length / 2, hw = max(width / 2, 0.6)
        p.move(to: CGPoint(x: center.x + dir.dx * half, y: center.y + dir.dy * half))
        p.addLine(to: CGPoint(x: center.x + norm.dx * hw, y: center.y + norm.dy * hw))
        p.addLine(to: CGPoint(x: center.x - dir.dx * half, y: center.y - dir.dy * half))
        p.addLine(to: CGPoint(x: center.x - norm.dx * hw, y: center.y - norm.dy * hw))
        p.closeSubpath()
    }
}

extension UIColor {
    /// Linear RGB mix toward `other` by `amount` (0…1), keeping this alpha.
    func mixed(with other: UIColor, amount: CGFloat) -> UIColor {
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 1
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 1
        getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        other.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        let t = max(0, min(1, amount))
        return UIColor(red: r1 + (r2 - r1) * t, green: g1 + (g2 - g1) * t,
                       blue: b1 + (b2 - b1) * t, alpha: a1)
    }
}

extension UIColor {
    /// Hue / saturation / brightness / alpha that works for ANY colour space
    /// (SwiftUI-bridged and grayscale colours can fail `getHue` directly).
    var hsba: (CGFloat, CGFloat, CGFloat, CGFloat) {
        let resolved = resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 1
        if !resolved.getRed(&r, green: &g, blue: &b, alpha: &a),
           let comps = resolved.cgColor.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                  intent: .defaultIntent, options: nil)?.components,
           comps.count >= 4 {
            r = comps[0]; g = comps[1]; b = comps[2]; a = comps[3]
        }
        var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, x: CGFloat = 1
        UIColor(red: r, green: g, blue: b, alpha: 1).getHue(&h, saturation: &s, brightness: &v, alpha: &x)
        return (h, s, v, a)
    }
}

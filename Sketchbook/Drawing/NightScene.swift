import UIKit

/// "Moonlit Night" — an original night-sky illustration (deep navy sky,
/// layered scalloped clouds, a glowing crescent moon and glowing stars),
/// painted procedurally so it is resolution-independent. Used as a page
/// template (full colour or line-art outline) and as a ready-made layered
/// sketch in the gallery (Sky / Clouds / Moon / Stars).
///
/// Everything is seeded, so the same picture is produced every time.
enum NightScene {

    enum Part: CaseIterable { case sky, clouds, moon, stars }

    private static let navy = UIColor(red: 0.05, green: 0.10, blue: 0.36, alpha: 1)

    /// One cloud band: a scalloped edge along a path; the area left/below the
    /// path is filled. Coordinates are unit (0…1 of width / height).
    private struct Band {
        var path: [CGPoint]
        var radius: CGFloat          // scallop radius, × canvas width
        var color: UIColor
        var mottle: CGFloat          // texture strength
        var seed: UInt64
    }

    private static let backBand = Band(
        path: [p(0.52, -0.06), p(0.50, 0.12), p(0.53, 0.30), p(0.60, 0.46), p(0.71, 0.57),
               p(0.84, 0.61), p(0.95, 0.58), p(1.06, 0.55)],
        radius: 0.05, color: UIColor(red: 0.20, green: 0.36, blue: 0.70, alpha: 1), mottle: 0.5, seed: 11)

    private static let cloudBands: [Band] = [
        Band(path: [p(0.38, -0.06), p(0.41, 0.10), p(0.38, 0.27), p(0.41, 0.44), p(0.48, 0.61),
                    p(0.60, 0.71), p(0.75, 0.75), p(0.90, 0.73), p(1.06, 0.71)],
             radius: 0.06, color: UIColor(red: 0.47, green: 0.62, blue: 0.86, alpha: 1), mottle: 1, seed: 21),
        Band(path: [p(0.13, -0.06), p(0.21, 0.10), p(0.23, 0.30), p(0.30, 0.50), p(0.38, 0.69),
                    p(0.51, 0.81), p(0.70, 0.87), p(0.88, 0.88), p(1.06, 0.86)],
             radius: 0.07, color: UIColor(red: 0.62, green: 0.76, blue: 0.93, alpha: 1), mottle: 0.9, seed: 31),
        Band(path: [p(-0.06, 0.16), p(0.07, 0.31), p(0.12, 0.50), p(0.20, 0.68), p(0.31, 0.85),
                    p(0.46, 0.95), p(0.62, 1.06)],
             radius: 0.075, color: UIColor(red: 0.76, green: 0.86, blue: 0.97, alpha: 1), mottle: 0.7, seed: 41),
    ]

    private static func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

    // MARK: - Public

    private static var cache: [String: UIImage] = [:]

    /// The whole picture flattened (for the template background).
    static func composite(size: CGSize) -> UIImage {
        cached("all-\(size.width)x\(size.height)") {
            render(size) { c, s in Part.allCases.forEach { draw($0, c, s) } }
        }
    }

    /// One part on a transparent background (for the layered gallery sketch).
    static func image(_ part: Part, size: CGSize) -> UIImage {
        render(size) { c, s in draw(part, c, s) }
    }

    /// Light line-art version to paint over.
    static func outline(size: CGSize) -> UIImage {
        cached("outline-\(size.width)x\(size.height)") {
            render(size) { c, s in drawOutline(c, s) }
        }
    }

    /// A layered starter sketch for the gallery.
    static func makeDocument() -> SketchDocument {
        let size = SketchDocument.defaultSize
        var doc = SketchDocument(title: "Moonlit Night", template: .blank, size: size,
                                 backgroundHex: "#0D1A5C")
        var stars = Layer(name: "Stars", imageData: image(.stars, size: size).pngData())
        stars.blendMode = .screen
        doc.layers = [
            Layer(name: "Sky", imageData: image(.sky, size: size).pngData()),
            Layer(name: "Clouds", imageData: image(.clouds, size: size).pngData()),
            Layer(name: "Moon", imageData: image(.moon, size: size).pngData()),
            stars,
            Layer(name: "Layer 5"),
        ]
        doc.activeLayerIndex = doc.layers.count - 1
        doc.thumbnailData = LayerCompositor.thumbnail(doc).pngData()
        return doc
    }

    // MARK: - Rendering

    private static func cached(_ key: String, _ make: () -> UIImage) -> UIImage {
        if let img = cache[key] { return img }
        let img = make()
        cache[key] = img
        return img
    }

    private static func render(_ size: CGSize, _ body: (CGContext, CGSize) -> Void) -> UIImage {
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            body(ctx.cgContext, size)
        }
    }

    private static func draw(_ part: Part, _ c: CGContext, _ s: CGSize) {
        switch part {
        case .sky:
            navy.setFill()
            c.fill(CGRect(origin: .zero, size: s))
            // Subtle radial lift behind where the moon sits.
            radial(c, center: CGPoint(x: s.width * 0.66, y: s.height * 0.38),
                   radius: s.height * 0.75, inner: UIColor(red: 0.12, green: 0.2, blue: 0.5, alpha: 0.6))
            drawBand(backBand, c, s)
        case .clouds:
            cloudBands.forEach { drawBand($0, c, s) }
        case .moon:
            drawMoon(c, s)
        case .stars:
            drawStars(c, s)
        }
    }

    // MARK: Clouds

    private static func bandGeometry(_ band: Band, _ s: CGSize) -> (fill: CGPath, circles: [CGRect]) {
        var rng = SeededRandom(seed: band.seed)
        let pts = band.path.map { CGPoint(x: $0.x * s.width, y: $0.y * s.height) }
        let r = band.radius * s.width
        var circles: [CGRect] = []
        for i in 1..<pts.count {
            let a = pts[i - 1], b = pts[i]
            let len = hypot(b.x - a.x, b.y - a.y)
            let n = max(Int(len / (r * 1.25)), 1)
            for k in 0..<n {
                let t = CGFloat(k) / CGFloat(n)
                let rr = r * (0.85 + rnd(&rng) * 0.35)
                let cx = a.x + (b.x - a.x) * t, cy = a.y + (b.y - a.y) * t
                circles.append(CGRect(x: cx - rr, y: cy - rr, width: rr * 2, height: rr * 2))
            }
        }
        let poly = CGMutablePath()
        poly.addLines(between: pts + [CGPoint(x: s.width * 1.1, y: s.height * 1.1),
                                      CGPoint(x: -s.width * 0.1, y: s.height * 1.1),
                                      CGPoint(x: -s.width * 0.1, y: -s.height * 0.1)])
        poly.closeSubpath()
        let fill = CGMutablePath()
        fill.addPath(poly)
        circles.forEach { fill.addEllipse(in: $0) }
        return (fill, circles)
    }

    private static func drawBand(_ band: Band, _ c: CGContext, _ s: CGSize) {
        let (shape, circles) = bandGeometry(band, s)
        var rng = SeededRandom(seed: band.seed &+ 99)
        let unit = s.width / 2048

        // Soft drop shadow separates the band from the one behind it.
        c.saveGState()
        c.setShadow(offset: CGSize(width: 10 * unit, height: -6 * unit), blur: 40 * unit,
                    color: navy.withAlphaComponent(0.45).cgColor)
        band.color.setFill()
        c.addPath(shape); c.fillPath()
        c.restoreGState()

        // Mottled watercolour texture, clipped to the band.
        c.saveGState()
        c.addPath(shape); c.clip()
        let bounds = shape.boundingBoxOfPath.intersection(CGRect(origin: .zero, size: s))
        let blobs = Int(140 * band.mottle)
        for _ in 0..<blobs {
            let center = CGPoint(x: bounds.minX + rnd(&rng) * bounds.width,
                                 y: bounds.minY + rnd(&rng) * bounds.height)
            let radius = (20 + rnd(&rng) * 140) * unit
            let darker = rnd(&rng) < 0.55
            let tone = darker ? band.color.mixed(with: navy, amount: 0.35)
                              : band.color.mixed(with: .white, amount: 0.35)
            radial(c, center: center, radius: radius,
                   inner: tone.withAlphaComponent((0.12 + rnd(&rng) * 0.22) * band.mottle))
        }
        // Fine speckle grain.
        for _ in 0..<Int(5000 * band.mottle) {
            let x = bounds.minX + rnd(&rng) * bounds.width
            let y = bounds.minY + rnd(&rng) * bounds.height
            let d = (0.8 + rnd(&rng) * 1.8) * unit
            let tone = rnd(&rng) < 0.5 ? band.color.mixed(with: navy, amount: 0.4)
                                        : band.color.mixed(with: .white, amount: 0.4)
            tone.withAlphaComponent(0.12 + rnd(&rng) * 0.25).setFill()
            c.fillEllipse(in: CGRect(x: x, y: y, width: d, height: d))
        }
        c.restoreGState()

        // Fuzzy, dry-brush edge around every scallop.
        band.color.withAlphaComponent(0.7).setFill()
        for circle in circles {
            let cx = circle.midX, cy = circle.midY, r = circle.width / 2
            for _ in 0..<70 {
                let a = rnd(&rng) * 2 * .pi
                let rr = r + (rnd(&rng) * 7 - 2) * unit
                let d = (1 + rnd(&rng) * 2.2) * unit
                c.fillEllipse(in: CGRect(x: cx + cos(a) * rr - d / 2, y: cy + sin(a) * rr - d / 2,
                                         width: d, height: d))
            }
        }
    }

    // MARK: Moon

    private static func moonGeometry(_ s: CGSize) -> (disk: CGRect, cutter: CGRect) {
        let R = s.height * 0.21
        let cx = s.width * 0.66, cy = s.height * 0.38
        let disk = CGRect(x: cx - R, y: cy - R, width: R * 2, height: R * 2)
        let cr = R * 0.86
        let ccx = cx + R * 0.40, ccy = cy - R * 0.30
        return (disk, CGRect(x: ccx - cr, y: ccy - cr, width: cr * 2, height: cr * 2))
    }

    private static func drawMoon(_ c: CGContext, _ s: CGSize) {
        let (disk, cutter) = moonGeometry(s)
        let unit = s.width / 2048
        // Big soft glow (the Gaussian-blur glow layer).
        radial(c, center: CGPoint(x: disk.midX - disk.width * 0.1, y: disk.midY + disk.height * 0.1),
               radius: disk.width * 1.05, inner: UIColor.white.withAlphaComponent(0.45))

        // Crescent = disk minus cutter (even-odd clip).
        c.saveGState()
        let cut = CGMutablePath()
        cut.addRect(CGRect(origin: .zero, size: s))
        cut.addEllipse(in: cutter)
        c.addPath(cut); c.clip(using: .evenOdd)
        c.setShadow(offset: .zero, blur: 50 * unit, color: UIColor.white.withAlphaComponent(0.9).cgColor)
        UIColor(red: 0.97, green: 0.98, blue: 1, alpha: 1).setFill()
        c.fillEllipse(in: disk)
        c.setShadow(offset: .zero, blur: 0, color: nil)
        // Fuzzy rim.
        var rng = SeededRandom(seed: 77)
        UIColor.white.withAlphaComponent(0.85).setFill()
        let r = disk.width / 2
        for _ in 0..<900 {
            let a = rnd(&rng) * 2 * .pi
            let rr = r + (rnd(&rng) * 6 - 2) * unit
            let d = (1 + rnd(&rng) * 2) * unit
            c.fillEllipse(in: CGRect(x: disk.midX + cos(a) * rr - d / 2,
                                     y: disk.midY + sin(a) * rr - d / 2, width: d, height: d))
        }
        c.restoreGState()
    }

    // MARK: Stars

    private static func starPositions(_ s: CGSize) -> [(CGPoint, CGFloat)] {
        var rng = SeededRandom(seed: 5)
        let (disk, _) = moonGeometry(s)
        var out: [(CGPoint, CGFloat)] = []
        while out.count < 30 {
            let pt = CGPoint(x: (0.03 + rnd(&rng) * 0.94) * s.width, y: (0.04 + rnd(&rng) * 0.9) * s.height)
            if disk.insetBy(dx: -disk.width * 0.15, dy: -disk.height * 0.15).contains(pt) { continue }
            out.append((pt, 0.6 + rnd(&rng) * 0.6))
        }
        return out
    }

    private static func drawStars(_ c: CGContext, _ s: CGSize) {
        let unit = s.width / 2048
        for (pt, k) in starPositions(s) {
            radial(c, center: pt, radius: 34 * k * unit, inner: UIColor.white.withAlphaComponent(0.55))
            radial(c, center: pt, radius: 12 * k * unit, inner: UIColor.white.withAlphaComponent(0.9))
            UIColor.white.setFill()
            let d = 6 * k * unit
            c.fillEllipse(in: CGRect(x: pt.x - d / 2, y: pt.y - d / 2, width: d, height: d))
            // Faint four-point twinkle.
            c.setStrokeColor(UIColor.white.withAlphaComponent(0.5).cgColor)
            c.setLineWidth(1.4 * unit)
            let l = 26 * k * unit
            c.move(to: CGPoint(x: pt.x - l, y: pt.y)); c.addLine(to: CGPoint(x: pt.x + l, y: pt.y))
            c.move(to: CGPoint(x: pt.x, y: pt.y - l)); c.addLine(to: CGPoint(x: pt.x, y: pt.y + l))
            c.strokePath()
        }
    }

    // MARK: Outline (line art to paint over)

    private static func drawOutline(_ c: CGContext, _ s: CGSize) {
        let unit = s.width / 2048
        let ink = UIColor(red: 0.35, green: 0.47, blue: 0.68, alpha: 0.7)
        let w = 3 * unit
        UIColor.white.setFill()
        c.fill(CGRect(origin: .zero, size: s))
        c.setLineJoin(.round)

        // Bands back → front: stroke the union, then fill it white so only the
        // outer scalloped edge stays visible.
        for band in [backBand] + cloudBands {
            let (shape, _) = bandGeometry(band, s)
            c.setStrokeColor(ink.cgColor); c.setLineWidth(w * 2)
            c.addPath(shape); c.strokePath()
            UIColor.white.setFill()
            c.addPath(shape); c.fillPath()
        }

        // Crescent moon.
        let (disk, cutter) = moonGeometry(s)
        c.setStrokeColor(ink.cgColor); c.setLineWidth(w * 2)
        c.strokeEllipse(in: disk)
        UIColor.white.setFill(); c.fillEllipse(in: disk)
        c.saveGState()
        c.addEllipse(in: disk.insetBy(dx: -w, dy: -w)); c.clip()
        c.setStrokeColor(ink.cgColor); c.strokeEllipse(in: cutter)
        UIColor.white.setFill(); c.fillEllipse(in: cutter.insetBy(dx: w, dy: w))
        c.restoreGState()

        // Stars as small five-point outlines.
        c.setLineWidth(w)
        for (pt, k) in starPositions(s) {
            let r = 16 * k * unit
            let path = CGMutablePath()
            for i in 0..<10 {
                let rr = i.isMultiple(of: 2) ? r : r * 0.42
                let a = CGFloat(i) * .pi / 5 - .pi / 2
                let q = CGPoint(x: pt.x + rr * cos(a), y: pt.y + rr * sin(a))
                i == 0 ? path.move(to: q) : path.addLine(to: q)
            }
            path.closeSubpath()
            c.addPath(path); c.strokePath()
        }
    }

    // MARK: Helpers

    private static func rnd(_ rng: inout SeededRandom) -> CGFloat {
        CGFloat(rng.next() % 1_000_000) / 1_000_000
    }

    /// Soft radial dab: `inner` at the centre fading to transparent.
    private static func radial(_ c: CGContext, center: CGPoint, radius: CGFloat, inner: UIColor) {
        let colors = [inner.cgColor, inner.withAlphaComponent(0).cgColor] as CFArray
        guard let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors,
                                 locations: [0, 1]) else { return }
        c.drawRadialGradient(g, startCenter: center, startRadius: 0, endCenter: center,
                             endRadius: radius, options: [])
    }
}

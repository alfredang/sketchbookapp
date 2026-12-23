import Accelerate
import UIKit

/// Smudge tool settings (persisted).
struct SmudgeSettings: Equatable {
    /// Dab diameter in canvas points.
    var size: CGFloat = 40
    /// How far colour is dragged, 0…1 (Procreate's smudge strength): low
    /// values blend softly in place, 100% pulls paint like a wet finger.
    var strength: Double = 0.7
    /// Where the soft edge begins (0 = soft all the way to the centre).
    var hardness: Double = 0.2
    var useBrushTip = false
    var wetPaint = false
    var dilution = 0.4
    var paintPickup = 0.5

    static let sizeRange: ClosedRange<CGFloat> = 4...150
    static let strengthRange: ClosedRange<Double> = 0.05...1

    private static let sizeKey = "smudgeSize", strengthKey = "smudgeStrength"

    static func load() -> SmudgeSettings {
        var s = SmudgeSettings()
        let d = UserDefaults.standard
        if let v = d.object(forKey: sizeKey) as? Double { s.size = min(max(CGFloat(v), sizeRange.lowerBound), sizeRange.upperBound) }
        if let v = d.object(forKey: strengthKey) as? Double { s.strength = min(max(v, strengthRange.lowerBound), strengthRange.upperBound) }
        s.useBrushTip = d.bool(forKey: "smudgeBrushTip")
        s.wetPaint = d.bool(forKey: "smudgeWetPaint")
        if let v = d.object(forKey: "smudgeDilution") as? Double { s.dilution = min(max(v, 0), 1) }
        if let v = d.object(forKey: "smudgePickup") as? Double { s.paintPickup = min(max(v, 0), 1) }
        return s
    }

    func save() {
        UserDefaults.standard.set(Double(size), forKey: Self.sizeKey)
        UserDefaults.standard.set(strength, forKey: Self.strengthKey)
        let d = UserDefaults.standard
        d.set(useBrushTip, forKey: "smudgeBrushTip")
        d.set(wetPaint, forKey: "smudgeWetPaint")
        d.set(dilution, forKey: "smudgeDilution")
        d.set(paintPickup, forKey: "smudgePickup")
    }
}

/// One smudge stroke on one layer's pixels.
///
/// The layer (raster + strokes) is baked into a premultiplied RGBA bitmap.
/// Soft round dabs are laid along the path, `spacing` apart; each dab blends
/// the paint it CARRIES into the pixels under it, then picks up some of what
/// was there. Premultiplied maths means smudging into transparency drags
/// and thins the paint, as on a Procreate layer. The per-dab work runs in
/// vDSP so it stays fast in Debug builds (plain Swift loops do not).
final class SmudgeSession {
    let layerID: UUID
    let pixelWidth: Int
    let pixelHeight: Int
    /// Bitmap pixels per canvas point (1 for every shipped canvas).
    let scale: CGFloat
    static let tileSize = 256
    var tileColumns: Int { (pixelWidth + Self.tileSize - 1) / Self.tileSize }
    /// A dab changed pixels (an untouched session commits nothing).
    private(set) var changed = false
    /// Tiles touched since the last `takeDirtyTiles()`.
    private var dirtyTiles = Set<Int>()

    private let eraseDiameter: CGFloat?
    private let context: CGContext
    private let pixels: UnsafeMutablePointer<UInt8>
    private let bytesPerRow: Int
    private let alphaLocked: Bool
    /// Dab patch side (pixels) and float count (side² × RGBA).
    private let side: Int
    private let count: Int
    private let mask: UnsafeMutablePointer<Float>
    private let carried: UnsafeMutablePointer<Float>
    private let patch: UnsafeMutablePointer<Float>
    private let work: UnsafeMutablePointer<Float>
    private let out: UnsafeMutablePointer<Float>
    /// Dab spacing in pixels, and as a fraction of the diameter.
    private let spacing: CGFloat
    private let spacingFraction: Double
    /// Share of the carried paint replaced by the canvas at each dab.
    private let pickup: Float
    private let pigment: [Float]?
    private let dilution: Float
    private let wetStrength: Double
    private let profile: RGBProfile
    private var last: CGPoint?
    private var lastPressure: CGFloat = 1
    private var sinceDab: CGFloat = 0

    /// `image` is the layer at canvas size (or `scale`× it).
    init?(image: CGImage, canvasSize: CGSize, layerID: UUID, settings: SmudgeSettings, alphaLocked: Bool,
          profile: RGBProfile = .sRGB, tip: CGImage? = nil, paint: UIColor? = nil, eraseWidth: CGFloat? = nil) {
        self.profile = profile
        let space = profile.space
        if settings.wetPaint, let paint {
            let rgba = profile.components(of: paint)
            let alpha = Float(rgba[3]) * 255
            pigment = [Float(rgba[0]) * alpha, Float(rgba[1]) * alpha, Float(rgba[2]) * alpha, alpha]
        } else {
            pigment = nil
        }
        dilution = Float(min(max(settings.dilution, 0), 1))
        wetStrength = pigment == nil ? 1 : settings.strength
        let w = image.width, h = image.height
        guard w > 0, h > 0, canvasSize.width > 0,
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                                      | CGBitmapInfo.byteOrder32Big.rawValue),
              let data = ctx.data else { return nil }
        let rect = CGRect(x: 0, y: 0, width: w, height: h)
        ctx.clear(rect)
        ctx.setBlendMode(.copy)
        ctx.interpolationQuality = .none
        ctx.draw(image, in: rect)
        self.context = ctx
        self.pixels = data.bindMemory(to: UInt8.self, capacity: w * 4 * h)
        self.bytesPerRow = w * 4
        self.pixelWidth = w
        self.pixelHeight = h
        self.scale = CGFloat(w) / canvasSize.width
        self.eraseDiameter = eraseWidth.map { $0 * CGFloat(w) / canvasSize.width }
        self.layerID = layerID
        self.alphaLocked = alphaLocked

        let diameter = max(settings.size * scale, 2)
        let side = Int(ceil(diameter)) + 2
        self.side = side
        self.count = side * side * 4
        // Fine spacing: each dab re-stamps the carried paint one step on, so
        // coarse steps print its edges as a comb of stripes (10% of the
        // diameter showed bands every 4 px on a 40 pt tip).
        self.spacing = min(max(1, diameter * 0.025), 3)
        self.spacingFraction = Double(spacing / diameter)
        // Strength = how much of the carried paint survives one diameter of
        // travel; spread over the dabs in that diameter.
        let survive = pigment == nil ? pow(min(settings.strength, 0.995), 1.2) : 1 - min(max(settings.paintPickup, 0), 1)
        self.pickup = Float(1 - pow(survive, spacingFraction))

        func buffer() -> UnsafeMutablePointer<Float> {
            let p = UnsafeMutablePointer<Float>.allocate(capacity: side * side * 4)
            p.initialize(repeating: 0, count: side * side * 4)
            return p
        }
        mask = buffer(); carried = buffer(); patch = buffer(); work = buffer(); out = buffer()

        let texture = tip.flatMap { Self.tipAlpha($0, side: side) }
        // Soft round tip: 1 inside `hardness`, smoothstep down to 0 at the rim.
        let r = Double(diameter) / 2, c = Double(side) / 2
        let hard = min(max(settings.hardness, 0), 0.95)
        for j in 0..<side {
            for i in 0..<side {
                let d = hypot(Double(i) + 0.5 - c, Double(j) + 0.5 - c) / r
                var m = 0.0
                if d < 1 {
                    let t = max(0, (d - hard) / (1 - hard))
                    m = 1 - t * t * (3 - 2 * t)
                }
                if let texture { m *= texture[j * side + i] }
                let k = (j * side + i) * 4
                for ch in 0..<4 { mask[k + ch] = Float(m) }
            }
        }
    }

    /// Resample once per stroke, outside the per-dab loop.
    private static func tipAlpha(_ image: CGImage, side: Int) -> [Double]? {
        guard let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
                                  bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
              let bytes = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        let samples = withExtendedLifetime(ctx) {
            (0..<(side * side)).map { bytes[$0 * 4 + 3] }
        }
        guard let peak = samples.max(), peak > 0 else { return nil }
        return samples.map { Double($0) / Double(peak) }
    }

    deinit {
        for p in [mask, carried, patch, work, out] { p.deallocate() }
    }

    // MARK: - Stroke

    /// Touch down at `point` (canvas points): the tip loads the paint under it.
    func begin(at point: CGPoint, pressure: CGFloat) {
        let p = CGPoint(x: point.x * scale, y: point.y * scale)
        last = p
        lastPressure = pressure
        sinceDab = 0
        if let width = eraseDiameter { clear(from: p, to: p, width: width); return }
        readPatch(origin: origin(p))
        if let pigment {
            // Interpolate premultiplied channels, including alpha, so transparent
            // pixels cannot contribute black fringes.
            for i in 0..<count {
                carried[i] = patch[i] * dilution + pigment[i % 4] * (1 - dilution)
            }
        } else {
            carried.update(from: patch, count: count)
        }
    }

    /// Drag to `point`: dabs every `spacing` along the segment.
    func move(to point: CGPoint, pressure: CGFloat) {
        let p = CGPoint(x: point.x * scale, y: point.y * scale)
        guard let from = last else { begin(at: point, pressure: pressure); return }
        if let width = eraseDiameter {
            if p != from { clear(from: from, to: p, width: width) }
            last = p
            return
        }
        let dx = p.x - from.x, dy = p.y - from.y
        let dist = hypot(dx, dy)
        guard dist > 0.01 else { return }
        var d = spacing - sinceDab
        while d <= dist {
            let t = d / dist
            dab(at: CGPoint(x: from.x + dx * t, y: from.y + dy * t),
                pressure: lastPressure + (pressure - lastPressure) * t)
            d += spacing
        }
        sinceDab = dist - (d - spacing)
        last = p
        lastPressure = pressure
    }

    // Clear continuous round-ended segments in the exact bitmap used by
    // the tiled preview. Pressure, brush grain and lift cannot thin the cut.
    private func clear(from a: CGPoint, to b: CGPoint, width: CGFloat) {
        // A pixel can overlap the tip even when its centre lies just
        // outside. Include half a pixel diagonal to clear edge coverage.
        let radius = width * 0.5 + sqrt(CGFloat(0.5))
        let radius2 = radius * radius
        let dx = b.x - a.x, dy = b.y - a.y
        let length2 = dx * dx + dy * dy
        let y0 = max(0, Int(floor(min(a.y, b.y) - radius)))
        let y1 = min(pixelHeight, Int(ceil(max(a.y, b.y) + radius)))
        guard y0 < y1 else { return }
        var left = pixelWidth, right = 0
        for row in y0..<y1 {
            let y = CGFloat(row) + 0.5 - a.y
            // Limit each scan to the part of the segment near this row.
            let t0 = dy == 0 ? 0 : max(0, y / dy - radius / abs(dy))
            let t1 = dy == 0 ? 1 : min(1, y / dy + radius / abs(dy))
            guard t0 <= t1 else { continue }
            let lo = max(0, Int(floor(a.x + min(t0 * dx, t1 * dx) - radius)))
            let hi = min(pixelWidth, Int(ceil(a.x + max(t0 * dx, t1 * dx) + radius)))
            guard lo < hi else { continue }
            let line = pixels + row * bytesPerRow
            for col in lo..<hi where line[col * 4 + 3] != 0 {
                let x = CGFloat(col) + 0.5 - a.x
                let t = length2 == 0 ? 0 : min(1, max(0, (x * dx + y * dy) / length2))
                let u = x - t * dx, v = y - t * dy
                guard u * u + v * v <= radius2 else { continue }
                // The hit test and the write use the very same pixel. No
                // second path rasterization or rounding of tiny segments.
                memset(line + col * 4, 0, 4)
                left = min(left, col)
                right = max(right, col + 1)
            }
        }
        guard left < right else { return }
        changed = true
        markDirty((left, right, y0, y1))
    }

    // MARK: - Dab

    private func origin(_ center: CGPoint) -> (x: Int, y: Int) {
        let half = CGFloat(side) / 2
        return (Int((center.x - half).rounded()), Int((center.y - half).rounded()))
    }

    /// The part of a patch at `o` that lies on the canvas.
    private func clipped(_ o: (x: Int, y: Int)) -> (x0: Int, x1: Int, y0: Int, y1: Int)? {
        let x0 = max(o.x, 0), x1 = min(o.x + side, pixelWidth)
        let y0 = max(o.y, 0), y1 = min(o.y + side, pixelHeight)
        return x0 < x1 && y0 < y1 ? (x0, x1, y0, y1) : nil
    }

    /// Canvas pixels under the patch → `patch` (off-canvas = transparent).
    private func readPatch(origin o: (x: Int, y: Int)) {
        // Interior dabs overwrite every channel. Only edge dabs need zero padding.
        if o.x < 0 || o.y < 0 || o.x + side > pixelWidth || o.y + side > pixelHeight {
            vDSP_vclr(patch, 1, vDSP_Length(count))
        }
        guard let c = clipped(o) else { return }
        let len = vDSP_Length((c.x1 - c.x0) * 4)
        for y in c.y0..<c.y1 {
            let src = pixels + y * bytesPerRow + c.x0 * 4
            let dst = patch + ((y - o.y) * side + (c.x0 - o.x)) * 4
            vDSP_vfltu8(src, 1, dst, 1, len)
        }
    }

    private func dab(at center: CGPoint, pressure: CGFloat) {
        let o = origin(center)
        readPatch(origin: o)
        let n = vDSP_Length(count)
        if let c = clipped(o) {
            // Coverage over one diameter of travel follows pressure; spread
            // over the dabs in that diameter so spacing doesn't change it.
            let p = Double(min(max(pressure, 0), 1))
            let coverage = (0.18 + 0.8 * pow(p, 1.3)) * wetStrength
            var amount = Float(1 - pow(1 - coverage, spacingFraction))
            // out = patch + (carried − patch) · mask · amount
            vDSP_vsub(patch, 1, carried, 1, work, 1, n)
            vDSP_vmul(work, 1, mask, 1, work, 1, n)
            vDSP_vsma(work, 1, &amount, patch, 1, out, 1, n)
            if alphaLocked { keepAlpha() }
            var lo: Float = 0, hi: Float = 255
            vDSP_vclip(out, 1, &lo, &hi, out, 1, n)
            let len = vDSP_Length((c.x1 - c.x0) * 4)
            for y in c.y0..<c.y1 {
                let src = out + ((y - o.y) * side + (c.x0 - o.x)) * 4
                vDSP_vfixru8(src, 1, pixels + y * bytesPerRow + c.x0 * 4, 1, len)
            }
            markDirty(c)
            changed = true
        }
        // Pick up what was under the tip: carried += (patch − carried) · pickup
        var k = pickup
        vDSP_vintb(carried, 1, patch, 1, &k, carried, 1, n)
    }

    /// Alpha Lock: keep each pixel's coverage, take only the new colour:
    /// rgb · a0 / a1 (capped at a0), alpha = a0. Dragging transparency over
    /// locked paint therefore leaves its colour as it was. vDSP with stride
    /// 4 over the alpha channel (a scalar loop took 0.45 ms a dab in Debug).
    private func keepAlpha() {
        let px = vDSP_Length(side * side)
        let denom = work, ratio = work + side * side
        var one: Float = 1, zero: Float = 0
        vDSP_vthr(out + 3, 4, &one, denom, 1, px)              // max(a1, 1)
        vDSP_vdiv(denom, 1, patch + 3, 4, ratio, 1, px)        // a0 / max(a1, 1)
        for ch in 0..<3 {
            vDSP_vmul(out + ch, 4, ratio, 1, out + ch, 4, px)
            vDSP_vmin(out + ch, 4, patch + 3, 4, out + ch, 4, px)
        }
        vDSP_vsadd(patch + 3, 4, &zero, out + 3, 4, px)        // alpha = a0
    }

    private func markDirty(_ c: (x0: Int, x1: Int, y0: Int, y1: Int)) {
        let t = Self.tileSize, cols = tileColumns
        for row in (c.y0 / t)...((c.y1 - 1) / t) {
            for col in (c.x0 / t)...((c.x1 - 1) / t) { dirtyTiles.insert(row * cols + col) }
        }
    }

    // MARK: - Output

    func takeDirtyTiles() -> Set<Int> {
        defer { dirtyTiles.removeAll(keepingCapacity: true) }
        return dirtyTiles
    }

    /// Pixel rect of a tile.
    func tileRect(_ index: Int) -> CGRect {
        let t = Self.tileSize, cols = tileColumns
        let x = (index % cols) * t, y = (index / cols) * t
        return CGRect(x: x, y: y, width: min(t, pixelWidth - x), height: min(t, pixelHeight - y))
    }

    /// A copy of one tile's current pixels.
    func tileImage(_ index: Int) -> CGImage? {
        let r = tileRect(index)
        let w = Int(r.width), h = Int(r.height), x = Int(r.minX), y = Int(r.minY)
        guard w > 0, h > 0 else { return nil }
        var data = Data(count: w * h * 4)
        data.withUnsafeMutableBytes { raw in
            guard let dst = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
            for row in 0..<h {
                (dst + row * w * 4).update(from: pixels + (y + row) * bytesPerRow + x * 4, count: w * 4)
            }
        }
        return Self.image(data: data, width: w, height: h, space: profile.space)
    }

    /// The whole bitmap as it stands.
    func makeImage() -> CGImage? {
        // A display snapshot may outlive subsequent direct buffer writes.
        // Never share its backing storage with the mutable session.
        let data = Data(bytes: pixels, count: pixelHeight * bytesPerRow)
        return Self.image(data: data, width: pixelWidth, height: pixelHeight, space: profile.space)
    }

    private static func image(data: Data, width: Int, height: Int, space: CGColorSpace) -> CGImage? {
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: width * 4, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue
                                                | CGBitmapInfo.byteOrder32Big.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}

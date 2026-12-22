import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit

/// Procreate-style adjustments applied to the active layer with live-tunable
/// parameters (unlike `SketchFilter`, which is one-shot). Each adjustment
/// declares its controls; `AdjustmentEngine.apply` runs the Core Image
/// pipeline with the chosen values. Mirrors Procreate's Adjustments menu:
/// colour adjustments (HSB, Colour Balance, Curves, Gradient Map), its
/// filters (Gaussian / Motion / Perspective Blur, Noise, Sharpen, Bloom,
/// Glitch, Halftone, Chromatic Aberration, Liquify, Clone), plus Opacity and
/// Gradient Fill.
enum SketchAdjustment: String, CaseIterable, Identifiable {
    // Colour
    case opacity
    case hsb
    case colorBalance
    case curves
    case gradientMap
    case gradientFill
    // Blur
    case gaussianBlur
    case motionBlur
    case perspectiveBlur
    // Stylize
    case noise
    case sharpen
    case bloom
    case glitch
    case halftone
    case chromaticAberration
    case liquify
    case clone

    var id: String { rawValue }

    var title: String {
        switch self {
        case .opacity: return "Opacity"
        case .hsb: return "Hue, Saturation, Brightness"
        case .colorBalance: return "Colour Balance"
        case .curves: return "Curves"
        case .gradientMap: return "Gradient Map"
        case .gradientFill: return "Gradient Fill"
        case .gaussianBlur: return "Gaussian Blur"
        case .motionBlur: return "Motion Blur"
        case .perspectiveBlur: return "Perspective Blur"
        case .noise: return "Noise"
        case .sharpen: return "Sharpen"
        case .bloom: return "Bloom"
        case .glitch: return "Glitch"
        case .halftone: return "Halftone"
        case .chromaticAberration: return "Chromatic Aberration"
        case .liquify: return "Liquify"
        case .clone: return "Clone"
        }
    }

    /// One line shown under the title in the menu and on the detail page.
    var subtitle: String {
        switch self {
        case .opacity: return "Fade the whole layer"
        case .hsb: return "Shift colour, vibrancy and lightness"
        case .colorBalance: return "Tint shadows, midtones or highlights"
        case .curves: return "Reshape tones overall or per channel"
        case .gradientMap: return "Recolour shadows → highlights with a gradient"
        case .gradientFill: return "Paint a smooth colour gradient"
        case .gaussianBlur: return "Soft, out-of-focus blur"
        case .motionBlur: return "Streaks of fast movement"
        case .perspectiveBlur: return "Zoom burst or directional blur"
        case .noise: return "Film grain, clouds, billows or ridges"
        case .sharpen: return "Crisp up the detail"
        case .bloom: return "Glowing light around bright areas"
        case .glitch: return "Digital and analogue video glitches"
        case .halftone: return "Comic, screen-print or newspaper dots"
        case .chromaticAberration: return "Lens-style red/blue colour fringes"
        case .liquify: return "Twirl, pinch, expand, crystals, vortex"
        case .clone: return "Copy one area of the layer onto another"
        }
    }

    var systemImage: String {
        switch self {
        case .opacity: return "circle.dashed"
        case .hsb: return "slider.horizontal.3"
        case .colorBalance: return "circle.lefthalf.filled"
        case .curves: return "point.bottomleft.forward.to.point.topright.scurvepath"
        case .gradientMap: return "circle.and.line.horizontal"
        case .gradientFill: return "square.fill.on.square.fill"
        case .gaussianBlur: return "drop.halffull"
        case .motionBlur: return "wind"
        case .perspectiveBlur: return "scope"
        case .noise: return "circle.dotted"
        case .sharpen: return "triangle"
        case .bloom: return "sun.max"
        case .glitch: return "tv.and.mediabox"
        case .halftone: return "circle.grid.3x3"
        case .chromaticAberration: return "rainbow"
        case .liquify: return "tornado"
        case .clone: return "square.on.square.dashed"
        }
    }

    /// Menu grouping, mirroring Procreate's Adjustments panel sections.
    static var color: [SketchAdjustment] { [.opacity, .hsb, .colorBalance, .curves, .gradientMap, .gradientFill] }
    static var blur: [SketchAdjustment] { [.gaussianBlur, .motionBlur, .perspectiveBlur] }
    static var stylize: [SketchAdjustment] {
        [.noise, .sharpen, .bloom, .glitch, .halftone, .chromaticAberration, .liquify, .clone]
    }

    /// Uses the Gradient Library picker.
    var usesGradient: Bool { self == .gradientMap || self == .gradientFill }

    /// Controls for this adjustment. `options` turns a control into a mode
    /// picker; `px` values are in canvas pixels (scaled for the preview).
    var parameters: [AdjustmentParam] {
        switch self {
        case .hsb:
            return [AdjustmentParam(key: "hue", label: "Hue", range: -180...180, initial: 0, unit: "°"),
                    AdjustmentParam(key: "saturation", label: "Saturation", range: 0...2, initial: 1),
                    AdjustmentParam(key: "brightness", label: "Brightness", range: -0.5...0.5, initial: 0)]
        case .colorBalance:
            return [.mode("range", "Tones", ["Shadows", "Midtones", "Highlights"], initial: 1),
                    AdjustmentParam(key: "cr", label: "Cyan ↔ Red", range: -1...1, initial: 0),
                    AdjustmentParam(key: "mg", label: "Magenta ↔ Green", range: -1...1, initial: 0),
                    AdjustmentParam(key: "yb", label: "Yellow ↔ Blue", range: -1...1, initial: 0)]
        case .curves:
            return [.mode("channel", "Channel", ["All", "Red", "Green", "Blue"]),
                    AdjustmentParam(key: "shadows", label: "Shadows", range: -0.25...0.25, initial: 0),
                    AdjustmentParam(key: "midtones", label: "Midtones", range: -0.25...0.25, initial: 0),
                    AdjustmentParam(key: "highlights", label: "Highlights", range: -0.25...0.25, initial: 0)]
        case .gradientMap:
            return [AdjustmentParam(key: "intensity", label: "Intensity", range: 0...1, initial: 1),
                    AdjustmentParam(key: "reverse", label: "Reverse", range: 0...1, initial: 0, options: ["Off", "On"])]
        case .gradientFill:
            return [.mode("style", "Style", ["Linear", "Radial", "Angular"]),
                    .mode("coverage", "Fill", ["Artwork Only", "Whole Layer"]),
                    AdjustmentParam(key: "angle", label: "Angle", range: -180...180, initial: 90, unit: "°"),
                    AdjustmentParam(key: "cx", label: "Centre X", range: 0...100, initial: 50, unit: "%"),
                    AdjustmentParam(key: "cy", label: "Centre Y", range: 0...100, initial: 50, unit: "%"),
                    AdjustmentParam(key: "intensity", label: "Opacity", range: 0...1, initial: 1)]
        case .opacity:
            return [AdjustmentParam(key: "opacity", label: "Opacity", range: 0...1, initial: 0.6)]
        case .gaussianBlur:
            return [AdjustmentParam(key: "radius", label: "Radius", range: 0...40, initial: 8, unit: "px")]
        case .motionBlur:
            return [AdjustmentParam(key: "radius", label: "Distance", range: 0...40, initial: 20, unit: "px"),
                    AdjustmentParam(key: "angle", label: "Angle", range: -180...180, initial: 0, unit: "°")]
        case .perspectiveBlur:
            return [.mode("mode", "Mode", ["Positional", "Directional"]),
                    AdjustmentParam(key: "amount", label: "Amount", range: 0...60, initial: 20, unit: "px"),
                    AdjustmentParam(key: "angle", label: "Direction", range: -180...180, initial: 0, unit: "°"),
                    AdjustmentParam(key: "cx", label: "Centre X", range: 0...100, initial: 50, unit: "%"),
                    AdjustmentParam(key: "cy", label: "Centre Y", range: 0...100, initial: 50, unit: "%")]
        case .noise:
            return [.mode("type", "Type", ["Grain", "Clouds", "Billows", "Ridges"]),
                    AdjustmentParam(key: "amount", label: "Amount", range: 0...1, initial: 0.35),
                    AdjustmentParam(key: "scale", label: "Scale", range: 1...100, initial: 30, unit: "%"),
                    AdjustmentParam(key: "seed", label: "Variation", range: 1...50, initial: 7)]
        case .sharpen:
            return [AdjustmentParam(key: "sharpness", label: "Amount", range: 0...2, initial: 0.7)]
        case .bloom:
            return [AdjustmentParam(key: "transition", label: "Transition", range: 0...1, initial: 0.7),
                    AdjustmentParam(key: "size", label: "Size", range: 1...60, initial: 16, unit: "px"),
                    AdjustmentParam(key: "burn", label: "Burn", range: 0...2, initial: 0.6)]
        case .glitch:
            return [.mode("type", "Type", ["Artifact", "Wave", "Signal", "Diverge"]),
                    AdjustmentParam(key: "amount", label: "Amount", range: 0...1, initial: 0.5),
                    AdjustmentParam(key: "bands", label: "Bands", range: 4...40, initial: 14),
                    AdjustmentParam(key: "seed", label: "Variation", range: 1...50, initial: 7)]
        case .halftone:
            return [.mode("style", "Style", ["Full Colour", "Screen Print", "Newspaper"]),
                    AdjustmentParam(key: "width", label: "Dot Size", range: 4...40, initial: 12, unit: "px")]
        case .chromaticAberration:
            return [.mode("mode", "Mode", ["Displacement", "Perspective"]),
                    AdjustmentParam(key: "offset", label: "Amount", range: 0...24, initial: 6, unit: "px"),
                    AdjustmentParam(key: "angle", label: "Angle", range: -180...180, initial: 0, unit: "°"),
                    AdjustmentParam(key: "cx", label: "Centre X", range: 0...100, initial: 50, unit: "%"),
                    AdjustmentParam(key: "cy", label: "Centre Y", range: 0...100, initial: 50, unit: "%")]
        case .liquify:
            return [.mode("mode", "Mode", ["Twirl", "Pinch", "Expand", "Crystals", "Vortex"]),
                    AdjustmentParam(key: "strength", label: "Strength", range: -1...1, initial: 0.5),
                    AdjustmentParam(key: "radius", label: "Size", range: 5...100, initial: 40, unit: "%"),
                    AdjustmentParam(key: "cx", label: "Centre X", range: 0...100, initial: 50, unit: "%"),
                    AdjustmentParam(key: "cy", label: "Centre Y", range: 0...100, initial: 50, unit: "%")]
        case .clone:
            return [AdjustmentParam(key: "sx", label: "Copy From X", range: 0...100, initial: 30, unit: "%"),
                    AdjustmentParam(key: "sy", label: "Copy From Y", range: 0...100, initial: 50, unit: "%"),
                    AdjustmentParam(key: "tx", label: "Paste To X", range: 0...100, initial: 70, unit: "%"),
                    AdjustmentParam(key: "ty", label: "Paste To Y", range: 0...100, initial: 50, unit: "%"),
                    AdjustmentParam(key: "size", label: "Size", range: 2...60, initial: 18, unit: "%"),
                    AdjustmentParam(key: "softness", label: "Soft Edge", range: 0...1, initial: 0.5)]
        }
    }

    /// Controls that only apply in some modes are hidden in the others.
    func isVisible(_ param: AdjustmentParam, _ values: [String: Double]) -> Bool {
        func v(_ k: String) -> Int { Int((values[k] ?? 0).rounded()) }
        switch (self, param.key) {
        case (.perspectiveBlur, "angle"): return v("mode") == 1
        case (.perspectiveBlur, "cx"), (.perspectiveBlur, "cy"): return v("mode") == 0
        case (.chromaticAberration, "angle"): return v("mode") == 0
        case (.chromaticAberration, "cx"), (.chromaticAberration, "cy"): return v("mode") == 1
        case (.gradientFill, "angle"): return v("style") == 0 || v("style") == 2
        case (.gradientFill, "cx"), (.gradientFill, "cy"): return v("style") != 0
        default: return true
        }
    }

    var defaultParams: [String: Double] {
        Dictionary(uniqueKeysWithValues: parameters.map { ($0.key, $0.initial) })
    }
}

struct AdjustmentParam: Identifiable {
    let key: String
    let label: String
    let range: ClosedRange<Double>
    let initial: Double
    var unit: String = ""
    /// Discrete named options (shown as a mode picker).
    var options: [String]? = nil
    var id: String { key }

    static func mode(_ key: String, _ label: String, _ options: [String], initial: Double = 0) -> AdjustmentParam {
        AdjustmentParam(key: key, label: label, range: 0...Double(options.count - 1), initial: initial, options: options)
    }
}

enum AdjustmentEngine {
    // The percentage scale spans up to a tenth of the shorter canvas side.
    // Keep the original 40 px range available even for small documents.
    static func blurLimit(for size: CGSize) -> Double {
        min(500, max(40, Double(min(size.width, size.height)) / 10))
    }

    private static let context = CIContext()

    /// Apply `adjustment` to `image` with the given parameter values (keys as
    /// declared in `SketchAdjustment.parameters`; missing keys use defaults).
    /// `pixelScale` converts canvas-pixel values for a downscaled preview so
    /// it matches the full-size result. `gradient` drives the gradient ones.
    static func apply(_ adjustment: SketchAdjustment, to image: UIImage, params: [String: Double],
                      gradient: SketchGradient? = nil, pixelScale: CGFloat = 1) -> UIImage {
        guard let input = CIImage(image: image) else { return image }
        let merged = adjustment.defaultParams.merging(params) { _, new in new }
        func value(_ key: String) -> Double { merged[key] ?? 0 }
        func px(_ key: String) -> CGFloat { CGFloat(value(key)) * pixelScale }
        func mode(_ key: String) -> Int { Int(value(key).rounded()) }
        let e = input.extent
        var output: CIImage?
        /// Re-mask with the ORIGINAL alpha (effects that would paint the empty
        /// areas of a transparent layer).
        var keepAlpha = false

        switch adjustment {
        case .hsb:
            let hue = CIFilter.hueAdjust()
            hue.inputImage = input
            hue.angle = Float(value("hue") * .pi / 180)
            let cc = CIFilter.colorControls()
            cc.inputImage = hue.outputImage
            cc.saturation = Float(value("saturation"))
            cc.brightness = Float(value("brightness"))
            output = cc.outputImage

        case .colorBalance:
            let range = mode("range")
            let shift = (value("cr"), value("mg"), value("yb"))
            output = applyLUT(input) { r, g, b in
                let l = 0.299 * r + 0.587 * g + 0.114 * b
                let w: Double
                switch range {
                case 0: w = pow(1 - l, 2)
                case 2: w = pow(l, 2)
                default: w = max(0, 1 - abs(2 * l - 1))
                }
                let k = 0.35 * w
                return (r + shift.0 * k, g + shift.1 * k, b + shift.2 * k)
            }

        case .curves:
            let channel = mode("channel")
            let ys = [0, 0.25 + value("shadows"), 0.5 + value("midtones"), 0.75 + value("highlights"), 1]
            let curve = MonotoneCurve(xs: [0, 0.25, 0.5, 0.75, 1], ys: ys.map { max(0, min(1, $0)) })
            output = applyLUT(input) { r, g, b in
                switch channel {
                case 1: return (curve.y(r), g, b)
                case 2: return (r, curve.y(g), b)
                case 3: return (r, g, curve.y(b))
                default: return (curve.y(r), curve.y(g), curve.y(b))
                }
            }

        case .gradientMap:
            let g = gradient ?? SketchGradient.presets[0]
            if let strip = g.lookupImage() {
                let mono = CIFilter.colorControls()
                mono.inputImage = input
                mono.saturation = 0
                var lum = mono.outputImage
                if mode("reverse") == 1 { lum = lum?.applyingFilter("CIColorInvert") }
                let map = CIFilter.colorMap()
                map.inputImage = lum
                map.gradientImage = CIImage(cgImage: strip)
                let blend = CIFilter.dissolveTransition()
                blend.inputImage = input
                blend.targetImage = map.outputImage
                blend.time = Float(value("intensity"))
                output = blend.outputImage
            }
            keepAlpha = true

        case .gradientFill:
            let g = gradient ?? SketchGradient.presets[0]
            guard let fill = gradientImage(g, size: e.size, style: mode("style"),
                                           angle: value("angle"), cx: value("cx"), cy: value("cy")) else { break }
            let fillCI = CIImage(cgImage: fill).transformed(by: CGAffineTransform(translationX: e.minX, y: e.minY))
            let faded = fillCI.applyingFilter("CIColorMatrix",
                                              parameters: ["inputAVector": CIVector(x: 0, y: 0, z: 0, w: value("intensity"))])
            if mode("coverage") == 1 {
                // Whole layer: gradient behind the artwork.
                output = input.composited(over: faded)
            } else {
                // Artwork only: the gradient takes over the painted pixels.
                let atop = CIFilter.sourceAtopCompositing()
                atop.inputImage = faded
                atop.backgroundImage = input
                output = atop.outputImage
            }

        case .gaussianBlur:
            let f = CIFilter.gaussianBlur()
            f.inputImage = input.clampedToExtent()
            f.radius = Float(px("radius"))
            output = f.outputImage

        case .motionBlur:
            output = motionBlur(input, radius: px("radius"), angle: value("angle"))

        case .perspectiveBlur:
            if mode("mode") == 1 {
                output = motionBlur(input, radius: px("amount"), angle: value("angle"))
            } else {
                let f = CIFilter.zoomBlur()
                f.inputImage = input.clampedToExtent()
                f.amount = Float(px("amount"))
                f.center = point(e, value("cx"), value("cy"))
                output = f.outputImage
            }

        case .noise:
            output = noise(input, type: mode("type"), amount: value("amount"),
                           scale: value("scale"), seed: UInt64(value("seed")), pixelScale: pixelScale)
            keepAlpha = true

        case .sharpen:
            let f = CIFilter.sharpenLuminance()
            f.inputImage = input
            f.sharpness = Float(value("sharpness"))
            output = f.outputImage

        case .bloom:
            output = bloom(input, transition: value("transition"), size: px("size"), burn: value("burn"))

        case .glitch:
            output = glitch(input, type: mode("type"), amount: value("amount"), bands: Int(value("bands")),
                            seed: UInt64(value("seed")), pixelScale: pixelScale)

        case .halftone:
            output = halftone(input, style: mode("style"), width: px("width"))
            keepAlpha = true

        case .chromaticAberration:
            if mode("mode") == 1 {
                output = radialAberration(input, amount: px("offset"), center: point(e, value("cx"), value("cy")))
            } else {
                let a = value("angle") * .pi / 180
                output = chromaticAberration(input, dx: px("offset") * CGFloat(cos(a)), dy: px("offset") * CGFloat(sin(a)))
            }

        case .opacity:
            let m = CIFilter.colorMatrix()
            m.inputImage = input
            m.aVector = CIVector(x: 0, y: 0, z: 0, w: value("opacity"))
            output = m.outputImage

        case .liquify:
            output = liquify(input, mode: mode("mode"), strength: value("strength"),
                             radius: CGFloat(max(e.width, e.height) * value("radius") / 100),
                             center: point(e, value("cx"), value("cy")))

        case .clone:
            let r = CGFloat(min(e.width, e.height) * value("size") / 100)
            output = clone(input, from: point(e, value("sx"), value("sy")), to: point(e, value("tx"), value("ty")),
                           radius: r, softness: value("softness"))
        }

        if keepAlpha, let effected = output {
            let masked = CIFilter.blendWithAlphaMask()
            masked.inputImage = effected
            masked.backgroundImage = CIImage(color: .clear).cropped(to: e)
            masked.maskImage = input
            output = masked.outputImage
        }

        guard let result = output?.cropped(to: e),
              let cg = context.createCGImage(result, from: e) else { return image }
        return UIImage(cgImage: cg, scale: image.scale, orientation: image.imageOrientation)
    }

    /// Slider percentages → a point in Core Image space (origin bottom-left).
    private static func point(_ e: CGRect, _ px: Double, _ py: Double) -> CGPoint {
        CGPoint(x: e.minX + e.width * px / 100, y: e.maxY - e.height * py / 100)
    }

    private static func motionBlur(_ input: CIImage, radius: CGFloat, angle: Double) -> CIImage? {
        let f = CIFilter.motionBlur()
        f.inputImage = input.clampedToExtent()
        f.radius = Float(radius)
        f.angle = Float(angle * .pi / 180)
        return f.outputImage
    }

    // MARK: - Colour lookup

    /// Apply a per-colour function through a 3D lookup table (unpremultiplied
    /// so transparent edges keep their colour).
    private static func applyLUT(_ input: CIImage, _ f: (Double, Double, Double) -> (Double, Double, Double)) -> CIImage? {
        let n = 24
        var cube = [Float](repeating: 0, count: n * n * n * 4)
        var i = 0
        for b in 0..<n {
            for g in 0..<n {
                for r in 0..<n {
                    let (rr, gg, bb) = f(Double(r) / Double(n - 1), Double(g) / Double(n - 1), Double(b) / Double(n - 1))
                    cube[i] = Float(max(0, min(1, rr)))
                    cube[i + 1] = Float(max(0, min(1, gg)))
                    cube[i + 2] = Float(max(0, min(1, bb)))
                    cube[i + 3] = 1
                    i += 4
                }
            }
        }
        let data = cube.withUnsafeBufferPointer { Data(buffer: $0) }
        let lut = CIFilter.colorCubeWithColorSpace()
        lut.inputImage = input.unpremultiplyingAlpha()
        lut.cubeDimension = Float(n)
        lut.cubeData = data
        lut.colorSpace = CGColorSpaceCreateDeviceRGB()
        return lut.outputImage?.premultiplyingAlpha()
    }

    // MARK: - Gradient fill

    /// Full-size gradient bitmap (UIKit coordinates, origin top-left).
    private static func gradientImage(_ g: SketchGradient, size: CGSize, style: Int,
                                      angle: Double, cx: Double, cy: Double) -> CGImage? {
        let w = Int(size.width), h = Int(size.height)
        guard w > 0, h > 0 else { return nil }
        let stops = g.sortedStops
        let colors = stops.map { $0.color.cgColor } as CFArray
        let locs = stops.map { CGFloat($0.location) }
        guard let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: locs),
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let W = CGFloat(w), H = CGFloat(h)
        let c = CGPoint(x: W * cx / 100, y: H * (1 - cy / 100))   // CG origin bottom-left
        switch style {
        case 1:
            let r = hypot(max(c.x, W - c.x), max(c.y, H - c.y))
            ctx.drawRadialGradient(grad, startCenter: c, startRadius: 0, endCenter: c, endRadius: r,
                                   options: [.drawsAfterEndLocation])
        case 2:
            // Angular (conic): sweep the gradient around the centre.
            let steps = 720
            let r = hypot(W, H)
            ctx.setShouldAntialias(false)   // no hairline seams between wedges
            let start = angle * .pi / 180
            for s in 0..<steps {
                let t0 = Double(s) / Double(steps), t1 = Double(s + 1) / Double(steps)
                ctx.setFillColor(g.color(at: (t0 + t1) / 2).cgColor)
                ctx.move(to: c)
                ctx.addArc(center: c, radius: r, startAngle: start + t0 * 2 * .pi,
                           endAngle: start + t1 * 2 * .pi + 0.004, clockwise: false)
                ctx.closePath()
                ctx.fillPath()
            }
        default:
            // Linear across the canvas along `angle` (90° = top → bottom).
            let a = angle * .pi / 180
            let dir = CGPoint(x: cos(a), y: -sin(a))
            let half = (abs(dir.x) * W + abs(dir.y) * H) / 2
            let mid = CGPoint(x: W / 2, y: H / 2)
            ctx.drawLinearGradient(grad,
                                   start: CGPoint(x: mid.x - dir.x * half, y: mid.y - dir.y * half),
                                   end: CGPoint(x: mid.x + dir.x * half, y: mid.y + dir.y * half),
                                   options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        return ctx.makeImage()
    }

    // MARK: - Noise

    /// Grain, or Procreate-style Clouds / Billows / Ridges fractal noise
    /// (three octaves of smooth value noise).
    private static func noise(_ input: CIImage, type: Int, amount: Double, scale: Double,
                              seed: UInt64, pixelScale: CGFloat) -> CIImage? {
        let e = input.extent
        let offset = CGFloat(seed % 50) * 97
        func octave(_ cell: CGFloat) -> CIImage {
            let cols = max(e.width / cell, 2), rows = max(e.height / cell, 2)
            let gray = CIFilter.randomGenerator().outputImage!
                .cropped(to: CGRect(x: offset, y: offset, width: cols + 2, height: rows + 2))
                .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0])
                .samplingLinear()
            return gray.transformed(by: CGAffineTransform(translationX: -offset, y: -offset)
                .concatenating(CGAffineTransform(scaleX: cell, y: cell)))
                .transformed(by: CGAffineTransform(translationX: e.minX, y: e.minY))
                .cropped(to: e)
        }
        var field: CIImage
        if type == 0 {
            let grain = 1 + 11 * CGFloat((scale - 1) / 99)
            field = octave(max(1, grain * pixelScale))
        } else {
            let base = max(4, CGFloat(scale) / 100 * max(e.width, e.height) / 3)
            var sum: CIImage?
            for (cell, w) in [(base, 0.55), (base / 2, 0.3), (base / 4, 0.15)] {
                let o = octave(max(cell, 1)).applyingFilter("CIColorMatrix", parameters: [
                    "inputRVector": CIVector(x: w, y: 0, z: 0, w: 0),
                    "inputGVector": CIVector(x: 0, y: w, z: 0, w: 0),
                    "inputBVector": CIVector(x: 0, y: 0, z: w, w: 0),
                    "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1)])
                sum = sum.map { o.applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: $0]) } ?? o
            }
            field = sum ?? input
            if type == 2 || type == 3 {
                // Billows = |n − ½|·2 ; Ridges = 1 − billows.
                let half = CIImage(color: CIColor(red: 0.5, green: 0.5, blue: 0.5)).cropped(to: e)
                field = field.applyingFilter("CIColorAbsoluteDifference", parameters: ["inputImage2": half])
                    .applyingFilter("CIColorMatrix", parameters: [
                        "inputRVector": CIVector(x: 2, y: 0, z: 0, w: 0),
                        "inputGVector": CIVector(x: 0, y: 2, z: 0, w: 0),
                        "inputBVector": CIVector(x: 0, y: 0, z: 2, w: 0),
                        "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1)])
                if type == 3 { field = field.applyingFilter("CIColorInvert") }
            }
            field = field.cropped(to: e)
        }
        // Overlay the noise onto the artwork, then fade it in by `amount`.
        let overlaid = field.applyingFilter("CIOverlayBlendMode", parameters: [kCIInputBackgroundImageKey: input])
        let blend = CIFilter.dissolveTransition()
        blend.inputImage = input
        blend.targetImage = overlaid
        blend.time = Float(min(1, amount * (type == 0 ? 0.6 : 1)))
        return blend.outputImage
    }

    // MARK: - Bloom

    /// Bright areas (above Transition) are blurred by Size and added back,
    /// scaled by Burn.
    private static func bloom(_ input: CIImage, transition: Double, size: CGFloat, burn: Double) -> CIImage? {
        let t = CGFloat(min(0.95, max(0, transition)))
        let curve = CIFilter.toneCurve()
        curve.inputImage = input
        curve.point0 = .zero
        curve.point1 = CGPoint(x: t * 0.5, y: 0)
        curve.point2 = CGPoint(x: t, y: 0.02)
        curve.point3 = CGPoint(x: t + (1 - t) * 0.5, y: 0.5)
        curve.point4 = CGPoint(x: 1, y: 1)
        guard let bright = curve.outputImage else { return nil }
        let blur = CIFilter.gaussianBlur()
        blur.inputImage = bright.clampedToExtent()
        blur.radius = Float(size)
        guard let glow = blur.outputImage?.cropped(to: input.extent) else { return nil }
        let scaled = glow.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: burn, y: 0, z: 0, w: 0),
            "inputGVector": CIVector(x: 0, y: burn, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: burn, w: 0),
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: burn)])
        return scaled.applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: input])
    }

    // MARK: - Glitch

    /// Seeded so the live preview and the applied result match exactly.
    /// Artifact: shifted blocks. Wave: rippling rows. Signal: torn rows with
    /// scan lines. Diverge: wide RGB split.
    private static func glitch(_ input: CIImage, type: Int, amount: Double, bands: Int, seed: UInt64,
                               pixelScale: CGFloat) -> CIImage? {
        var rng = SeededRandom(seed: seed)
        let e = input.extent
        func roll() -> Double { Double(rng.next() % 10_000) / 10_000 }
        switch type {
        case 1:
            // Wave: thin rows shifted along a sine.
            let rows = max(bands * 6, 24)
            let h = e.height / CGFloat(rows)
            var result = CIImage(color: .clear).cropped(to: e)
            let phase = roll() * 2 * .pi
            for i in 0..<rows {
                let shift = CGFloat(sin(Double(i) / Double(rows) * 6 * .pi + phase)) * CGFloat(amount) * e.width * 0.04
                let band = CGRect(x: e.minX, y: e.minY + CGFloat(i) * h, width: e.width, height: h + 1)
                result = input.cropped(to: band).transformed(by: CGAffineTransform(translationX: shift, y: 0))
                    .composited(over: result)
            }
            return result
        case 2:
            // Signal: torn rows + RGB split + dark scan lines.
            let torn = glitch(input, type: 0, amount: amount * 0.6, bands: bands * 2, seed: seed, pixelScale: pixelScale) ?? input
            let lines = CIFilter.stripesGenerator()
            lines.color0 = CIColor(red: 0, green: 0, blue: 0, alpha: CGFloat(0.35 * amount))
            lines.color1 = CIColor(red: 0, green: 0, blue: 0, alpha: 0)
            lines.width = Float(max(1.5, 3 * pixelScale))
            lines.sharpness = 1
            guard let stripes = lines.outputImage?
                .transformed(by: CGAffineTransform(rotationAngle: .pi / 2)).cropped(to: e) else { return torn }
            let atop = CIFilter.sourceAtopCompositing()
            atop.inputImage = stripes
            atop.backgroundImage = torn
            return atop.outputImage
        case 3:
            // Diverge: channels pulled apart in two directions.
            let d = CGFloat(amount) * 24 * pixelScale
            return chromaticAberration(input, dx: d, dy: d * 0.4)
        default:
            let bandCount = max(bands, 2)
            let h = e.height / CGFloat(bandCount)
            var result = CIImage(color: .clear).cropped(to: e)
            for i in 0..<bandCount {
                let band = CGRect(x: e.minX, y: e.minY + CGFloat(i) * h, width: e.width, height: h + 1)
                let r = roll()
                let shift = r < 0.45 ? 0 : CGFloat((roll() * 2 - 1) * amount * 0.12) * e.width
                let piece = input.cropped(to: band).transformed(by: CGAffineTransform(translationX: shift, y: 0))
                result = piece.composited(over: result)
            }
            return chromaticAberration(result.cropped(to: e), dx: CGFloat(amount * 10) * pixelScale, dy: 0) ?? result
        }
    }

    // MARK: - Halftone

    private static func halftone(_ input: CIImage, style: Int, width: CGFloat) -> CIImage? {
        // Halftone needs a paper backdrop; the alpha mask is restored later.
        let flat = input.composited(over: CIImage(color: .white).cropped(to: input.extent))
        let center = CGPoint(x: input.extent.midX, y: input.extent.midY)
        switch style {
        case 0:
            let f = CIFilter.cmykHalftone()
            f.inputImage = flat
            f.width = Float(width)
            f.angle = 0.3
            f.sharpness = 0.7
            f.center = center
            return f.outputImage
        case 1:
            // Screen print: bold posterised colour with large flat dots.
            let poster = CIFilter.colorPosterize()
            poster.inputImage = flat
            poster.levels = 4
            let f = CIFilter.cmykHalftone()
            f.inputImage = poster.outputImage
            f.width = Float(width * 1.4)
            f.angle = 0.6
            f.sharpness = 1
            f.grayComponentReplacement = 0
            f.underColorRemoval = 0
            f.center = center
            return f.outputImage
        default:
            let f = CIFilter.dotScreen()
            f.inputImage = flat
            f.width = Float(width)
            f.angle = 0.785
            f.sharpness = 0.7
            f.center = center
            return f.outputImage
        }
    }

    // MARK: - Chromatic aberration

    private static func channels(_ input: CIImage) -> (CIImage, CIImage, CIImage) {
        func ch(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CIImage {
            input.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: r, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: g, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: b, w: 0),
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1)])
        }
        return (ch(1, 0, 0), ch(0, 1, 0), ch(0, 0, 1))
    }

    /// Recombine separated R / G / B planes. A per-channel maximum (not an
    /// addition, which over-brightened colours: orange → yellow) restores
    /// the exact colour where the planes overlap.
    private static func add(_ a: CIImage, _ b: CIImage, _ c: CIImage) -> CIImage {
        a.applyingFilter("CIMaximumCompositing", parameters: [kCIInputBackgroundImageKey: b])
            .applyingFilter("CIMaximumCompositing", parameters: [kCIInputBackgroundImageKey: c])
    }

    /// Displacement: red one way, blue the other.
    private static func chromaticAberration(_ input: CIImage, dx: CGFloat, dy: CGFloat) -> CIImage? {
        let (r, g, b) = channels(input)
        return add(r.transformed(by: CGAffineTransform(translationX: dx, y: dy)), g,
                   b.transformed(by: CGAffineTransform(translationX: -dx, y: -dy)))
    }

    /// Perspective: red grows and blue shrinks around a focal point, so the
    /// fringes widen towards the edges like a real lens.
    private static func radialAberration(_ input: CIImage, amount: CGFloat, center c: CGPoint) -> CIImage? {
        let (r, g, b) = channels(input)
        let k = amount / max(input.extent.width, input.extent.height) * 2
        func scaled(_ img: CIImage, _ s: CGFloat) -> CIImage {
            img.transformed(by: CGAffineTransform(translationX: -c.x, y: -c.y)
                .concatenating(CGAffineTransform(scaleX: s, y: s))
                .concatenating(CGAffineTransform(translationX: c.x, y: c.y)))
        }
        return add(scaled(r, 1 + k), g, scaled(b, 1 - k))
    }

    // MARK: - Liquify

    private static func liquify(_ input: CIImage, mode: Int, strength: Double, radius: CGFloat, center: CGPoint) -> CIImage? {
        let src = input.clampedToExtent()
        switch mode {
        case 1:
            let f = CIFilter.pinchDistortion()
            f.inputImage = src
            f.center = center
            f.radius = Float(radius)
            f.scale = Float(min(2, max(0, abs(strength))))
            return f.outputImage
        case 2:
            let f = CIFilter.bumpDistortion()
            f.inputImage = src
            f.center = center
            f.radius = Float(radius)
            f.scale = Float(strength)
            return f.outputImage
        case 3:
            // Crystals inside the brush circle, fading out at its edge.
            let crystal = CIFilter.crystallize()
            crystal.inputImage = src
            crystal.radius = Float(max(2, abs(strength) * 60))
            crystal.center = center
            let mask = CIFilter.radialGradient()
            mask.center = center
            mask.radius0 = Float(radius * 0.6)
            mask.radius1 = Float(radius)
            mask.color0 = .white
            mask.color1 = .black
            let blend = CIFilter.blendWithMask()
            blend.inputImage = crystal.outputImage
            blend.backgroundImage = input
            blend.maskImage = mask.outputImage
            return blend.outputImage
        case 4:
            let f = CIFilter.vortexDistortion()
            f.inputImage = src
            f.center = center
            f.radius = Float(radius)
            f.angle = Float(strength * 720)
            return f.outputImage
        default:
            let f = CIFilter.twirlDistortion()
            f.inputImage = src
            f.center = center
            f.radius = Float(radius)
            f.angle = Float(strength * 2 * .pi)
            return f.outputImage
        }
    }

    // MARK: - Clone

    /// A soft-edged disc of the layer copied from one point onto another.
    private static func clone(_ input: CIImage, from s: CGPoint, to t: CGPoint, radius: CGFloat, softness: Double) -> CIImage? {
        let moved = input.transformed(by: CGAffineTransform(translationX: t.x - s.x, y: t.y - s.y))
        let mask = CIFilter.radialGradient()
        mask.center = t
        mask.radius0 = Float(radius * CGFloat(1 - softness * 0.8))
        mask.radius1 = Float(radius)
        mask.color0 = .white
        mask.color1 = .black
        let blend = CIFilter.blendWithMask()
        blend.inputImage = moved
        blend.backgroundImage = input
        blend.maskImage = mask.outputImage
        return blend.outputImage
    }
}

/// Smooth monotone cubic through control points (Curves).
struct MonotoneCurve {
    let xs: [Double], ys: [Double]
    private let m: [Double]

    init(xs: [Double], ys: [Double]) {
        self.xs = xs; self.ys = ys
        let n = xs.count
        var d = [Double](repeating: 0, count: n - 1)
        for i in 0..<(n - 1) { d[i] = (ys[i + 1] - ys[i]) / (xs[i + 1] - xs[i]) }
        var m = [Double](repeating: 0, count: n)
        m[0] = d[0]; m[n - 1] = d[n - 2]
        for i in 1..<(n - 1) { m[i] = d[i - 1] * d[i] <= 0 ? 0 : (d[i - 1] + d[i]) / 2 }
        for i in 0..<(n - 1) where d[i] != 0 {
            let a = m[i] / d[i], b = m[i + 1] / d[i]
            let s = a * a + b * b
            if s > 9 { let t = 3 / s.squareRoot(); m[i] = t * a * d[i]; m[i + 1] = t * b * d[i] }
        }
        self.m = m
    }

    func y(_ x: Double) -> Double {
        if x <= xs[0] { return ys[0] }
        if x >= xs[xs.count - 1] { return ys[ys.count - 1] }
        var i = 0
        while i < xs.count - 2 && x > xs[i + 1] { i += 1 }
        let h = xs[i + 1] - xs[i], t = (x - xs[i]) / h
        let t2 = t * t, t3 = t2 * t
        return (2 * t3 - 3 * t2 + 1) * ys[i] + (t3 - 2 * t2 + t) * h * m[i]
            + (-2 * t3 + 3 * t2) * ys[i + 1] + (t3 - t2) * h * m[i + 1]
    }
}

/// Tiny deterministic RNG (SplitMix64) for reproducible effects/art.
struct SeededRandom: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed &+ 0x9E3779B97F4A7C15 }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

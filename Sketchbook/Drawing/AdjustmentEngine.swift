import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit

/// Procreate-style adjustments applied to the active layer with live-tunable
/// parameters (unlike `SketchFilter`, which is one-shot). Each adjustment
/// declares its slider metadata; `AdjustmentEngine.apply` runs the Core Image
/// pipeline with the chosen values.
enum SketchAdjustment: String, CaseIterable, Identifiable {
    // Color
    case opacity
    case hsb
    case colorBalance
    case curves
    case gradientMapWarm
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

    var id: String { rawValue }

    var title: String {
        switch self {
        case .opacity: return "Opacity"
        case .curves: return "Curves"
        case .perspectiveBlur: return "Perspective Blur"
        case .glitch: return "Glitch"
        case .liquify: return "Liquify"
        case .hsb: return "Hue, Saturation, Brightness"
        case .colorBalance: return "Colour Balance"
        case .gradientMapWarm: return "Gradient Map"
        case .gaussianBlur: return "Gaussian Blur"
        case .motionBlur: return "Motion Blur"
        case .noise: return "Noise"
        case .sharpen: return "Sharpen"
        case .bloom: return "Bloom"
        case .halftone: return "Halftone"
        case .chromaticAberration: return "Chromatic Aberration"
        }
    }

    var systemImage: String {
        switch self {
        case .opacity: return "circle.dashed"
        case .curves: return "point.bottomleft.forward.to.point.topright.scurvepath"
        case .perspectiveBlur: return "scope"
        case .glitch: return "tv.and.mediabox"
        case .liquify: return "tornado"
        case .hsb: return "slider.horizontal.3"
        case .colorBalance: return "circle.lefthalf.filled"
        case .gradientMapWarm: return "circle.and.line.horizontal"
        case .gaussianBlur: return "drop.halffull"
        case .motionBlur: return "wind"
        case .noise: return "circle.dotted"
        case .sharpen: return "triangle"
        case .bloom: return "sun.max"
        case .halftone: return "circle.grid.3x3"
        case .chromaticAberration: return "rainbow"
        }
    }

    /// Menu grouping, mirroring Procreate's Adjustments panel sections.
    static var color: [SketchAdjustment] { [.opacity, .hsb, .colorBalance, .curves, .gradientMapWarm] }
    static var blur: [SketchAdjustment] { [.gaussianBlur, .motionBlur, .perspectiveBlur] }
    static var stylize: [SketchAdjustment] {
        [.noise, .sharpen, .bloom, .glitch, .halftone, .chromaticAberration, .liquify]
    }

    /// Gradient Map presets: (name, shadow colour, highlight colour).
    static let gradientPresets: [(String, CIColor, CIColor)] = [
        ("Sunset", CIColor(red: 0.16, green: 0.05, blue: 0.35), CIColor(red: 1.0, green: 0.78, blue: 0.36)),
        ("Moonlight", CIColor(red: 0.04, green: 0.08, blue: 0.3), CIColor(red: 0.78, green: 0.9, blue: 1.0)),
        ("Ocean", CIColor(red: 0.0, green: 0.15, blue: 0.3), CIColor(red: 0.4, green: 0.95, blue: 0.9)),
        ("Sepia", CIColor(red: 0.2, green: 0.1, blue: 0.04), CIColor(red: 1.0, green: 0.92, blue: 0.75)),
        ("Neon", CIColor(red: 0.3, green: 0.0, blue: 0.5), CIColor(red: 0.2, green: 1.0, blue: 0.95)),
        ("Forest", CIColor(red: 0.05, green: 0.15, blue: 0.08), CIColor(red: 0.85, green: 0.95, blue: 0.55)),
        ("Rose", CIColor(red: 0.3, green: 0.03, blue: 0.15), CIColor(red: 1.0, green: 0.82, blue: 0.86)),
    ]

    /// Slider metadata for this adjustment.
    var parameters: [AdjustmentParam] {
        switch self {
        case .hsb:
            return [AdjustmentParam(key: "hue", label: "Hue", range: -180...180, initial: 0, unit: "°"),
                    AdjustmentParam(key: "saturation", label: "Saturation", range: 0...2, initial: 1),
                    AdjustmentParam(key: "brightness", label: "Brightness", range: -0.5...0.5, initial: 0)]
        case .colorBalance:
            return [AdjustmentParam(key: "temperature", label: "Warmth", range: 3000...10000, initial: 6500, unit: "K"),
                    AdjustmentParam(key: "tint", label: "Tint", range: -100...100, initial: 0)]
        case .gradientMapWarm:
            return [AdjustmentParam(key: "preset", label: "Palette", range: 0...Double(SketchAdjustment.gradientPresets.count - 1),
                                    initial: 0, options: SketchAdjustment.gradientPresets.map(\.0)),
                    AdjustmentParam(key: "intensity", label: "Intensity", range: 0...1, initial: 0.8)]
        case .opacity:
            return [AdjustmentParam(key: "opacity", label: "Opacity", range: 0...1, initial: 0.6)]
        case .curves:
            return [AdjustmentParam(key: "shadows", label: "Shadows", range: -0.25...0.25, initial: 0),
                    AdjustmentParam(key: "midtones", label: "Midtones", range: -0.25...0.25, initial: 0),
                    AdjustmentParam(key: "highlights", label: "Highlights", range: -0.25...0.25, initial: 0)]
        case .perspectiveBlur:
            return [AdjustmentParam(key: "amount", label: "Amount", range: 0...60, initial: 20, unit: "px"),
                    AdjustmentParam(key: "cx", label: "Centre X", range: 0...100, initial: 50, unit: "%"),
                    AdjustmentParam(key: "cy", label: "Centre Y", range: 0...100, initial: 50, unit: "%")]
        case .glitch:
            return [AdjustmentParam(key: "amount", label: "Amount", range: 0...1, initial: 0.5),
                    AdjustmentParam(key: "bands", label: "Bands", range: 4...40, initial: 14),
                    AdjustmentParam(key: "seed", label: "Variation", range: 1...50, initial: 7)]
        case .liquify:
            return [AdjustmentParam(key: "twirl", label: "Twirl", range: -360...360, initial: 90, unit: "°"),
                    AdjustmentParam(key: "bulge", label: "Pinch ↔ Expand", range: -1...1, initial: 0),
                    AdjustmentParam(key: "radius", label: "Radius", range: 5...100, initial: 40, unit: "%"),
                    AdjustmentParam(key: "cx", label: "Centre X", range: 0...100, initial: 50, unit: "%"),
                    AdjustmentParam(key: "cy", label: "Centre Y", range: 0...100, initial: 50, unit: "%")]
        case .gaussianBlur:
            return [AdjustmentParam(key: "radius", label: "Radius", range: 0...40, initial: 8, unit: "px")]
        case .motionBlur:
            return [AdjustmentParam(key: "radius", label: "Distance", range: 0...40, initial: 20, unit: "px"),
                    AdjustmentParam(key: "angle", label: "Angle", range: -180...180, initial: 0, unit: "°")]
        case .noise:
            return [AdjustmentParam(key: "amount", label: "Amount", range: 0...1, initial: 0.25)]
        case .sharpen:
            return [AdjustmentParam(key: "sharpness", label: "Amount", range: 0...2, initial: 0.7)]
        case .bloom:
            return [AdjustmentParam(key: "intensity", label: "Intensity", range: 0...1.5, initial: 0.6),
                    AdjustmentParam(key: "radius", label: "Radius", range: 1...30, initial: 10, unit: "px")]
        case .halftone:
            return [AdjustmentParam(key: "width", label: "Dot Size", range: 4...30, initial: 10, unit: "px")]
        case .chromaticAberration:
            return [AdjustmentParam(key: "offset", label: "Offset", range: 0...24, initial: 6, unit: "px")]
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
    /// Discrete named options (slider snaps to integer steps).
    var options: [String]? = nil
    var id: String { key }
}

enum AdjustmentEngine {
    private static let context = CIContext()

    /// Apply `adjustment` to `image` with the given parameter values (keys as
    /// declared in `SketchAdjustment.parameters`; missing keys use defaults).
    static func apply(_ adjustment: SketchAdjustment, to image: UIImage,
                      params: [String: Double]) -> UIImage {
        guard let input = CIImage(image: image) else { return image }
        let merged = adjustment.defaultParams.merging(params) { _, new in new }
        func value(_ key: String) -> Double { merged[key] ?? 0 }
        var output: CIImage?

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
            let f = CIFilter.temperatureAndTint()
            f.inputImage = input
            f.neutral = CIVector(x: 6500, y: 0)
            f.targetNeutral = CIVector(x: value("temperature"), y: value("tint"))
            output = f.outputImage
        case .gradientMapWarm:
            // Luminance → warm sunset ramp, blended back by intensity.
            let mono = CIFilter.photoEffectMono()
            mono.inputImage = input
            let map = CIFilter.falseColor()
            map.inputImage = mono.outputImage
            let presets = SketchAdjustment.gradientPresets
            let preset = presets[max(0, min(presets.count - 1, Int(value("preset").rounded())))]
            map.color0 = preset.1
            map.color1 = preset.2
            let mapped = map.outputImage
            let blend = CIFilter.dissolveTransition()
            blend.inputImage = input
            blend.targetImage = mapped
            blend.time = Float(value("intensity"))
            output = blend.outputImage
        case .gaussianBlur:
            let f = CIFilter.gaussianBlur()
            f.inputImage = input.clampedToExtent()
            f.radius = Float(value("radius"))
            output = f.outputImage
        case .motionBlur:
            let f = CIFilter.motionBlur()
            f.inputImage = input.clampedToExtent()
            f.radius = Float(value("radius"))
            f.angle = Float(value("angle") * .pi / 180)
            output = f.outputImage
        case .noise:
            // Monochrome grain dissolved over the artwork.
            let rnd = CIFilter.randomGenerator()
            let grain = rnd.outputImage?
                .cropped(to: input.extent)
            let mono = CIFilter.colorControls()
            mono.inputImage = grain
            mono.saturation = 0
            let blend = CIFilter.dissolveTransition()
            blend.inputImage = input
            blend.targetImage = mono.outputImage
            blend.time = Float(value("amount") * 0.5)
            output = blend.outputImage
        case .sharpen:
            let f = CIFilter.sharpenLuminance()
            f.inputImage = input
            f.sharpness = Float(value("sharpness"))
            output = f.outputImage
        case .bloom:
            let f = CIFilter.bloom()
            f.inputImage = input
            f.intensity = Float(value("intensity"))
            f.radius = Float(value("radius"))
            output = f.outputImage
        case .halftone:
            let f = CIFilter.dotScreen()
            f.inputImage = input
            f.width = Float(value("width"))
            f.angle = 0
            f.sharpness = 0.7
            f.center = CGPoint(x: input.extent.midX, y: input.extent.midY)
            output = f.outputImage
        case .chromaticAberration:
            output = chromaticAberration(input, offset: CGFloat(value("offset")))
        case .opacity:
            let m = CIFilter.colorMatrix()
            m.inputImage = input
            m.aVector = CIVector(x: 0, y: 0, z: 0, w: value("opacity"))
            output = m.outputImage
        case .curves:
            let f = CIFilter.toneCurve()
            f.inputImage = input
            f.point0 = CGPoint(x: 0, y: 0)
            f.point1 = CGPoint(x: 0.25, y: max(0, min(1, 0.25 + value("shadows"))))
            f.point2 = CGPoint(x: 0.5, y: max(0, min(1, 0.5 + value("midtones"))))
            f.point3 = CGPoint(x: 0.75, y: max(0, min(1, 0.75 + value("highlights"))))
            f.point4 = CGPoint(x: 1, y: 1)
            output = f.outputImage
        case .perspectiveBlur:
            let f = CIFilter.zoomBlur()
            f.inputImage = input.clampedToExtent()
            f.amount = Float(value("amount"))
            f.center = point(input.extent, value("cx"), value("cy"))
            output = f.outputImage
        case .glitch:
            output = glitch(input, amount: value("amount"), bands: Int(value("bands")),
                            seed: UInt64(value("seed")))
        case .liquify:
            let e = input.extent
            let c = point(e, value("cx"), value("cy"))
            let radius = Float(max(e.width, e.height) * value("radius") / 100)
            let twirl = CIFilter.twirlDistortion()
            twirl.inputImage = input.clampedToExtent()
            twirl.center = c
            twirl.radius = radius
            twirl.angle = Float(value("twirl") * .pi / 180)
            let bump = CIFilter.bumpDistortion()
            bump.inputImage = twirl.outputImage
            bump.center = c
            bump.radius = radius
            bump.scale = Float(value("bulge"))
            output = bump.outputImage
        }

        // Layers are transparent PNGs: re-mask with the ORIGINAL alpha for the
        // effects that would otherwise paint the empty area (halftone renders
        // white dots everywhere, noise/gradient dissolve onto transparency).
        if adjustment == .halftone || adjustment == .noise || adjustment == .gradientMapWarm,
           let effected = output {
            let masked = CIFilter.blendWithAlphaMask()
            masked.inputImage = effected
            masked.backgroundImage = CIImage(color: .clear).cropped(to: input.extent)
            masked.maskImage = input
            output = masked.outputImage
        }

        guard let result = output?.cropped(to: input.extent),
              let cg = context.createCGImage(result, from: input.extent) else { return image }
        return UIImage(cgImage: cg, scale: image.scale, orientation: image.imageOrientation)
    }

    /// Slider percentages → a point in Core Image space (origin bottom-left).
    private static func point(_ e: CGRect, _ px: Double, _ py: Double) -> CGPoint {
        CGPoint(x: e.minX + e.width * px / 100, y: e.maxY - e.height * py / 100)
    }

    /// Digital glitch: horizontal bands shifted sideways, plus an RGB split.
    /// Seeded so the live preview and the applied result match exactly.
    private static func glitch(_ input: CIImage, amount: Double, bands: Int, seed: UInt64) -> CIImage? {
        var rng = SeededRandom(seed: seed)
        let e = input.extent
        let bandCount = max(bands, 2)
        let h = e.height / CGFloat(bandCount)
        var result = CIImage(color: .clear).cropped(to: e)
        for i in 0..<bandCount {
            let band = CGRect(x: e.minX, y: e.minY + CGFloat(i) * h, width: e.width, height: h + 1)
            let roll = Double(rng.next() % 1000) / 1000
            let shift = roll < 0.45 ? 0 : CGFloat((Double(rng.next() % 2000) / 1000 - 1) * amount * 0.12) * e.width
            let piece = input.cropped(to: band).transformed(by: CGAffineTransform(translationX: shift, y: 0))
            result = piece.composited(over: result)
        }
        let split = chromaticAberration(result.cropped(to: e), offset: CGFloat(amount * 10)) ?? result
        return split
    }

    /// Shift the red channel one way and blue the other, then re-composite.
    private static func chromaticAberration(_ input: CIImage, offset: CGFloat) -> CIImage? {
        func channel(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, dx: CGFloat) -> CIImage? {
            let m = CIFilter.colorMatrix()
            m.inputImage = input
            m.rVector = CIVector(x: r, y: 0, z: 0, w: 0)
            m.gVector = CIVector(x: 0, y: g, z: 0, w: 0)
            m.bVector = CIVector(x: 0, y: 0, z: b, w: 0)
            m.aVector = CIVector(x: 0, y: 0, z: 0, w: 1)
            return m.outputImage?.transformed(by: CGAffineTransform(translationX: dx, y: 0))
        }
        guard let red = channel(1, 0, 0, dx: offset),
              let green = channel(0, 1, 0, dx: 0),
              let blue = channel(0, 0, 1, dx: -offset) else { return nil }
        let add1 = CIFilter.additionCompositing()
        add1.inputImage = red
        add1.backgroundImage = green
        let add2 = CIFilter.additionCompositing()
        add2.inputImage = blue
        add2.backgroundImage = add1.outputImage
        return add2.outputImage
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

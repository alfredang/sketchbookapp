import PencilKit
import UIKit

/// Optional additions keep old brush presets decodable. Normalized values
/// are independent of display scale and travel with the preset.
enum StudioControl: String, CaseIterable {
    case spacing, spacingJitter, lateral, linear, falloff
    case stabilization, motion, expression, pressureSmoothing
    case start, end, taperOpacity, angle, roundness, tilt, tiltOpacity
    case flow, dilution, charge, attack, hue, saturation, brightness
    case speedOpacity, sizeJitter, opacityJitter, metallic, roughness, previewSize
    var initial: Double {
        switch self {
        case .flow, .roundness, .charge: return 1
        case .previewSize: return 0.5
        default: return 0
        }
    }
}

extension BrushSettings {
    subscript(_ key: StudioControl) -> Double {
        get { studio?[key.rawValue] ?? key.initial }
        set {
            var values = studio ?? [:]
            values[key.rawValue] = newValue == key.initial ? nil : min(1, max(0, newValue))
            studio = values.isEmpty ? nil : values
        }
    }

    func studioActive(for brush: BrushType) -> Bool {
        let baseline = Self.defaults(for: brush)
        return studio?.keys.contains(where: { $0 != StudioControl.previewSize.rawValue }) == true
            || smoothing != baseline.smoothing || taper != baseline.taper
            || pressureSize != baseline.pressureSize || pressureOpacity != baseline.pressureOpacity
            || speedSize != baseline.speedSize
    }

    func penFeel(_ original: PenFeel) -> PenFeel {
        var feel = original
        if self[.stabilization] > 0 { feel.stabilization = self[.stabilization] }
        if self[.motion] > 0 { feel.motionFiltering = self[.motion]; feel.motionExpression = self[.expression] }
        if self[.pressureSmoothing] > 0 { feel.pressureSmoothing = self[.pressureSmoothing] }
        return feel
    }
}

enum BrushStudioEngine {
    /// Run the same brush operations on the scratch pad and the live canvas.
    static func paint(_ raw: PKStroke, brush: BrushType, settings s: BrushSettings,
                      absolute: Bool) -> [PKStroke] {
        let seed = StrokeRandom.seed(for: raw.path.first?.location ?? .zero)
        let custom = s.studioActive(for: brush)
        var path = raw
        if custom || (!brush.drawsDirect && !raw.ink.keepsNativePoints) {
            // Shape the points before restoring the textured ink. The native
            // smoothing/dynamics helpers deliberately skip PencilKit textures.
            let ink = path.ink
            if ink.keepsNativePoints { path.ink = PKInk(.pen, color: ink.color) }
            path = StrokeProcessing.smooth(path, amount: s.smoothing)
            path = StrokeRandom.seeded(seed) {
                BrushDynamicsEngine.apply(path, s.dynamics(for: brush), taper: s.taper, absolutePressure: absolute)
            }
            path.ink = ink
        }
        if custom { path = modulate(path, s, seed: seed) }
        let effects = s.effects(for: brush)
        var result = StrokeRandom.seeded(seed) { StrokeEffects.apply(effects, to: [path]) }
        for i in result.indices where result[i].ink.keepsNativePoints {
            result[i].randomSeed = UInt32(truncatingIfNeeded: seed) &+ UInt32(i)
        }
        return result
    }

    private static func modulate(_ stroke: PKStroke, _ s: BrushSettings, seed: UInt64) -> PKStroke {
        let src = Array(stroke.path)
        guard let first = src.first else { return stroke }
        let base = max(1, first.size.width)
        let noise = StrokeRandom.Generator(seed: seed)
        func signed() -> CGFloat { CGFloat(Double(noise.next() >> 11) / Double(1 << 53) * 2 - 1) }
        let c = stroke.ink.color
        let (hue, sat, light, alpha) = c.hsba
        let h = (hue + 1 + signed() * s[.hue]).truncatingRemainder(dividingBy: 1)
        let color = UIColor(hue: h, saturation: min(1, max(0, sat + signed() * s[.saturation])),
                            brightness: min(1, max(0, light + signed() * s[.brightness])), alpha: alpha)
        var length: [CGFloat] = [0]
        for i in src.indices.dropFirst() {
            let a = src[i-1].location, b = src[i].location
            length.append(length[i-1] + hypot(b.x-a.x, b.y-a.y))
        }
        let total = length.last ?? 0
        let gap = max(s[.spacing], s[.spacingJitter] * 0.05) * base
        var next: CGFloat = 0
        var points = [PKStrokePoint]()
        for (i, p) in src.enumerated() {
            let d = length[i]
            let a = src[max(0, i-1)].location, b = src[min(src.count-1, i+1)].location
            let n = max(0.001, hypot(b.x-a.x, b.y-a.y))
            let dx = (b.x-a.x)/n, dy = (b.y-a.y)/n
            let across = signed() * s[.lateral] * base, along = signed() * s[.linear] * base
            let pos = CGPoint(x: p.location.x + dx*along - dy*across, y: p.location.y + dy*along + dx*across)
            let tilt = max(0, 1 - p.altitude / (.pi/2))
            let span = max(16, base * 6)
            let head = s[.start] > 0 ? min(1, d / (s[.start]*span)) : 1
            let tail = s[.end] > 0 ? min(1, (total-d) / (s[.end]*span)) : 1
            let fade = total > 0 ? min(head, tail) : 1
            let width = max(0.4, p.size.width * max(0.06, fade) * (1 + s[.tilt]*tilt))
            let height = max(0.4, width * max(0.05, s[.roundness]))
            var opacity = p.opacity * s[.flow] * (1 - 0.88*s[.dilution])
            opacity *= 1 - (1-fade)*s[.taperOpacity]
            opacity *= 1 - s[.tiltOpacity]*tilt
            opacity *= 1 - s[.attack]*(1-min(1, p.force))
            opacity *= exp(-d / max(10, base*12) * (s[.falloff]*3 + (1-s[.charge])*2))
            if gap > 0 {
                if d >= next {
                    next = d + gap * (1 + signed()*s[.spacingJitter]*0.9)
                } else { opacity *= max(0, 1 - gap / 5) }
            }
            let angle = s[.angle] == 0 ? p.azimuth : s[.angle] * .pi * 2
            points.append(PKStrokePoint(location: pos, timeOffset: p.timeOffset,
                size: CGSize(width: width, height: height), opacity: min(1, max(0, opacity)),
                force: p.force, azimuth: angle, altitude: p.altitude, secondaryScale: p.secondaryScale))
        }
        return PKStroke(ink: PKInk(stroke.ink.inkType, color: color),
                        path: PKStrokePath(controlPoints: points, creationDate: stroke.path.creationDate),
                        randomSeed: UInt32(truncatingIfNeeded: seed))
    }
}

extension BrushStudioEngine {
    static func pipeline(brush: BrushType, settings: BrushSettings, tool: PKInkingTool,
                         factor: CGFloat, solid: Bool, erasing: Bool, snap: Bool, autoRound: Bool = false,
                         guide: DrawingAssist? = nil) -> LiveStrokePipeline? {
        // Drawing Assist owns the path: no snapping or loop rounding over it.
        let snap = snap && !erasing && guide == nil
        let autoRound = autoRound && guide == nil
        let direct = solid || (settings.effects(for: brush).isEmpty && factor == 1 && !settings.studioActive(for: brush))
        if direct && !snap && !erasing && !autoRound && guide == nil { return nil }
        let ink = tool.ink
        let base = LiveStrokeBuilder.baseWidth(ink: tool.inkType, toolWidth: tool.width)
        let feel = settings.penFeel(PenFeelStore.current)
        func baseStroke(_ samples: [StrokeSample], _ date: Date) -> PKStroke {
            let input = LiveStrokeBuilder.stroke(from: samples, ink: ink, base: base, creationDate: date, feel: feel)
            let sampled = guide?.project(input) ?? input
            return factor > 1 ? sampled.broadened(by: factor, respondToPressure: ink.keepsNativePoints || brush.drawsDirect) : sampled
        }
        func rounded(_ samples: [StrokeSample], _ date: Date, _ loop: ShapeRecognizer.Result) -> LiveStrokeOutput {
            let shape = StrokeProcessing.rebuild(baseStroke(samples, date), along: loop.points)
            let result = direct ? [shape] : paint(shape, brush: brush, settings: settings, absolute: true)
            return LiveStrokeOutput(strokes: result, replacesLine: true, snapped: loop.kind)
        }
        var pipeline = LiveStrokePipeline(hidesInk: erasing || !direct || guide != nil) { samples, now, date, _ in
            let held = LiveStrokeBuilder.holdDuration(samples, now: now) >= StrokeProcessing.snapHoldDuration
            if autoRound && !erasing && held, let loop = ShapeRecognizer.roundLoop(samples.map(\.location)) {
                return rounded(samples, date, loop)
            }
            // Leave ordinary PencilKit ink untouched. Only construct a
            // replacement once a loop closes or a hold triggers Shape Snap.
            if direct && guide == nil && !erasing && !(snap && held) {
                return LiveStrokeOutput(strokes: [], replacesLine: false, snapped: nil)
            }
            let raw = baseStroke(samples, date)
            if snap, samples.count > 2,
               held,
               let (shape, kind) = StrokeProcessing.snap(raw) {
                let result = direct ? [shape] : paint(shape, brush: brush, settings: settings, absolute: true)
                return LiveStrokeOutput(strokes: result, replacesLine: true, snapped: kind)
            }
            if direct && guide != nil {
                return LiveStrokeOutput(strokes: [raw], replacesLine: true, snapped: nil)
            }
            if direct {
                return LiveStrokeOutput(strokes: [], replacesLine: false, snapped: nil, preview: erasing ? [raw] : [])
            }
            // Effects own the entire stroke. Never combine a native live base
            // with a second path whose pressure or timing can diverge.
            let result = paint(raw, brush: brush, settings: settings, absolute: true)
            return LiveStrokeOutput(strokes: result, replacesLine: true, snapped: nil)
        }
        if autoRound && !erasing { pipeline.closeLoop = rounded }
        return pipeline
    }
}

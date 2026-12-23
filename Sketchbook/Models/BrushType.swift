import PencilKit
import SwiftUI

/// One brush in the library: a PencilKit ink type tuned with a characteristic
/// width and opacity, optionally post-processed by `StrokeEffect`s (glow,
/// bristles, sparkle trails …) or replaced entirely by a particle `StampStyle`
/// (spray, stars, hearts, grass …). Identified by a stable `rawValue` that is
/// persisted in Settings, so ids of shipped brushes must never change.
struct BrushType: Identifiable, Hashable {
    let rawValue: String
    let title: String
    let category: Category
    let systemImage: String
    let inkType: PKInkingTool.InkType
    /// Characteristic width for previews (points).
    let defaultWidth: CGFloat
    /// Folded into the stroke colour's alpha.
    let opacity: CGFloat
    var effects: [StrokeEffect] = []
    /// When set, this is a particle brush: drags scatter stamps instead of ink.
    var stamp: StampStyle? = nil

    var id: String { rawValue }
    var isStamp: Bool { stamp != nil }

    init(_ rawValue: String, _ title: String, _ category: Category, _ systemImage: String,
         ink: PKInkingTool.InkType, width: CGFloat, opacity: CGFloat = 1,
         effects: [StrokeEffect] = [], stamp: StampStyle? = nil) {
        self.rawValue = rawValue
        self.title = title
        self.category = category
        self.systemImage = systemImage
        self.inkType = ink
        self.defaultWidth = width
        self.opacity = opacity
        self.effects = effects
        self.stamp = stamp
    }

    init?(rawValue: String) {
        guard let b = BrushType.byID[rawValue] else { return nil }
        self = b
    }

    static func == (a: BrushType, b: BrushType) -> Bool { a.rawValue == b.rawValue }
    func hash(into h: inout Hasher) { h.combine(rawValue) }

    enum Category: String, CaseIterable, Identifiable {
        case sparkles = "Sparkles"
        case sketching = "Sketching"
        case inking = "Inking"
        case drawing = "Drawing"
        case painting = "Painting"
        case artistic = "Artistic"
        case calligraphy = "Calligraphy"
        case airbrushing = "Airbrushing"
        case sprayPaints = "Spray Paints"
        case textures = "Textures"
        case abstract = "Abstract"
        case charcoals = "Charcoals"
        case elements = "Elements"
        case luminance = "Luminance"
        case industrial = "Industrial"
        case organic = "Organic"
        case water = "Water"
        case retro = "Retro"
        case vintage = "Vintage"
        case touchups = "Touch-ups"
        var id: String { rawValue }
    }

    /// Nominal range of the on-screen size slider (see BrushPickerContent).
    static let sizeRange: ClosedRange<CGFloat> = 1...60

    static var allCases: [BrushType] { library }

    static func search(_ query: String) -> [BrushType] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return [] }
        func matches(_ brush: BrushType) -> Bool { brush.title.localizedStandardContains(term) }
        let studio = StudioBrushSet.all.flatMap { group in
            group.title.localizedStandardContains(term) ? group.brushes : group.brushes.filter(matches)
        }
        return studio + classic.filter { matches($0) || $0.category.rawValue.localizedStandardContains(term) }
    }

    static func brushes(in category: Category) -> [BrushType] {
        classic.filter { $0.category == category }
    }

    func inkOpacity(_ settings: BrushSettings?) -> CGFloat {
        (settings?.useFullInkOpacity == true ? 1 : opacity) * CGFloat(settings?.opacity ?? 1)
    }

    private func sizeFraction(_ uiWidth: CGFloat, _ settings: BrushSettings?) -> CGFloat {
        let lo = BrushType.sizeRange.lowerBound, hi = BrushType.sizeRange.upperBound
        var t = max(0, min(1, (uiWidth - lo) / (hi - lo)))
        if let settings {
            let a = CGFloat(min(settings.sizeMin, settings.sizeMax))
            let b = CGFloat(max(settings.sizeMin, settings.sizeMax))
            t = a + t * (b - a)
        }
        return min(1, max(0, t))
    }

    // Leave fine and medium strokes unchanged. Ease into 25% extra
    // diameter over the top fifth of each brush's full range.
    private func upperSizeBoost(_ t: CGFloat) -> CGFloat {
        let ramp = max(0, (t - 0.8) / 0.2)
        return 1 + 0.25 * ramp * ramp
    }

    func solidDiameter(_ width: CGFloat, settings: BrushSettings) -> CGFloat {
        let t = sizeFraction(width, settings)
        return 1 + 159 * t * t
    }

    // Keep the familiar 1–60 slider. Only its upper quarter grows with the canvas.
    // Stamps already scale with fit zoom. Limit extra coverage to protect preview memory.
    func canvasBoost(_ width: CGFloat, settings: BrushSettings, size: CGSize) -> CGFloat {
        let ratio = min(size.width, size.height) / 1536
        let limit: CGFloat = isStamp ? 1.5 : 3
        let ramp = max(0, (sizeFraction(width, settings) - 0.75) * 4)
        return 1 + (min(limit, max(1, ratio)) - 1) * ramp * ramp
    }

    func stampDiameter(_ width: CGFloat, settings: BrushSettings) -> CGFloat {
        let t = sizeFraction(width, settings)
        let range = BrushType.sizeRange
        let size = range.lowerBound + t * (range.upperBound - range.lowerBound)
        let scale: CGFloat = id.hasPrefix("studio.") ? defaultWidth / 20 : 1
        return size * 0.9 * scale * upperSizeBoost(t)
    }

    func tool(color: UIColor, width uiWidth: CGFloat, settings: BrushSettings? = nil) -> PKInkingTool {
        let mapped = nativeWidth(uiWidth, settings)
        let ink = color.multiplyingAlpha(inkOpacity(settings))
        if OpaqueInk.replaces(inkType) {
            // Marker / watercolor ink blends with the paint beneath when the
            // stroke finishes: paint with opaque pen ink of the same width,
            // capped at the pen's widest. The live renderer applies any
            // extra width to stroke points after the tool is created.
            let width = min(OpaqueInk.penWidth(for: inkType, toolWidth: mapped), OpaqueInk.penCap)
            return PKInkingTool(.pen, color: ink, width: width)
        }
        return PKInkingTool(inkType, color: ink, width: mapped)
    }

    /// The brush's own ink width (points) for a slider value.
    private func nativeWidth(_ uiWidth: CGFloat, _ settings: BrushSettings?) -> CGFloat {
        let valid = nativeSizeRange
        let t = sizeFraction(uiWidth, settings)
        return valid.lowerBound + t * (valid.upperBound - valid.lowerBound)
    }

    /// At the broad end, use the live stroke renderer beyond PencilKit's tool cap.
    /// Honour per-brush limits even if the sidebar is at maximum.
    func broadScale(_ width: CGFloat, settings: BrushSettings, canvasSize: CGSize = .zero) -> CGFloat {
        // All stroke brushes use the live renderer at broad sizes. Stamps
        // scale their particles separately through stampDiameter.
        guard !isStamp else { return 1 }
        let t = sizeFraction(width, settings)
        let ramp = max(0, (t - 0.65) / 0.35)
        let extra: CGFloat
        switch category {
        case .airbrushing: extra = 5
        case .sketching, .charcoals, .painting: extra = 3
        default: extra = 1
        }
        let scale = (1 + extra * ramp * ramp) * upperSizeBoost(t) * canvasBoost(width, settings: settings, size: canvasSize)
        // No sub-percent scaling: factor 1 lets PencilKit draw the stroke itself.
        return scale < 1.01 ? 1 : scale
    }

    /// The brush's size limits in points, kept inside the ink's valid range
    /// (PencilKit silently clamps widths outside it).
    var nativeSizeRange: ClosedRange<CGFloat> {
        let valid = inkType.validWidthRange
        let own = dynamics.sizeRange ?? (defaultWidth * 0.25)...(defaultWidth * 2.6)
        let lo = max(valid.lowerBound, min(own.lowerBound, valid.upperBound))
        let hi = min(valid.upperBound, own.upperBound)
        return hi > lo + 0.1 ? lo...hi : valid
    }

    /// Inverse of the size mapping in `tool(color:width:)`: the nominal slider
    /// value that draws `points` wide (Brush Settings size limits ignored).
    func nominalSize(forPoints points: CGFloat) -> CGFloat {
        let r = nativeSizeRange
        let t = max(0, min(1, (points - r.lowerBound) / max(r.upperBound - r.lowerBound, 0.01)))
        return BrushType.sizeRange.lowerBound + t * (BrushType.sizeRange.upperBound - BrushType.sizeRange.lowerBound)
    }

    /// How this brush responds to pressure, speed and jitter: the category's
    /// defaults with per-brush overrides (see `BrushType.dynamicsOverrides`).
    var dynamics: BrushDynamics {
        BrushType.dynamicsOverrides[rawValue] ?? BrushType.categoryDynamics(category)
    }

    /// This brush's particle recipe with the user's Brush Settings applied
    /// (spacing, scatter, size jitter).
    func stampStyle(_ settings: BrushSettings) -> StampStyle? {
        guard var style = stamp else { return nil }
        style.spacing *= CGFloat(max(settings.spacing, 0.1))
        style.scatter *= CGFloat(max(settings.scatter, 0))
        style.spacingJitter = settings[.spacingJitter]
        style.lateralJitter = settings[.lateral]
        style.linearJitter = settings[.linear]
        style.falloff = settings[.falloff]
        style.angle = (style.angle ?? 0) + settings[.angle] * .pi * 2
        style.hueJitter = max(style.hueJitter, settings[.hue])
        style.saturationJitter = settings[.saturation]
        style.brightnessJitter = max(style.brightnessJitter, settings[.brightness])
        let flow = CGFloat(settings[.flow])
        style.alpha = (style.alpha.lowerBound * flow)...(style.alpha.upperBound * flow)
        if settings.jitter > 0 {
            let j = CGFloat(settings.jitter)
            let lower = max(style.size.lowerBound * (1 - 0.8 * j), 0.01)
            let upper = max(style.size.upperBound * (1 + 0.6 * j), lower + 0.01)
            style.size = lower...upper
        }
        return style
    }
}

// MARK: - Library

extension BrushType {
    // Shipped brushes referenced from code (ids are persisted — never rename).
    static let pen = byID["pen"]!
    static let pencil = byID["pencil"]!
    static let stardust = byID["stardust"]!

    private static let byID: [String: BrushType] =
        Dictionary(uniqueKeysWithValues: library.map { ($0.rawValue, $0) })

    // Reusable particle recipes.
    private static let glitter = StampStyle(shapes: [.dot, .sparkle], weights: [0.75, 0.25],
                                            spacing: 0.5, scatter: 1.2, perBurst: 2...4,
                                            size: 0.3...0.8, alpha: 0.5...1, brightnessJitter: 0.25,
                                            whiteMix: 0.5)
    private static let fairyDust = StampStyle(shapes: [.dot, .sparkle, .star6], weights: [0.5, 0.3, 0.2],
                                              spacing: 0.9, scatter: 2.6, perBurst: 1...3,
                                              size: 0.4...1.0, alpha: 0.4...1, whiteMix: 0.6)
    private static let stars5 = StampStyle(shapes: [.star5], spacing: 1.6, scatter: 2.0,
                                           perBurst: 1...1, size: 0.5...1.3, alpha: 0.7...1,
                                           rotationJitter: 0.5)
    private static let hearts = StampStyle(shapes: [.heart], spacing: 1.7, scatter: 2.0,
                                           perBurst: 1...1, size: 0.5...1.3, alpha: 0.7...1,
                                           rotationJitter: 0.4)
    private static let spray = StampStyle(shapes: [.dot], spacing: 0.25, scatter: 1.0,
                                          perBurst: 5...9, size: 0.03...0.09, alpha: 0.5...1,
                                          rotationJitter: 0)
    private static let grain = StampStyle(shapes: [.dot], spacing: 0.3, scatter: 1.3,
                                          perBurst: 6...10, size: 0.02...0.06, alpha: 0.15...0.6,
                                          rotationJitter: 0, brightnessJitter: 0.15)
    private static let leaves = StampStyle(shapes: [.leaf], spacing: 1.4, scatter: 1.6,
                                           perBurst: 1...2, size: 0.6...1.2, alpha: 0.75...1,
                                           rotationJitter: .pi, hueJitter: 0.06, brightnessJitter: 0.15)
    private static let confetti = StampStyle(shapes: [.square, .dash, .triangle, .ring],
                                             spacing: 1.0, scatter: 2.4, perBurst: 1...3,
                                             size: 0.3...0.8, alpha: 0.85...1, rotationJitter: .pi,
                                             hueJitter: 1)
    private static let splatter = StampStyle(shapes: [.dot], spacing: 0.8, scatter: 2.6,
                                             perBurst: 1...4, size: 0.05...0.7, alpha: 0.8...1,
                                             rotationJitter: 0)

    static let library: [BrushType] = classic + StudioBrushSet.all.flatMap(\.brushes)

    /// Shipped categories retain their original membership and order.
    private static let classic: [BrushType] = [
        // ── Sparkles: particle brushes ───────────────────────────────────
        BrushType("stardust", "Stardust", .sparkles, "sparkles", ink: .marker, width: 20, stamp: .stardust),
        BrushType("starScatter", "Star Scatter", .sparkles, "star.fill", ink: .marker, width: 20, stamp: stars5),
        BrushType("rainbowStars", "Rainbow Stars", .sparkles, "star.leadinghalf.filled", ink: .marker, width: 20,
                  stamp: StampStyle(shapes: [.star5, .dot], weights: [0.6, 0.4], spacing: 1.3, scatter: 2.2,
                                    perBurst: 1...2, size: 0.5...1.2, alpha: 0.85...1, hueJitter: 1)),
        BrushType("twinkle", "Twinkle", .sparkles, "sparkle", ink: .marker, width: 20,
                  stamp: StampStyle(shapes: [.sparkle], spacing: 1.5, scatter: 2.0, perBurst: 1...1,
                                    size: 0.5...1.4, alpha: 0.6...1, rotationJitter: 0.3, whiteMix: 0.3)),
        BrushType("glitter", "Glitter", .sparkles, "sparkles.rectangle.stack", ink: .marker, width: 16, stamp: glitter),
        BrushType("rainbowGlitter", "Rainbow Glitter", .sparkles, "rainbow", ink: .marker, width: 16,
                  stamp: StampStyle(shapes: [.dot, .sparkle], weights: [0.75, 0.25], spacing: 0.5, scatter: 1.2,
                                    perBurst: 2...4, size: 0.3...0.8, alpha: 0.6...1, hueJitter: 1, whiteMix: 0.3)),
        BrushType("fairyDust", "Fairy Dust", .sparkles, "wand.and.stars", ink: .marker, width: 20, stamp: fairyDust),
        BrushType("starryNight", "Starry Night", .sparkles, "moon.stars.fill", ink: .marker, width: 18,
                  stamp: StampStyle(shapes: [.dot, .sparkle, .star5], weights: [0.6, 0.25, 0.15], spacing: 1.0,
                                    scatter: 3.0, perBurst: 1...3, size: 0.4...1.1, alpha: 0.4...1, whiteMix: 0.5)),
        BrushType("hearts", "Hearts", .sparkles, "heart.fill", ink: .marker, width: 22, stamp: hearts),
        BrushType("rainbowHearts", "Rainbow Hearts", .sparkles, "heart.circle.fill", ink: .marker, width: 22,
                  stamp: StampStyle(shapes: [.heart], spacing: 1.6, scatter: 2.0, perBurst: 1...1,
                                    size: 0.5...1.2, alpha: 0.85...1, rotationJitter: 0.4, hueJitter: 1)),
        BrushType("confetti", "Confetti", .sparkles, "party.popper.fill", ink: .marker, width: 18, stamp: confetti),
        BrushType("flowerScatter", "Flower Scatter", .sparkles, "camera.macro", ink: .marker, width: 24,
                  stamp: StampStyle(shapes: [.flower], spacing: 1.8, scatter: 1.8, perBurst: 1...1,
                                    size: 0.6...1.2, alpha: 0.85...1, rotationJitter: .pi, hueJitter: 0.08)),
        BrushType("magicWand", "Magic Wand", .sparkles, "wand.and.rays", ink: .pen, width: 6,
                  effects: [.glow(spread: 1.4, core: true), .sprinkle(fairyDust, every: 0.5, size: 4)]),
        BrushType("glitterPen", "Glitter Pen", .sparkles, "pencil.tip.crop.circle.badge.plus", ink: .pen, width: 6,
                  effects: [.sprinkle(glitter, every: 0.35, size: 4)]),
        BrushType("starTrail", "Star Trail", .sparkles, "star.square.on.square", ink: .monoline, width: 4,
                  effects: [.sprinkle(stars5, every: 0.6, size: 5)]),
        BrushType("heartTrail", "Heart Trail", .sparkles, "heart.text.square", ink: .pen, width: 5,
                  effects: [.sprinkle(hearts, every: 0.7, size: 5)]),

        // ── Sketching ───────────────────────────────────────────────────
        BrushType("pencil", "Pencil", .sketching, "pencil", ink: .pencil, width: 4),
        BrushType("looseSketch", "Loose Sketch", .sketching, "scribble", ink: .pencil, width: 4, opacity: 0.85,
                  effects: [.sketchy(copies: 2, wobble: 0.8)]),
        BrushType("softGraphite", "Soft Graphite", .sketching, "pencil.line", ink: .pencil, width: 10, opacity: 0.8),
        BrushType("hardLead", "Hard Lead", .sketching, "pencil", ink: .pencil, width: 2, opacity: 0.7),
        BrushType("colouredPencil", "Coloured Pencil", .sketching, "pencil.and.scribble", ink: .pencil, width: 6, opacity: 0.9),
        BrushType("construction", "Construction Line", .sketching, "line.diagonal", ink: .monoline, width: 2, opacity: 0.4),
        BrushType("graphiteStick", "Graphite Stick", .sketching, "rectangle.portrait", ink: .pencil, width: 12,
                  effects: [.strands(count: 3, spread: 0.8, jitter: 0.6)]),
        BrushType("hatching", "Hatching", .sketching, "line.3.horizontal", ink: .marker, width: 18,
                  stamp: StampStyle(shapes: [.dash], spacing: 0.25, scatter: 0.15, perBurst: 1...1,
                                    size: 0.9...1.1, alpha: 0.6...0.9, rotationJitter: 0.05, angle: -.pi / 4)),
        BrushType("crossHatch", "Cross Hatch", .sketching, "number", ink: .marker, width: 18,
                  stamp: StampStyle(shapes: [.cross], spacing: 0.3, scatter: 0.2, perBurst: 1...1,
                                    size: 0.9...1.1, alpha: 0.5...0.85, rotationJitter: 0.05, angle: .pi / 4)),

        // ── Inking ──────────────────────────────────────────────────────
        BrushType("pen", "Studio Pen", .inking, "pencil.tip", ink: .pen, width: 5),
        BrushType("fountain", "Fountain Pen", .inking, "pencil.and.outline", ink: .fountainPen, width: 7),
        BrushType("monoline", "Monoline", .inking, "line.diagonal", ink: .pen, width: 5),   // even width via dynamics
        BrushType("technical", "Technical Pen", .inking, "ruler", ink: .pen, width: 3),
        BrushType("gel", "Gel Pen", .inking, "pencil.tip.crop.circle", ink: .pen, width: 8, opacity: 0.95),
        BrushType("brushPen", "Brush Pen", .inking, "paintbrush.pointed", ink: .pen, width: 10, opacity: 0.9),
        BrushType("dryInk", "Dry Ink", .inking, "drop.halffull", ink: .pen, width: 8,
                  effects: [.strands(count: 3, spread: 0.5, jitter: 0.5)]),
        BrushType("thickLiner", "Thick Liner", .inking, "line.diagonal", ink: .pen, width: 16),
        BrushType("mappingPen", "Mapping Pen", .inking, "pencil.tip", ink: .fountainPen, width: 2),
        BrushType("dottedLiner", "Dotted Liner", .inking, "circle.dotted", ink: .pen, width: 6,
                  effects: [.dashed(dash: 0.15, gap: 1.4)]),

        // ── Drawing ─────────────────────────────────────────────────────
        BrushType("feltTip", "Felt Tip", .drawing, "pencil.tip", ink: .marker, width: 8, opacity: 0.9),
        BrushType("fineliner", "Fineliner", .drawing, "pencil.line", ink: .pen, width: 2),
        BrushType("ballpoint", "Ballpoint", .drawing, "pencil", ink: .pen, width: 2, opacity: 0.85),
        BrushType("fibrePen", "Fibre Pen", .drawing, "scribble.variable", ink: .pen, width: 6,
                  effects: [.strands(count: 2, spread: 0.25, jitter: 0.3)]),
        BrushType("gelRoller", "Gel Roller", .drawing, "pencil.tip.crop.circle", ink: .pen, width: 4, opacity: 0.95),
        BrushType("permanentMarker", "Permanent Marker", .drawing, "highlighter", ink: .marker, width: 14, opacity: 0.95),
        BrushType("brushMarker", "Brush Marker", .drawing, "paintbrush.pointed.fill", ink: .fountainPen, width: 12, opacity: 0.9),

        // ── Painting ────────────────────────────────────────────────────
        BrushType("oil", "Oil Paint", .painting, "paintbrush.fill", ink: .marker, width: 20, opacity: 0.85,
                  effects: [.strands(count: 5, spread: 0.9, jitter: 0.4)]),
        BrushType("gouache", "Gouache", .painting, "paintbrush", ink: .marker, width: 20, opacity: 0.7),
        BrushType("acrylic", "Acrylic", .painting, "paintbrush.fill", ink: .marker, width: 16),
        BrushType("flatBrush", "Flat Brush", .painting, "rectangle.fill", ink: .marker, width: 24,
                  effects: [.strands(count: 6, spread: 1.0, jitter: 0.35)]),
        BrushType("roundBristle", "Round Bristle", .painting, "circle.fill", ink: .marker, width: 18,
                  effects: [.strands(count: 5, spread: 0.8, jitter: 0.5)]),
        BrushType("dryBrush", "Dry Brush", .painting, "paintbrush.pointed", ink: .pen, width: 22,
                  effects: [.strands(count: 9, spread: 1.3, jitter: 0.9)]),
        BrushType("thickPaint", "Thick Paint", .painting, "paintpalette.fill", ink: .marker, width: 24, opacity: 0.95,
                  effects: [.shadow(dx: 0.08, dy: 0.1, alpha: 0.25)]),
        BrushType("wetBlend", "Wet Blend", .painting, "drop.fill", ink: .watercolor, width: 30, opacity: 0.6),
        BrushType("paletteKnife", "Palette Knife", .painting, "triangle.fill", ink: .marker, width: 28,
                  effects: [.strands(count: 2, spread: 0.2, jitter: 0.1)]),

        // ── Artistic ────────────────────────────────────────────────────
        BrushType("pastel", "Soft Pastel", .artistic, "paintbrush", ink: .crayon, width: 16, opacity: 0.7),
        BrushType("chalk", "Chalk", .artistic, "pencil.line", ink: .crayon, width: 14, opacity: 0.6),
        BrushType("crayon", "Crayon", .artistic, "scribble", ink: .crayon, width: 12, opacity: 0.85),
        BrushType("oilPastel", "Oil Pastel", .artistic, "paintbrush.fill", ink: .crayon, width: 16,
                  effects: [.strands(count: 3, spread: 0.5, jitter: 0.4)]),
        BrushType("conte", "Conté", .artistic, "rectangle.portrait.fill", ink: .crayon, width: 10, opacity: 0.8),
        BrushType("sponge", "Sponge", .artistic, "aqi.medium", ink: .marker, width: 26,
                  stamp: StampStyle(shapes: [.dot], spacing: 0.35, scatter: 1.0, perBurst: 4...7,
                                    size: 0.08...0.3, alpha: 0.25...0.7, rotationJitter: 0, brightnessJitter: 0.1)),
        BrushType("stipple", "Stipple", .artistic, "circle.grid.cross", ink: .marker, width: 18,
                  stamp: StampStyle(shapes: [.dot], spacing: 0.45, scatter: 1.1, perBurst: 2...4,
                                    size: 0.08...0.14, alpha: 0.9...1, rotationJitter: 0)),
        BrushType("pointillist", "Pointillist", .artistic, "circle.hexagongrid.fill", ink: .marker, width: 22,
                  stamp: StampStyle(shapes: [.dot], spacing: 0.4, scatter: 1.2, perBurst: 2...4,
                                    size: 0.15...0.3, alpha: 0.85...1, rotationJitter: 0,
                                    hueJitter: 0.08, brightnessJitter: 0.2)),
        BrushType("scribbler", "Scribbler", .artistic, "scribble.variable", ink: .pen, width: 3,
                  effects: [.sketchy(copies: 3, wobble: 2.5)]),

        // ── Calligraphy ─────────────────────────────────────────────────
        BrushType("chiselNib", "Chisel Nib", .calligraphy, "pencil.tip", ink: .fountainPen, width: 12),
        BrushType("copperplate", "Copperplate", .calligraphy, "signature", ink: .fountainPen, width: 6),
        BrushType("brushScript", "Brush Script", .calligraphy, "paintbrush.pointed", ink: .fountainPen, width: 16),
        BrushType("monoScript", "Monoline Script", .calligraphy, "textformat", ink: .monoline, width: 6),
        BrushType("shadedScript", "Shaded Script", .calligraphy, "shadow", ink: .fountainPen, width: 12,
                  effects: [.shadow(dx: 0.25, dy: 0.25, alpha: 0.35)]),
        BrushType("outlineScript", "Outline Script", .calligraphy, "character.textbox", ink: .fountainPen, width: 16,
                  effects: [.outline(inner: .white)]),
        BrushType("chalkLettering", "Chalk Lettering", .calligraphy, "textformat.abc", ink: .crayon, width: 8),

        // ── Airbrushing ─────────────────────────────────────────────────
        BrushType("airbrush", "Airbrush", .airbrushing, "wind", ink: .marker, width: 26, opacity: 0.35),
        BrushType("softAirbrush", "Soft Airbrush", .airbrushing, "aqi.low", ink: .marker, width: 30, opacity: 0.18,
                  effects: [.glow(spread: 1.2, core: false)]),
        BrushType("mediumAirbrush", "Medium Airbrush", .airbrushing, "aqi.medium", ink: .marker, width: 26, opacity: 0.4),
        BrushType("hardAirbrush", "Hard Airbrush", .airbrushing, "aqi.high", ink: .marker, width: 22, opacity: 0.65),
        BrushType("fadeSpray", "Fade Spray", .airbrushing, "humidity", ink: .marker, width: 30,
                  stamp: StampStyle(shapes: [.dot], spacing: 0.25, scatter: 1.4, perBurst: 6...10,
                                    size: 0.02...0.07, alpha: 0.2...0.6, rotationJitter: 0)),
        BrushType("softBlush", "Soft Blush", .airbrushing, "circle.fill", ink: .watercolor, width: 36, opacity: 0.25),
        BrushType("mist", "Mist", .airbrushing, "cloud.fog", ink: .marker, width: 34,
                  stamp: StampStyle(shapes: [.dot], spacing: 0.3, scatter: 1.6, perBurst: 6...10,
                                    size: 0.02...0.05, alpha: 0.1...0.35, rotationJitter: 0)),

        // ── Spray Paints ────────────────────────────────────────────────
        BrushType("sprayCan", "Spray Can", .sprayPaints, "aqi.high", ink: .marker, width: 24, stamp: spray),
        BrushType("fatCap", "Fat Cap", .sprayPaints, "circle.dashed", ink: .marker, width: 34,
                  stamp: StampStyle(shapes: [.dot], spacing: 0.2, scatter: 1.4, perBurst: 8...12,
                                    size: 0.03...0.1, alpha: 0.5...1, rotationJitter: 0)),
        BrushType("splatter", "Splatter", .sprayPaints, "drop.triangle.fill", ink: .marker, width: 22, stamp: splatter),
        BrushType("drips", "Drips", .sprayPaints, "drop.fill", ink: .marker, width: 22,
                  stamp: StampStyle(shapes: [.drop, .dot], weights: [0.4, 0.6], spacing: 0.9, scatter: 1.5,
                                    perBurst: 1...3, size: 0.2...0.8, alpha: 0.85...1, rotationJitter: 0.1, angle: .pi)),
        BrushType("flicks", "Flicks", .sprayPaints, "line.diagonal.arrow", ink: .marker, width: 20,
                  stamp: StampStyle(shapes: [.dash], spacing: 0.7, scatter: 1.6, perBurst: 1...3,
                                    size: 0.2...0.6, alpha: 0.7...1, rotationJitter: 0.4, followDirection: true)),
        BrushType("speckle", "Speckle", .sprayPaints, "circle.grid.3x3", ink: .marker, width: 24,
                  stamp: StampStyle(shapes: [.dot], spacing: 0.6, scatter: 2.2, perBurst: 2...4,
                                    size: 0.03...0.12, alpha: 0.7...1, rotationJitter: 0)),
        BrushType("graffiti", "Graffiti Marker", .sprayPaints, "highlighter", ink: .marker, width: 20, opacity: 0.95,
                  effects: [.sprinkle(splatter, every: 1.0, size: 1.5)]),

        // ── Textures ────────────────────────────────────────────────────
        BrushType("grain", "Grain", .textures, "circle.dotted", ink: .marker, width: 28, stamp: grain),
        BrushType("canvasWeave", "Canvas Weave", .textures, "squareshape.split.3x3", ink: .marker, width: 18,
                  stamp: StampStyle(shapes: [.cross], spacing: 0.35, scatter: 0.9, perBurst: 2...3,
                                    size: 0.15...0.25, alpha: 0.3...0.6, rotationJitter: 0.05)),
        BrushType("halftone", "Halftone", .textures, "circle.grid.2x2.fill", ink: .marker, width: 18,
                  stamp: StampStyle(shapes: [.dot], spacing: 0.7, scatter: 0, perBurst: 1...1,
                                    size: 0.5...0.5, alpha: 1...1, rotationJitter: 0, regular: true)),
        BrushType("staticNoise", "Static", .textures, "tv", ink: .marker, width: 26,
                  stamp: StampStyle(shapes: [.square], spacing: 0.3, scatter: 1.2, perBurst: 4...8,
                                    size: 0.05...0.12, alpha: 0.3...0.9, rotationJitter: 0, brightnessJitter: 0.4)),
        BrushType("woodGrain", "Wood Grain", .textures, "line.3.horizontal.decrease", ink: .pencil, width: 16,
                  effects: [.strands(count: 7, spread: 1.4, jitter: 0.7)]),
        BrushType("sandpaper", "Sandpaper", .textures, "square.grid.4x3.fill", ink: .marker, width: 24,
                  stamp: StampStyle(shapes: [.dot, .dash], weights: [0.8, 0.2], spacing: 0.3, scatter: 1.2,
                                    perBurst: 4...7, size: 0.04...0.15, alpha: 0.3...0.8, rotationJitter: .pi)),
        BrushType("burlap", "Burlap", .textures, "number.square", ink: .marker, width: 22,
                  stamp: StampStyle(shapes: [.cross], spacing: 0.4, scatter: 1.0, perBurst: 2...4,
                                    size: 0.2...0.35, alpha: 0.4...0.8, rotationJitter: 0.2, brightnessJitter: 0.15)),

        // ── Abstract ────────────────────────────────────────────────────
        BrushType("rainbow", "Rainbow", .abstract, "rainbow", ink: .pen, width: 10,
                  effects: [.rainbow(segment: 1.5, range: 1)]),
        BrushType("gradientInk", "Gradient Ink", .abstract, "circle.lefthalf.filled", ink: .marker, width: 14,
                  effects: [.rainbow(segment: 1.2, range: 0.25)]),
        BrushType("ribbons", "Ribbons", .abstract, "wind", ink: .pen, width: 18,
                  effects: [.strands(count: 4, spread: 1.6, jitter: 0), .rainbow(segment: 3, range: 0.5)]),
        BrushType("geometric", "Geometric", .abstract, "triangle", ink: .marker, width: 22,
                  stamp: StampStyle(shapes: [.triangle, .square], spacing: 1.2, scatter: 1.8, perBurst: 1...2,
                                    size: 0.5...1.2, alpha: 0.6...1, rotationJitter: .pi, hueJitter: 0.15)),
        BrushType("bokeh", "Bokeh", .abstract, "circle.circle.fill", ink: .marker, width: 26,
                  stamp: StampStyle(shapes: [.dot], spacing: 1.0, scatter: 2.0, perBurst: 1...2,
                                    size: 0.5...1.6, alpha: 0.15...0.45, rotationJitter: 0, hueJitter: 0.1)),
        BrushType("circles", "Circles", .abstract, "circle", ink: .marker, width: 22,
                  stamp: StampStyle(shapes: [.ring], spacing: 1.2, scatter: 1.6, perBurst: 1...2,
                                    size: 0.4...1.4, alpha: 0.6...1)),
        BrushType("shards", "Shards", .abstract, "triangle.fill", ink: .marker, width: 20,
                  stamp: StampStyle(shapes: [.triangle], spacing: 0.9, scatter: 1.4, perBurst: 1...2,
                                    size: 0.3...0.9, alpha: 0.7...1, rotationJitter: 0.5, followDirection: true,
                                    brightnessJitter: 0.25)),

        // ── Charcoals ───────────────────────────────────────────────────
        BrushType("charcoal", "Charcoal", .charcoals, "scribble.variable", ink: .pencil, width: 10, opacity: 0.7),
        BrushType("willowCharcoal", "Willow Charcoal", .charcoals, "scribble", ink: .pencil, width: 8, opacity: 0.75,
                  effects: [.strands(count: 3, spread: 0.6, jitter: 0.5)]),
        BrushType("compressedCharcoal", "Compressed Charcoal", .charcoals, "rectangle.fill", ink: .crayon, width: 16, opacity: 0.9),
        BrushType("charcoalBlock", "Charcoal Block", .charcoals, "rectangle.portrait.fill", ink: .crayon, width: 22,
                  effects: [.strands(count: 5, spread: 1.2, jitter: 0.6)]),
        BrushType("smudgeCharcoal", "Smudge Charcoal", .charcoals, "hand.draw", ink: .watercolor, width: 26, opacity: 0.45),
        BrushType("vineCharcoal", "Vine Charcoal", .charcoals, "pencil.line", ink: .pencil, width: 5,
                  effects: [.sketchy(copies: 2, wobble: 0.6)]),

        // ── Elements ────────────────────────────────────────────────────
        BrushType("rain", "Rain", .elements, "cloud.rain", ink: .marker, width: 22,
                  stamp: StampStyle(shapes: [.dash], spacing: 0.6, scatter: 3.0, perBurst: 2...3,
                                    size: 0.6...1.4, alpha: 0.4...0.8, rotationJitter: 0.05, angle: .pi / 2 + 0.2)),
        BrushType("snow", "Snow", .elements, "snowflake", ink: .marker, width: 22,
                  stamp: StampStyle(shapes: [.flake, .dot], weights: [0.35, 0.65], spacing: 0.9, scatter: 2.8,
                                    perBurst: 1...3, size: 0.4...1.1, alpha: 0.6...1, rotationJitter: .pi, whiteMix: 0.8)),
        BrushType("embers", "Embers", .elements, "flame", ink: .marker, width: 20,
                  stamp: StampStyle(shapes: [.dot, .sparkle], weights: [0.8, 0.2], spacing: 0.8, scatter: 2.4,
                                    perBurst: 1...3, size: 0.2...0.8, alpha: 0.5...1, hueJitter: 0.05, whiteMix: 0.3)),
        BrushType("naturalCloud", "Natural Cloud", .elements, "cloud.fog.fill", ink: .pen, width: 34,
                  effects: [.naturalCloud(density: NaturalCloud.density, softness: NaturalCloud.softness)]),
        BrushType("clouds", "Clouds", .elements, "cloud.fill", ink: .marker, width: 30,
                  stamp: .cloudBank),
        BrushType("bubbles", "Bubbles", .elements, "bubbles.and.sparkles", ink: .marker, width: 22,
                  stamp: StampStyle(shapes: [.ring], spacing: 1.1, scatter: 2.0, perBurst: 1...2,
                                    size: 0.4...1.3, alpha: 0.5...0.9)),
        BrushType("waterDrops", "Water Drops", .elements, "drop", ink: .marker, width: 20,
                  stamp: StampStyle(shapes: [.drop], spacing: 1.2, scatter: 2.0, perBurst: 1...2,
                                    size: 0.4...1.0, alpha: 0.6...0.95, rotationJitter: 0.2, whiteMix: 0.2)),
        BrushType("smoke", "Smoke", .elements, "smoke", ink: .marker, width: 30,
                  stamp: StampStyle(shapes: [.dot], spacing: 0.4, scatter: 1.2, perBurst: 2...4,
                                    size: 0.6...1.6, alpha: 0.05...0.15, rotationJitter: 0)),
        BrushType("lightning", "Lightning", .elements, "bolt.fill", ink: .pen, width: 4,
                  effects: [.jagged(amplitude: 3, step: 6), .glow(spread: 2, core: true)]),

        // ── Luminance ───────────────────────────────────────────────────
        BrushType("glowPen", "Glow Pen", .luminance, "light.max", ink: .pen, width: 6,
                  effects: [.glow(spread: 1.4, core: true)]),
        BrushType("neon", "Neon", .luminance, "lightbulb.max.fill", ink: .monoline, width: 4,
                  effects: [.glow(spread: 2.5, core: true)]),
        BrushType("lightPen", "Light Pen", .luminance, "sun.max.fill", ink: .marker, width: 10,
                  effects: [.glow(spread: 2.2, core: true)]),
        BrushType("softGlow", "Soft Glow", .luminance, "sun.haze.fill", ink: .marker, width: 16, opacity: 0.5,
                  effects: [.glow(spread: 3, core: false)]),
        BrushType("laser", "Laser", .luminance, "line.diagonal", ink: .monoline, width: 2,
                  effects: [.glow(spread: 4, core: true)]),
        BrushType("starlightPen", "Starlight Pen", .luminance, "moon.stars", ink: .pen, width: 5,
                  effects: [.glow(spread: 1.6, core: true), .sprinkle(.stardust, every: 0.6, size: 4)]),
        BrushType("flare", "Flare", .luminance, "sparkle", ink: .marker, width: 26,
                  stamp: StampStyle(shapes: [.sparkle, .dot], weights: [0.4, 0.6], spacing: 1.6, scatter: 1.6,
                                    perBurst: 1...2, size: 0.6...1.6, alpha: 0.4...1, rotationJitter: 0.2, whiteMix: 0.8)),

        // ── Industrial ──────────────────────────────────────────────────
        BrushType("dashedLine", "Dashed Line", .industrial, "line.3.horizontal", ink: .monoline, width: 4,
                  effects: [.dashed(dash: 2.5, gap: 1.6)]),
        BrushType("stitch", "Stitch", .industrial, "scissors", ink: .monoline, width: 3,
                  effects: [.dashed(dash: 1.4, gap: 1.2)]),
        BrushType("doubleLine", "Double Line", .industrial, "equal", ink: .monoline, width: 6,
                  effects: [.strands(count: 2, spread: 2.5, jitter: 0)]),
        BrushType("railTrack", "Rail Track", .industrial, "tram", ink: .monoline, width: 8,
                  effects: [.sprinkle(StampStyle(shapes: [.dash], spacing: 0.6, scatter: 0, perBurst: 1...1,
                                                 size: 1...1, alpha: 1...1, rotationJitter: 0, angle: .pi / 2,
                                                 followDirection: true, regular: true),
                                      every: 0.8, size: 2.4),
                            .strands(count: 2, spread: 2.2, jitter: 0)]),
        BrushType("concrete", "Concrete", .industrial, "square.stack.3d.down.forward", ink: .marker, width: 28,
                  stamp: StampStyle(shapes: [.dot, .square], weights: [0.8, 0.2], spacing: 0.3, scatter: 1.2,
                                    perBurst: 5...8, size: 0.04...0.14, alpha: 0.3...0.8, rotationJitter: .pi,
                                    brightnessJitter: 0.3)),
        BrushType("rusty", "Rusty", .industrial, "wrench.adjustable", ink: .crayon, width: 14,
                  effects: [.sprinkle(grain, every: 0.3, size: 2)]),
        BrushType("tape", "Tape", .industrial, "bandage", ink: .marker, width: 28, opacity: 0.9,
                  effects: [.shadow(dx: 0.05, dy: 0.08, alpha: 0.2)]),

        // ── Organic ─────────────────────────────────────────────────────
        BrushType("grass", "Grass", .organic, "leaf", ink: .marker, width: 26,
                  stamp: StampStyle(shapes: [.blade], spacing: 0.25, scatter: 0.5, perBurst: 2...3,
                                    size: 0.6...1.4, alpha: 0.8...1, rotationJitter: 0.35,
                                    hueJitter: 0.05, brightnessJitter: 0.2)),
        BrushType("leaves", "Leaves", .organic, "leaf.fill", ink: .marker, width: 22, stamp: leaves),
        BrushType("petals", "Petals", .organic, "camera.macro.circle", ink: .marker, width: 20,
                  stamp: StampStyle(shapes: [.petal], spacing: 1.1, scatter: 2.0, perBurst: 1...2,
                                    size: 0.5...1.0, alpha: 0.75...1, rotationJitter: .pi, hueJitter: 0.06,
                                    whiteMix: 0.2)),
        BrushType("vine", "Vine", .organic, "laurel.leading", ink: .pen, width: 4,
                  effects: [.sprinkle(leaves, every: 0.6, size: 5)]),
        BrushType("fur", "Fur", .organic, "pawprint", ink: .marker, width: 18,
                  stamp: StampStyle(shapes: [.blade], spacing: 0.2, scatter: 0.6, perBurst: 2...4,
                                    size: 0.4...0.9, alpha: 0.6...1, rotationJitter: 0.5, followDirection: true,
                                    brightnessJitter: 0.15)),
        BrushType("twigs", "Twigs", .organic, "tree", ink: .pen, width: 5,
                  effects: [.strands(count: 3, spread: 1.5, jitter: 0.8), .sketchy(copies: 1, wobble: 1)]),
        BrushType("moss", "Moss", .organic, "circle.hexagonpath.fill", ink: .marker, width: 24,
                  stamp: StampStyle(shapes: [.dot], spacing: 0.3, scatter: 1.0, perBurst: 5...8,
                                    size: 0.05...0.2, alpha: 0.5...1, rotationJitter: 0,
                                    hueJitter: 0.08, brightnessJitter: 0.25)),

        // ── Water ───────────────────────────────────────────────────────
        BrushType("watercolor", "Watercolor", .water, "drop", ink: .watercolor, width: 24, opacity: 0.5),
        BrushType("ink", "Ink Bleed", .water, "drop.fill", ink: .watercolor, width: 12, opacity: 0.8),
        BrushType("wetWash", "Wet Wash", .water, "water.waves", ink: .watercolor, width: 36, opacity: 0.35),
        BrushType("bleed", "Bleed Edge", .water, "drop.circle", ink: .watercolor, width: 20, opacity: 0.6,
                  effects: [.glow(spread: 0.8, core: false)]),
        BrushType("ripples", "Ripples", .water, "circle.dotted.circle", ink: .marker, width: 26,
                  stamp: StampStyle(shapes: [.ring], spacing: 1.4, scatter: 1.4, perBurst: 1...2,
                                    size: 0.5...1.5, alpha: 0.3...0.7)),
        BrushType("saltTexture", "Salt Texture", .water, "aqi.low", ink: .marker, width: 26,
                  stamp: StampStyle(shapes: [.dot], spacing: 0.4, scatter: 1.4, perBurst: 3...6,
                                    size: 0.03...0.1, alpha: 0.4...0.9, rotationJitter: 0, whiteMix: 0.7)),
        BrushType("splash", "Splash", .water, "drop.degreesign", ink: .marker, width: 24,
                  stamp: StampStyle(shapes: [.drop, .dot], weights: [0.3, 0.7], spacing: 0.9, scatter: 2.4,
                                    perBurst: 1...3, size: 0.1...0.7, alpha: 0.6...1, rotationJitter: .pi)),

        // ── Retro ───────────────────────────────────────────────────────
        BrushType("retroOutline", "Retro Outline", .retro, "character.textbox", ink: .marker, width: 22,
                  effects: [.outline(inner: .white)]),
        BrushType("dropShadow", "Drop Shadow", .retro, "shadow", ink: .pen, width: 10,
                  effects: [.shadow(dx: 0.4, dy: 0.4, alpha: 0.5)]),
        BrushType("popDots", "Pop Dots", .retro, "circle.grid.2x1.fill", ink: .marker, width: 26,
                  stamp: StampStyle(shapes: [.dot], spacing: 1.1, scatter: 0, perBurst: 1...1,
                                    size: 0.55...0.55, alpha: 1...1, rotationJitter: 0, regular: true)),
        BrushType("comicInk", "Comic Ink", .retro, "bubble.left.fill", ink: .fountainPen, width: 10,
                  effects: [.shadow(dx: 0.3, dy: 0.3, alpha: 0.9)]),
        BrushType("pixel", "Pixel", .retro, "square.grid.3x3.fill", ink: .marker, width: 16,
                  stamp: StampStyle(shapes: [.square], spacing: 0.7, scatter: 0, perBurst: 1...1,
                                    size: 1...1, alpha: 1...1, rotationJitter: 0, regular: true)),
        BrushType("starburst", "Starburst", .retro, "seal.fill", ink: .marker, width: 26,
                  stamp: StampStyle(shapes: [.star6, .star5], spacing: 1.6, scatter: 1.4, perBurst: 1...1,
                                    size: 0.7...1.3, alpha: 0.9...1, rotationJitter: 0.4)),

        // ── Vintage ─────────────────────────────────────────────────────
        BrushType("oldInk", "Old Ink", .vintage, "book.closed", ink: .fountainPen, width: 6, opacity: 0.85,
                  effects: [.sketchy(copies: 1, wobble: 0.2)]),
        BrushType("sepiaWash", "Sepia Wash", .vintage, "photo", ink: .watercolor, width: 30, opacity: 0.4),
        BrushType("fadedLine", "Faded Line", .vintage, "pencil.line", ink: .pencil, width: 6, opacity: 0.5,
                  effects: [.strands(count: 3, spread: 0.4, jitter: 0.6)]),
        BrushType("distressed", "Distressed", .vintage, "rectangle.dashed", ink: .crayon, width: 16,
                  effects: [.strands(count: 4, spread: 0.9, jitter: 0.8), .sprinkle(grain, every: 0.35, size: 1.6)]),
        BrushType("letterpress", "Letterpress", .vintage, "printer", ink: .marker, width: 14, opacity: 0.85,
                  effects: [.shadow(dx: 0.06, dy: 0.06, alpha: 0.2)]),

        // ── Touch-ups ───────────────────────────────────────────────────
        BrushType("marker", "Marker", .touchups, "highlighter", ink: .marker, width: 18, opacity: 0.5),
        BrushType("highlighter", "Highlighter", .touchups, "highlighter", ink: .marker, width: 22, opacity: 0.35),
        BrushType("shine", "Shine", .touchups, "sparkle", ink: .marker, width: 18,
                  stamp: StampStyle(shapes: [.sparkle], spacing: 2.0, scatter: 0.8, perBurst: 1...1,
                                    size: 0.6...1.2, alpha: 0.85...1, rotationJitter: 0.2, whiteMix: 1)),
        BrushType("highlightDot", "Highlight Dot", .touchups, "circle.fill", ink: .marker, width: 14,
                  stamp: StampStyle(shapes: [.dot], spacing: 2.4, scatter: 0.3, perBurst: 1...1,
                                    size: 0.3...0.5, alpha: 0.9...1, rotationJitter: 0, whiteMix: 1)),
        BrushType("glossLine", "Gloss Line", .touchups, "line.diagonal", ink: .monoline, width: 3,
                  effects: [.glow(spread: 1, core: true)]),
        BrushType("freckles", "Freckles", .touchups, "circle.grid.3x3", ink: .marker, width: 20,
                  stamp: StampStyle(shapes: [.dot], spacing: 1.0, scatter: 1.6, perBurst: 1...2,
                                    size: 0.06...0.16, alpha: 0.4...0.8, rotationJitter: 0, brightnessJitter: 0.2)),
        BrushType("blush", "Blush", .touchups, "circle.lefthalf.filled", ink: .watercolor, width: 36, opacity: 0.2),
    ]
}

extension UIColor {
    /// Returns the colour with its alpha scaled by `factor` (clamped to 0...1).
    func multiplyingAlpha(_ factor: CGFloat) -> UIColor {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 1
        getRed(&r, green: &g, blue: &b, alpha: &a)
        return UIColor(red: r, green: g, blue: b, alpha: max(0, min(1, a * factor)))
    }
}

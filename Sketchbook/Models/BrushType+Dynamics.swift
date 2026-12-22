import CoreGraphics

/// Per-brush dynamics: what makes brushes that share a PencilKit ink feel and
/// look different (Procreate Brush Studio model — see `BrushDynamics`).
extension BrushType {

    /// Pencil, crayon and watercolor ink: strokes stay exactly as PencilKit
    /// drew them (see `PKInk.keepsNativePoints`), so smoothing, taper and the
    /// pressure / speed dynamics don't apply.
    // Watercolor brushes paint with pen ink since 1.12 (`OpaqueInk`).
    var keepsNativePoints: Bool { [.pencil, .crayon].contains(inkType) }

    /// Plain brushes (no effects, no particles) draw directly with PencilKit,
    /// like Procreate's one-engine strokes: Apple Pencil pressure and tilt
    /// come from the ink itself, and the stroke is never replaced on lift
    /// (1.11). Their StreamLine, taper and pressure / speed dynamics don't
    /// apply; only effect brushes are redrawn by the app.
    var drawsDirect: Bool { !isStamp && effects.isEmpty }

    static func categoryDynamics(_ c: Category) -> BrushDynamics {
        switch c {
        case .sketching:
            return BrushDynamics(pressureSize: 0.35, pressureOpacity: 0.35, sizeJitter: 0.1,
                                 taper: 0.12, streamline: 0.08)
        case .inking:
            return BrushDynamics(pressureSize: 0.6, taper: 0.35, streamline: 0.45)
        case .drawing:
            return BrushDynamics(pressureSize: 0.15, pressureOpacity: 0.2, taper: 0.05, streamline: 0.2)
        case .painting:
            return BrushDynamics(pressureSize: 0.5, pressureOpacity: 0.3, speedSize: 0.2, sizeJitter: 0.12,
                                 taper: 0.25, streamline: 0.15)
        case .artistic:
            return BrushDynamics(pressureSize: 0.3, pressureOpacity: 0.45, opacityJitter: 0.2, taper: 0.1)
        case .calligraphy:
            return BrushDynamics(pressureSize: 0.85, speedSize: 0.3, taper: 0.4, streamline: 0.55)
        case .airbrushing:
            return BrushDynamics(pressureSize: 0.2, pressureOpacity: 0.8, taper: 0.2)
        case .charcoals:
            return BrushDynamics(pressureSize: 0.3, pressureOpacity: 0.55, sizeJitter: 0.18,
                                 opacityJitter: 0.25, taper: 0.1, streamline: 0.08)
        case .water:
            return BrushDynamics(pressureSize: 0.4, pressureOpacity: 0.45, speedOpacity: 0.3, taper: 0.2)
        case .luminance:
            return BrushDynamics(pressureSize: 0.2, taper: 0.2)
        case .industrial:
            return BrushDynamics(pressureSize: 0, taper: 0, streamline: 0.3)
        default:
            return BrushDynamics()
        }
    }

    /// Brushes that differ from their category's defaults. Keyed by the
    /// persisted brush id.
    static let dynamicsOverrides: [String: BrushDynamics] = [
        "naturalCloud": BrushDynamics(sizeRange: 1...60, pressureSize: 0.4, pressureOpacity: 0.85,
                                      taper: 0, streamline: 0.18),
        // ── Inking: six distinct pens ────────────────────────────────────
        // Studio Pen: classic ink line, pressure swells, elegant tapers.
        "pen": BrushDynamics(sizeRange: 1...14, pressureSize: 0.7, taper: 0.45, streamline: 0.5),
        // Fountain Pen: angled nib (fountainPen ink) + moderate pressure.
        // Fountain Pen: the angled nib (fountainPen ink) shapes the line —
        // thick downstrokes, thin crossstrokes — with only light pressure.
        "fountain": BrushDynamics(sizeRange: 2...18, pressureSize: 0.2, taper: 0.15, streamline: 0.45),
        // Monoline: perfectly even width, blunt ends.
        "monoline": BrushDynamics(sizeRange: 1.5...14, pressureSize: 0, taper: 0, streamline: 0.4),
        // Technical Pen: hairline, near-constant, crisp ends.
        "technical": BrushDynamics(sizeRange: 0.5...4, pressureSize: 0.08, taper: 0, streamline: 0.6),
        // Gel Pen: bold, glossy and even with round ends.
        "gel": BrushDynamics(sizeRange: 2.5...18, pressureSize: 0.12, taper: 0.03, streamline: 0.35),
        // Brush Pen: dramatic hairline-to-bold, thins on fast strokes.
        "brushPen": BrushDynamics(sizeRange: 2...30, pressureSize: 0.95, speedSize: 0.55,
                                  taper: 0.7, streamline: 0.4),
        "dryInk": BrushDynamics(sizeRange: 2...20, pressureSize: 0.5, sizeJitter: 0.25,
                                opacityJitter: 0.3, taper: 0.2, streamline: 0.3),
        "thickLiner": BrushDynamics(sizeRange: 6...40, pressureSize: 0.3, taper: 0.15, streamline: 0.45),
        "mappingPen": BrushDynamics(sizeRange: 0.8...8, pressureSize: 0.75, taper: 0.4, streamline: 0.5),
        "dottedLiner": BrushDynamics(pressureSize: 0, taper: 0, streamline: 0.45),

        // ── Drawing ─────────────────────────────────────────────────────
        "ballpoint": BrushDynamics(sizeRange: 0.8...4, pressureSize: 0.05, pressureOpacity: 0.6,
                                   taper: 0, streamline: 0.2),
        "fineliner": BrushDynamics(sizeRange: 0.6...5, pressureSize: 0, taper: 0, streamline: 0.3),
        "gelRoller": BrushDynamics(sizeRange: 1.5...8, pressureSize: 0.1, taper: 0.03, streamline: 0.25),
        "feltTip": BrushDynamics(pressureSize: 0.05, pressureOpacity: 0.15, taper: 0, streamline: 0.2),
        "permanentMarker": BrushDynamics(pressureSize: 0, taper: 0, streamline: 0.2),
        "brushMarker": BrushDynamics(pressureSize: 0.8, speedSize: 0.3, taper: 0.4, streamline: 0.3),

        // ── Sketching ───────────────────────────────────────────────────
        // Graphite pencil (used by the 2H…6B grades): PencilKit's pencil ink
        // already fades with pressure and shows grain, so no extra opacity
        // response — that left every grade faint.
        "pencil": BrushDynamics(sizeRange: 0.8...16, pressureSize: 0.25, pressureOpacity: 0,
                                sizeJitter: 0.04, taper: 0.08, streamline: 0.08),
        "hardLead": BrushDynamics(pressureSize: 0.1, pressureOpacity: 0.5, taper: 0.05, streamline: 0.1),
        "softGraphite": BrushDynamics(pressureSize: 0.45, pressureOpacity: 0.35, sizeJitter: 0.12,
                                      taper: 0.15, streamline: 0.06),
        "construction": BrushDynamics(pressureSize: 0, taper: 0, streamline: 0.3),

        // ── Calligraphy ─────────────────────────────────────────────────
        "copperplate": BrushDynamics(pressureSize: 0.95, speedSize: 0.2, taper: 0.5, streamline: 0.6),
        "monoScript": BrushDynamics(pressureSize: 0, taper: 0.05, streamline: 0.6),

        // ── Luminance: light lines stay even ────────────────────────────
        "neon": BrushDynamics(pressureSize: 0, taper: 0.05, streamline: 0.4),
        "laser": BrushDynamics(pressureSize: 0, taper: 0, streamline: 0.5),
        "glossLine": BrushDynamics(pressureSize: 0.1, taper: 0.3, streamline: 0.4),

        // ── Touch-ups ───────────────────────────────────────────────────
        "marker": BrushDynamics(pressureSize: 0, pressureOpacity: 0.2, taper: 0, streamline: 0.2),
        "highlighter": BrushDynamics(pressureSize: 0, taper: 0, streamline: 0.4),
    ]
}

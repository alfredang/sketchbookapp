import SwiftUI
import PencilKit

enum ToolMode: String, CaseIterable, Identifiable {
    case draw, smudge, erase, fill, lasso, shape
    var id: String { rawValue }
    var title: String { self == .lasso ? "Select" : rawValue.capitalized }
    var systemImage: String {
        switch self {
        case .draw: return "paintbrush.pointed"
        case .smudge: return "hand.point.up.left"
        case .erase: return "eraser"
        case .fill: return "drop.fill"
        case .lasso: return "lasso"
        case .shape: return "square.on.circle"
        }
    }
}

@MainActor
final class EditorViewModel: ObservableObject {
    @Published var document: SketchDocument
    /// Default brush size (nominal slider value, 1...60).
    static let defaultBrushSize: CGFloat = 20

    @Published var brush: BrushType = .pen {
        didSet { if oldValue != brush { brushSettings = BrushSettingsStore.settings(for: brush) } }
    }
    /// The current brush's Brush Settings (size range, opacity, smoothing …).
    @Published var brushSettings: BrushSettings = BrushSettingsStore.settings(for: .pen)
    @Published var color: Color = .black { didSet { syncPendingShapeStyle() } }
    @Published var width: CGFloat = EditorViewModel.defaultBrushSize { didSet { syncPendingShapeStyle() } }
    @Published var eraseWidth: CGFloat = 24
    /// Erase with a brush (Procreate-style, 1.12). nil = the Standard eraser
    /// (PencilKit's vector eraser: strokes stay editable). Otherwise the
    /// eraser paints with this library brush (its shape, texture, dynamics
    /// and effects) and the stroke's alpha is cut out of the layer
    /// (`eraseWithStrokes`). Persisted by brush id.
    @Published var eraserBrush: BrushType? = EditorViewModel.savedEraserBrush {
        didSet {
            UserDefaults.standard.set(eraserBrush?.rawValue ?? "", forKey: "eraserBrush")
            if let b = eraserBrush { eraserBrushSettings = BrushSettingsStore.settings(for: b) }
        }
    }
    /// Brush Settings of `eraserBrush` (cached: read on every tool rebuild).
    @Published var eraserBrushSettings: BrushSettings =
        BrushSettingsStore.settings(for: EditorViewModel.savedEraserBrush ?? .pen)
    /// Brush eraser strength (the Standard eraser always erases fully).
    @Published var eraseOpacity: Double = 1
    static var savedEraserBrush: BrushType? {
        BrushType(rawValue: UserDefaults.standard.string(forKey: "eraserBrush") ?? "")
    }
    /// Smudge tool size + strength (persisted).
    @Published var smudgeSettings = SmudgeSettings.load() { didSet { smudgeSettings.save() } }
    /// A smudge session is showing the active layer: the editor hides the
    /// layer's own raster image and strokes meanwhile.
    @Published var smudgeHidesActive = false
    /// The last smudge result, so the next touch down skips the PNG decode.
    var smudgeBase: (layerID: UUID, data: Data, image: CGImage)?
    /// Brush opacity (left sidebar), multiplied into the ink colour's alpha.
    @Published var brushOpacity: Double = 1
    @Published var toolMode: ToolMode = .draw {
        didSet {
            // Leaving shape mode with a shape still being adjusted BAKES it in
            // instead of silently dropping it — e.g. drag out a circle, then
            // tap the fill tool: the circle must stay (and be fillable), not
            // disappear because its ✓ button was never tapped.
            if oldValue == .shape, toolMode != .shape, pendingShape != nil {
                commitPendingShape()
            }
            // Leaving the selection tool applies any pending transform.
            if oldValue == .lasso, toolMode != .lasso { commitSelection() }
            if toolMode != .draw { eyedropperArmed = false }
        }
    }
    // MARK: Vector shapes
    @Published var shapeKind: ShapeKind = .rectangle
    /// Outline width for vector shapes — independent of the brush size so
    /// shape borders default to a slim outline.
    @Published var shapeStrokeWidth: CGFloat = 6 { didSet { syncPendingShapeStyle() } }
    @Published var shapeFillEnabled: Bool = false { didSet { syncPendingShapeStyle() } }
    @Published var shapeFillColor: Color = Color(hex: "#4C6EF5") { didSet { syncPendingShapeStyle() } }
    @Published var shapeFillStyle: FillStyle = .solid { didSet { syncPendingShapeStyle() } }
    @Published var shapeEndColor: Color = .white { didSet { syncPendingShapeStyle() } }
    @Published var shapeGradientID: UUID? { didSet { syncPendingShapeStyle() } }
    @Published var shapeGradientHorizontal = false { didSet { syncPendingShapeStyle() } }
    @Published var shapeGradientReversed = false { didSet { syncPendingShapeStyle() } }
    // MARK: Fill tool
    /// Solid colour, or a linear / radial gradient (session only: a saved
    /// gradient style would surprise the next "tap to fill").
    @Published var fillStyle: FillStyle = .solid
    /// Second colour of the two-colour gradient (the first is `color`).
    @Published var fillEndColor: Color = Color(hex: "#FFFFFF")
    /// Gradient Library gradient used instead of the two colours (nil = two colours).
    @Published var fillGradientID: UUID?
    /// A shape being dragged out / adjusted via handles before it is baked in.
    @Published var pendingShape: PendingShape?

    /// Keep the live (pending) shape's style following the pickers, so toggling
    /// "Fill shape" or changing colours/width AFTER dragging the shape out
    /// updates it immediately instead of silently doing nothing.
    private func syncPendingShapeStyle() {
        guard pendingShape != nil else { return }
        pendingShape?.style = currentShapeStyle
    }
    @Published var isRulerActive = false
    @Published var symmetry: SymmetryMode = .off
    @Published var perspective: PerspectiveGuide = .off
    /// Palm rejection: when true, only Apple Pencil input draws (finger/palm ignored).
    /// Driven by the "Finger Drawing" setting (off → pencil-only → palm rejected).
    @Published var pencilOnly = true
    @Published var referenceOpacity: Double = 0.5
    @Published var lastSavedAt: Date?

    // MARK: 1.8 studio state
    /// Shape Snap on/off (hold at the end of a stroke to snap it).
    @Published var shapeSnapEnabled: Bool = UserDefaults.standard.object(forKey: "shapeSnap") as? Bool ?? true {
        didSet { UserDefaults.standard.set(shapeSnapEnabled, forKey: "shapeSnap") }
    }
    /// Short confirmation banner over the canvas ("Shape Snap: Circle" …).
    @Published var toast: String?
    private var toastTask: Task<Void, Never>?
    /// Live eyedropper sample (canvas point + colour) while the loupe shows.
    @Published var eyedropper: EyedropperState?
    /// Eyedropper armed from the sidebar: the next canvas touch samples.
    @Published var eyedropperArmed = false
    var colorSampler: ColorSampler?
    /// Recently used colours (hex), newest first.
    @Published var recentColors: [String] = UserDefaults.standard.stringArray(forKey: "recentColors") ?? []
    /// Active selection / transform session (Select tool + Transform menu).
    @Published var selection: SelectionSession?
    @Published var selectionShape: SelectionShape = .freehand
    @Published var transformMode: TransformMode = .freeform
    /// Text layer currently being moved on the canvas.
    @Published var movingTextLayerID: UUID?

    func showToast(_ message: String) {
        toast = message
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            guard !Task.isCancelled else { return }
            self?.toast = nil
        }
    }

    private var store: DocumentStore?

    // MARK: - Render caches (avoid re-rendering full-res images every view update,
    // which caused input latency when switching tools).
    private var templateCache: (TemplateKind, CGFloat, CGFloat, UIImage)?
    private var layerImageCache: [UUID: UIImage] = [:]
    /// Everything beneath the active layer (paper, template, lower layers),
    /// keyed by their content: the brush eraser's preview reveals it.
    var eraseBackdropCache: (key: Int, image: UIImage)?
    /// The backdrop fixed for one particle-eraser drag (stamp preview).
    var stampEraseBackdrop: UIImage?

    // MARK: - Unified undo/redo (document snapshots)
    // A single timeline covering ALL content changes — strokes, fills, filter
    // effects, clears, and page/layer edits — not just PencilKit strokes.
    @Published private var undoStack: [SketchDocument] = []
    @Published private var redoStack: [SketchDocument] = []
    private let maxUndoSteps = 30

    var canUndo: Bool { !undoStack.isEmpty || selection != nil }
    var canRedo: Bool { !redoStack.isEmpty }

    /// Record the current document state so the next mutation can be undone.
    /// Call BEFORE applying a change. Also drops the thumbnail caches touched
    /// by the impending change and schedules a debounced autosave.
    func snapshot() {
        undoStack.append(document)
        if undoStack.count > maxUndoSteps { undoStack.removeFirst() }
        redoStack.removeAll()
        if document.pages.indices.contains(document.currentPageIndex) {
            pageThumbCache.removeValue(forKey: document.pages[document.currentPageIndex].id)
        }
        if document.layers.indices.contains(activeIndex) {
            layerThumbCache.removeValue(forKey: document.layers[activeIndex].id)
        }
        scheduleAutosave()
    }

    func undo() {
        // An uncommitted selection transform is the most recent change:
        // undo discards it instead of stepping the document back.
        if selection != nil { cancelSelection(); return }
        guard let prev = undoStack.popLast() else { return }
        redoStack.append(document)
        let tutorial = document.tutorial   // progress is not an undo step
        document = prev
        document.tutorial = tutorial
        invalidateLayerImage(nil)
        pageThumbCache.removeAll()
        layerThumbCache.removeAll()
        scheduleAutosave()
        Haptics.select()
    }

    func redo() {
        guard selection == nil, let next = redoStack.popLast() else { return }
        undoStack.append(document)
        let tutorial = document.tutorial
        document = next
        document.tutorial = tutorial
        invalidateLayerImage(nil)
        pageThumbCache.removeAll()
        layerThumbCache.removeAll()
        scheduleAutosave()
        Haptics.select()
    }

    // MARK: - Autosave (debounced)

    /// Persist a few seconds after the last change so force-quitting or a
    /// crash never loses more than a moment of work.
    private var autosaveTask: Task<Void, Never>?

    func scheduleAutosave() {
        autosaveTask?.cancel()
        autosaveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled else { return }
            self?.save()
        }
    }

    func templateImage(size: CGSize) -> UIImage {
        if let c = templateCache, c.0 == document.template, c.1 == size.width, c.2 == size.height {
            return c.3
        }
        let img = TemplateRenderer.render(document.template, size: size, backgroundColor: .clear)
        templateCache = (document.template, size.width, size.height, img)
        return img
    }

    func inactiveLayerImage(_ layer: Layer, size: CGSize) -> UIImage {
        if let img = layerImageCache[layer.id] { return img }
        let img = layer.applyingEffects(to: LayerCompositor.renderLayer(layer, size: size))
        layerImageCache[layer.id] = img
        return img
    }

    func invalidateLayerImage(_ id: UUID?) {
        if let id { layerImageCache.removeValue(forKey: id) } else { layerImageCache.removeAll() }
    }

    init(document: SketchDocument) {
        self.document = document
        // Apply saved defaults (Settings).
        let defaults = UserDefaults.standard
        if let raw = defaults.string(forKey: SettingsKey.defaultBrush),
           let b = BrushType(rawValue: raw) {
            self.brush = b
        }
        // Finger drawing default: OFF on iPad (Pencil draws; fingers pan/zoom,
        // two-finger tap undoes — the notepad/GoodNotes model), ON on iPhone
        // (no Apple Pencil support, so fingers must draw). Toggle any time via
        // ••• → Finger Drawing or Settings.
        let fingerDefault = UIDevice.current.userInterfaceIdiom != .pad
        // bool(forKey:) (not `as? Bool`) so the "-fingerDrawing YES" launch
        // argument used by the UI tests coerces correctly.
        let fingerDrawing = defaults.object(forKey: SettingsKey.fingerDrawing) != nil
            ? defaults.bool(forKey: SettingsKey.fingerDrawing)
            : fingerDefault
        self.pencilOnly = !fingerDrawing
        if let e = defaults.object(forKey: SettingsKey.defaultEraseSize) as? Double, e > 0 {
            self.eraseWidth = CGFloat(e)
        }
        self.width = EditorViewModel.defaultBrushSize
        self.brushSettings = BrushSettingsStore.settings(for: brush)
        // If the default brush is the pencil, apply the saved grade.
        if brush == .pencil, let g = defaults.string(forKey: SettingsKey.defaultPencilGrade),
           let grade = PencilGrade(rawValue: g) {
            self.pencilGrade = grade
            self.width = grade.width
            self.color = grade.color
        }
        #if DEBUG
        startBrushSweepIfRequested()
        #endif
    }

    #if DEBUG
    /// DEBUG brush sweep (`BRUSH_SWEEP=1` with `STROKE_DIAG_DIR`): every ink
    /// brush in turn, moving on after each stroke settles, so a UI test can
    /// measure what every brush does on lift (`canvas.txt`, brush=<id>).
    private var sweepObserver: NSObjectProtocol?
    private func startBrushSweepIfRequested() {
        guard ProcessInfo.processInfo.environment["BRUSH_SWEEP"] != nil else { return }
        let list = BrushType.allCases.filter { !$0.isStamp }
        var index = 0
        selectBrush(list[0])
        CanvasProbe.label = list[0].rawValue
        sweepObserver = NotificationCenter.default.addObserver(
            forName: CanvasProbe.settledNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                index = min(index + 1, list.count - 1)
                if index % 18 == 0 { self?.addPageAfter() }
                self?.selectBrush(list[index])
                CanvasProbe.label = list[index].rawValue
            }
        }
    }
    #endif

    /// Inject the environment store after init (StateObject can't read environment in init).
    func attach(store: DocumentStore) {
        if self.store == nil { self.store = store }
    }

    // MARK: - Active layer

    var activeIndex: Int { document.activeLayerIndex }

    var activeDrawing: PKDrawing {
        get {
            guard document.layers.indices.contains(activeIndex) else { return PKDrawing() }
            return document.layers[activeIndex].drawing
        }
        set {
            guard document.layers.indices.contains(activeIndex) else { return }
            // Each committed stroke is one undo step.
            let old = document.layers[activeIndex].drawing
            // By content: the canvas holds a rebuilt copy after an undo / redo
            // (see `PKDrawing.detached`), which never compares `==`.
            guard !old.hasSameContent(as: newValue) else { return }
            // Strokes were only added (not edited/erased) when the existing ones are
            // unchanged. Compare stroke identity cheaply — `PKDrawing ==` on a rebuilt
            // drawing is not reliable.
            let appended = newValue.strokes.count > old.strokes.count
                && zip(old.strokes, newValue.strokes).allSatisfy { a, b in
                    a.path.creationDate == b.path.creationDate && a.path.count == b.path.count
                        && a.transform == b.transform && a.ink.color == b.ink.color
                }
            if appended && toolMode == .draw { noteColorUsed() }
            // Alpha Lock: new paint may only land on existing pixels.
            if appended, document.layers[activeIndex].isAlphaLocked == true {
                bakeAlphaLocked(Array(newValue.strokes.dropFirst(old.strokes.count)))
                return
            }
            snapshot()
            document.layers[activeIndex].drawing = newValue
            // Clipped layers above use this layer's image as their mask.
            invalidateLayerImage(document.layers[activeIndex].id)
        }
    }

    var activeLayerLocked: Bool {
        guard document.layers.indices.contains(activeIndex) else { return true }
        let layer = document.layers[activeIndex]
        return layer.isLocked || (layer.parentID != nil && !document.layers.renderedLayers[activeIndex].isVisible)
    }

    // MARK: - Tool

    /// The eraser paints with a library brush (see `eraserBrush`).
    var isBrushErasing: Bool { toolMode == .erase && eraserBrush != nil }

    /// The brush the active tool paints with: the eraser's brush while
    /// brush-erasing, else the drawing brush.
    var activeBrush: BrushType { isBrushErasing ? (eraserBrush ?? brush) : brush }
    var activeBrushSettings: BrushSettings { isBrushErasing ? eraserBrushSettings : brushSettings }
    /// Nominal brush size (1…60) of the active tool. The eraser slider runs
    /// 4…120 pt, so a brush eraser maps it onto the brush scale.
    var activeBrushSize: CGFloat {
        guard isBrushErasing else { return width }
        return min(max(eraseWidth / 2, BrushType.sizeRange.lowerBound), BrushType.sizeRange.upperBound)
    }
    /// Ink colour of the active tool. A brush eraser's stroke is only a
    /// mask (its alpha is cut out), so it paints black at eraser strength.
    var activeInkColor: UIColor {
        isBrushErasing ? UIColor.black.withAlphaComponent(CGFloat(eraseOpacity)) : inkColor
    }

    var drawsSolidColour: Bool { toolMode == .draw && brushSettings.solidColourEnabled }

    var brushDiameter: CGFloat {
        if drawsSolidColour { return brush.solidDiameter(width, settings: brushSettings) }
        if activeBrush.isStamp { return activeBrush.stampDiameter(activeBrushSize, settings: activeBrushSettings) }
        guard let tool = currentTool as? PKInkingTool else { return eraseWidth }
        let base = LiveStrokeBuilder.baseWidth(ink: tool.inkType, toolWidth: tool.width)
        return base * activeBrush.broadScale(activeBrushSize, settings: activeBrushSettings)
    }

    var currentTool: PKTool {
        switch toolMode {
        case .draw:
            if drawsSolidColour {
                // The live pipeline supplies the full diameter beyond the native tool range.
                return PKInkingTool(.monoline, color: inkColor, width: min(brushDiameter, 4))
            }
            return brush.tool(color: inkColor, width: width, settings: brushSettings)
        case .erase:
            if let b = eraserBrush, !b.isStamp {
                return b.tool(color: activeInkColor, width: activeBrushSize, settings: eraserBrushSettings)
            }
            return PKEraserTool(.bitmap, width: eraseWidth)
        case .fill, .shape, .lasso, .smudge:
            // Fill and shape use overlay gestures, not a PencilKit tool; the
            // canvas is locked in these modes, so keep a harmless pen.
            return brush.tool(color: UIColor(color), width: width)
        }
    }

    /// The current colour with the sidebar opacity applied.
    var inkColor: UIColor {
        let c = UIColor(color)
        if drawsSolidColour { return c.withAlphaComponent(1) }
        var a: CGFloat = 1
        c.getRed(nil, green: nil, blue: nil, alpha: &a)
        return c.withAlphaComponent(a * CGFloat(brushOpacity))
    }

    /// Post-processing for a stroke drawn without the live path (ruler, or
    /// a live commit that was missed). nil when the stroke is kept exactly as
    /// PencilKit drew it: plain brushes draw directly with Apple Pencil, like
    /// Procreate's one-engine strokes, so lifting the Pencil never changes
    /// them (1.11). The closure returns nil when it changed nothing.
    /// Effect brushes: Shape Snap (tool rested at the end) or StreamLine +
    /// brush dynamics, then the brush's effects, as one undo step.
    var strokeProcessor: (([PKStroke], Date) -> [PKStroke]?)? {
        guard toolMode == .draw || isBrushErasing, !isStampActive else { return nil }
        let solid = drawsSolidColour
        let solidWidth = solid ? brushDiameter : 0
        let solidInk = PKInk(.monoline, color: inkColor)
        let brush = activeBrush
        let effects = solid ? [] : brush.effects
        let settings = activeBrushSettings
        let dynamics = settings.dynamics(for: brush)
        let snapOn = shapeSnapEnabled
        let factor = brush.broadScale(activeBrushSize, settings: settings)
        if !solid && brush.drawsDirect && !snapOn && factor == 1 { return nil }
        return { [weak self] strokes, toolUp in
            var out: [PKStroke] = []
            var snapped: ShapeRecognizer.Kind?
            for original in strokes {
                let stroke = solid ? original.solidLine(ink: solidInk, diameter: solidWidth)
                    : (factor > 1 ? original.broadened(by: factor) : original)
                if snapOn,
                   StrokeProcessing.endHoldDuration(stroke, toolUp: toolUp) >= StrokeProcessing.snapHoldDuration,
                   let (shape, kind) = StrokeProcessing.snap(stroke) {
                    out.append(shape)
                    snapped = kind
                } else if effects.isEmpty || stroke.ink.keepsNativePoints {
                    // Drawn directly: keep PencilKit's stroke as it is (its
                    // own pressure, tilt and grain are the dynamics). Never
                    // rebuild pencil / crayon / watercolor points.
                    out.append(stroke)
                } else {
                    // StreamLine, then pressure / speed / jitter / taper.
                    let smoothed = StrokeProcessing.smooth(stroke, amount: settings.smoothing)
                    let processed = BrushDynamicsEngine.apply(smoothed, dynamics, taper: settings.taper)
                    #if DEBUG
                    StrokeDiagnostics.dump([("original", stroke), ("smoothed", smoothed), ("processed", processed)])
                    #endif
                    out.append(processed)
                }
            }
            if let kind = snapped {
                Task { @MainActor in
                    Haptics.select()
                    self?.showToast("Shape Snap: \(kind.title)")
                }
            }
            if !solid && snapped == nil && effects.isEmpty && factor == 1 { return nil }
            if !effects.isEmpty { out = StrokeEffects.apply(effects, to: out) }
            return out
        }
    }

    /// Live stroke rendering for the strokes the app draws itself: brush
    /// effects (glow, strands, sparkle trails …) and the Shape Snap preview.
    /// The pipeline runs on the raw touch samples every frame, so the line
    /// you see while drawing is the line you get on lift. Plain brushes draw
    /// directly with PencilKit (Apple Pencil pressure and tilt, nothing
    /// replaced on lift): nil, or with Shape Snap on a pipeline that only
    /// adds the snapped shape. nil for stamps and non-draw tools.
    var livePipeline: LiveStrokePipeline? {
        guard toolMode == .draw || isBrushErasing, !isStampActive,
              let tool = currentTool as? PKInkingTool else { return nil }
        let solid = drawsSolidColour
        let brush = activeBrush
        let effects = solid ? [] : brush.effects
        let settings = activeBrushSettings
        let dynamics = settings.dynamics(for: brush)
        let snapOn = shapeSnapEnabled
        let ink = PKInk(tool.inkType, color: tool.color)
        let native = ink.keepsNativePoints
        let factor = solid ? 1 : brush.broadScale(activeBrushSize, settings: settings)
        let direct = !solid && brush.drawsDirect && factor == 1
        let replacing = effects.contains(where: \.replacesLine)
        // A brush eraser always needs the overlay: its preview reveals what
        // lies beneath the stroke (PencilKit's own ink is hidden).
        let erasing = isBrushErasing
        if direct && !snapOn && !erasing { return nil }
        let base = solid ? brushDiameter : LiveStrokeBuilder.baseWidth(ink: tool.inkType, toolWidth: tool.width)
        /// The line PencilKit draws (and commits), rebuilt for the preview
        /// while erasing hides it. Textured inks get the rebuild compensation.
        func previewLine(_ raw: PKStroke, _ date: Date) -> [PKStroke] {
            guard erasing else { return [] }
            return [native ? PKStroke.rebuilt(ink: ink, points: Array(raw.path), creationDate: date) : raw]
        }

        // PencilKit's ink stays visible unless the app redraws the whole line.
        let hides = erasing || factor > 1 || (!direct && (!native || replacing))
        return LiveStrokePipeline(hidesInk: hides) { [weak self] samples, now, date, final in
            let sampled = LiveStrokeBuilder.stroke(from: samples, ink: ink, base: base, creationDate: date,
                                               feel: PenFeelStore.current)
            let raw = factor > 1 ? sampled.broadened(by: factor, respondToPressure: native || brush.drawsDirect) : sampled
            let seed = StrokeRandom.seed(for: samples.first?.location ?? .zero)
            return StrokeRandom.seeded(seed) {
                if snapOn, samples.count > 2,
                   LiveStrokeBuilder.holdDuration(samples, now: now) >= StrokeProcessing.snapHoldDuration,
                   let (shape, kind) = StrokeProcessing.snap(raw) {
                    if final {
                        Task { @MainActor in
                            Haptics.select()
                            self?.showToast("Shape Snap: \(kind.title)")
                        }
                    }
                    let out = effects.isEmpty ? [shape] : StrokeEffects.apply(effects, to: [shape])
                    return LiveStrokeOutput(strokes: out, replacesLine: true, snapped: kind)
                }
                if solid || (factor > 1 && (brush.drawsDirect || native)) {
                    let out = effects.isEmpty ? [raw] : StrokeEffects.apply(effects, to: [raw])
                    return LiveStrokeOutput(strokes: out, replacesLine: true, snapped: nil)
                }
                if direct {
                    // PencilKit draws the stroke; nothing to add or replace.
                    return LiveStrokeOutput(strokes: [], replacesLine: false, snapped: nil,
                                            preview: previewLine(raw, date))
                }
                if native {
                    // PencilKit draws the textured line itself; the overlay
                    // adds the effect's extras (or replaces the line).
                    let out = StrokeEffects.apply(effects, to: [raw])
                    if replacing { return LiveStrokeOutput(strokes: out, replacesLine: true, snapped: nil) }
                    let extras = out.filter { $0.ink.color != raw.ink.color || $0.path.count != raw.path.count }
                    return LiveStrokeOutput(strokes: extras, replacesLine: false, snapped: nil,
                                            preview: previewLine(raw, date))
                }
                let smoothed = StrokeProcessing.smooth(raw, amount: settings.smoothing)
                let processed = BrushDynamicsEngine.apply(smoothed, dynamics, taper: settings.taper,
                                                          absolutePressure: true)
                #if DEBUG
                if final { StrokeDiagnostics.dump([("raw", raw), ("smoothed", smoothed), ("processed", processed)]) }
                #endif
                let out = StrokeEffects.apply(effects, to: [processed])
                return LiveStrokeOutput(strokes: out, replacesLine: true, snapped: nil)
            }
        }
    }

    // MARK: - Vector shapes

    /// Style captured from the current stroke colour / shape outline width +
    /// shape fill choice.
    var currentShapeStyle: ShapeStyle {
        var style = ShapeStyle(strokeColor: color, strokeWidth: shapeStrokeWidth, fillColor: nil)
        guard shapeFillEnabled, shapeKind.canFill else { return style }
        if shapeFillStyle == .solid {
            style.fillColor = shapeFillColor
            return style
        }
        var stops: [ShapeGradient.Stop] = [.init(location: 0, color: shapeFillColor),
                                           .init(location: 1, color: shapeEndColor)]
        if let id = shapeGradientID, let preset = GradientLibrary.shared.all.first(where: { $0.id == id }) {
            stops = preset.sortedStops.map { .init(location: CGFloat($0.location), color: Color(uiColor: $0.color)) }
        }
        if shapeGradientReversed {
            stops = stops.reversed().map { .init(location: 1 - $0.location, color: $0.color) }
        }
        style.gradientFill = ShapeGradient(stops: stops, radial: shapeFillStyle == .radial,
                                           horizontal: shapeGradientHorizontal)
        return style
    }

    func selectShape(_ kind: ShapeKind) {
        shapeKind = kind
        toolMode = .shape
        pendingShape = nil
        Haptics.select()
    }

    /// Begin adjusting a shape dragged out to `rect` (canvas coordinates).
    func beginShape(rect: CGRect) {
        guard !activeLayerLocked else { return }
        pendingShape = PendingShape(kind: shapeKind, rect: rect, style: currentShapeStyle)
    }

    func cancelPendingShape() { pendingShape = nil }

    /// Bake the pending shape into the active layer as PKStrokes (fill + outline),
    /// going through `activeDrawing` so it is one undo step and behaves like ink.
    /// A `PlacedShape` record is kept alongside so the fill tool can later
    /// tap-to-fill the shape.
    func commitPendingShape() {
        guard let shape = pendingShape else { return }
        pendingShape = nil
        guard !activeLayerLocked else { return }
        let strokes = ShapeFactory.strokes(for: shape)
        guard !strokes.isEmpty else { return }
        if let gradient = shape.style.gradientFill {
            guard commitGradientShape(shape, gradient: gradient, outline: strokes) else {
                showToast("Could not fill the shape. Check its width and height.")
                return
            }
        } else {
            var drawing = activeDrawing
            drawing.strokes.append(contentsOf: strokes)
            activeDrawing = drawing   // snapshots + commits
        }
        let placed = PlacedShape(kind: shape.kind,
                                 rect: shape.normalizedRect,
                                 rotation: shape.rotation,
                                 flipH: shape.flipH,
                                 flipV: shape.flipV,
                                 strokeColorHex: UIColor(shape.style.strokeColor).hexString,
                                 strokeWidth: shape.style.strokeWidth)
        document.layers[activeIndex].placedShapes = (document.layers[activeIndex].placedShapes ?? []) + [placed]
        Haptics.select()
    }

    private func commitGradientShape(_ shape: PendingShape, gradient: ShapeGradient, outline: [PKStroke]) -> Bool {
        let size = document.canvasSize
        var layer = document.layers[activeIndex]
        let transform = ShapeFactory.transform(around: shape.center, angle: shape.rotation,
                                               flipH: shape.flipH, flipV: shape.flipV)
        let bounds = shape.normalizedRect.applying(transform)
        let locked = layer.isAlphaLocked == true
        let bake = locked || layer.drawing.strokes.contains { $0.renderBounds.intersects(bounds) }
        let base = bake ? LayerCompositor.renderLayer(layer, size: size) : layer.image
        guard var image = gradient.render(shape, canvas: size, over: locked ? nil : base) else { return false }
        var drawing = bake ? PKDrawing() : layer.drawing
        if locked, let base {
            guard let pixels = image.pngData() else { return false }
            let patch = Layer(name: "Shape", drawing: PKDrawing(strokes: outline), imageData: pixels)
            image = LayerCompositor.paintAlphaLocked(base: base, paint: LayerCompositor.renderLayer(patch, size: size), size: size)
        } else {
            drawing.strokes.append(contentsOf: outline)
        }
        guard let data = image.pngData() else { return false }
        snapshot()
        layer.drawing = drawing
        layer.imageData = data
        layer.imageModifiedAt = Date()
        document.layers[activeIndex] = layer
        invalidateLayerImage(layer.id)
        layerThumbCache.removeValue(forKey: layer.id)
        return true
    }

    // MARK: - Flip (active layer)

    func flipHorizontal() { flip(horizontal: true) }
    func flipVertical() { flip(horizontal: false) }

    private func flip(horizontal: Bool) {
        guard document.layers.indices.contains(activeIndex), !activeLayerLocked else { return }
        snapshot()
        let size = document.canvasSize
        let t = horizontal
            ? CGAffineTransform(translationX: size.width, y: 0).scaledBy(x: -1, y: 1)
            : CGAffineTransform(translationX: 0, y: size.height).scaledBy(x: 1, y: -1)

        var drawing = document.layers[activeIndex].drawing
        drawing.transform(using: t)
        document.layers[activeIndex].drawing = drawing

        if let img = document.layers[activeIndex].image {
            let flipped = UIGraphicsImageRenderer(size: size).image { ctx in
                ctx.cgContext.concatenate(t)
                img.draw(in: CGRect(origin: .zero, size: size))
            }
            document.layers[activeIndex].imageData = flipped.pngData()
        }
        // Keep the vector-shape records in sync so tap-to-fill still hits them.
        if var shapes = document.layers[activeIndex].placedShapes {
            for i in shapes.indices {
                if horizontal {
                    shapes[i].rect.origin.x = size.width - shapes[i].rect.maxX
                    shapes[i].flipH.toggle()
                } else {
                    shapes[i].rect.origin.y = size.height - shapes[i].rect.maxY
                    shapes[i].flipV.toggle()
                }
                shapes[i].rotation = -shapes[i].rotation
            }
            document.layers[activeIndex].placedShapes = shapes
        }
        invalidateLayerImage(document.layers[activeIndex].id)
        Haptics.select()
    }

    /// Currently selected graphite grade (when the pencil brush is in use).
    @Published var pencilGrade: PencilGrade?

    func selectBrush(_ b: BrushType) {
        brush = b
        // Keep the current size so it acts as a persistent global default
        // (starts at `defaultBrushSize`); switching brushes no longer resets it.
        pencilGrade = nil
        toolMode = .draw
        Haptics.select()
    }

    /// Select a graphite pencil grade — sets the pencil ink with grade darkness + width.
    func selectPencilGrade(_ grade: PencilGrade) {
        brush = .pencil
        width = grade.width
        color = grade.color
        pencilGrade = grade
        toolMode = .draw
        Haptics.select()
    }

    /// Apple Pencil double-tap / squeeze: toggle between the eraser and the
    /// drawing tool (returning to draw mode from any non-erase tool).
    func togglePencilEraser() {
        toolMode = (toolMode == .erase) ? .draw : .erase
        Haptics.select()
    }

    /// Pick the eraser's brush (nil = Standard vector eraser) and switch to
    /// the eraser.
    func selectEraserBrush(_ b: BrushType?) {
        eraserBrush = b
        toolMode = .erase
        Haptics.select()
    }

    /// Procreate's long-press on the eraser: erase with the current brush.
    func eraseWithCurrentBrush() {
        selectEraserBrush(brush)
        showToast("Erasing with \(brush.title)")
    }

    // MARK: - Finger drawing

    /// Whether finger (touch) input draws. When off, only Apple Pencil draws and
    /// fingers pan/zoom (palm rejection). Mirrors the Settings default.
    var fingerDrawingEnabled: Bool { !pencilOnly }

    func setFingerDrawing(_ on: Bool) {
        pencilOnly = !on
        UserDefaults.standard.set(on, forKey: SettingsKey.fingerDrawing)
        Haptics.select()
    }

    // MARK: - Pages

    var pageCount: Int { document.pages.count }
    var currentPage: Int { document.currentPageIndex }

    /// Add a new blank page after the current one and switch to it.
    func addPage() { addPageAfter() }

    /// Insert a blank page immediately before the current page and switch to it.
    func addPageBefore() {
        commitPendingShape()
        commitSelection()
        snapshot()
        flushActiveDrawing()
        let insertAt = document.currentPageIndex
        document.pages.insert(Page(), at: insertAt)
        document.currentPageIndex = insertAt
        Haptics.select()
    }

    /// Insert a blank page immediately after the current page and switch to it.
    func addPageAfter() {
        commitPendingShape()
        commitSelection()
        snapshot()
        flushActiveDrawing()
        let insertAt = document.currentPageIndex + 1
        document.pages.insert(Page(), at: insertAt)
        document.currentPageIndex = insertAt
        Haptics.select()
    }

    func goToPage(_ index: Int) {
        guard document.pages.indices.contains(index), index != document.currentPageIndex else { return }
        commitPendingShape()
        commitSelection()
        flushActiveDrawing()
        document.currentPageIndex = index
        Haptics.select()
    }

    /// Next page, or create one when swiping past the last page.
    func nextPageOrCreate() {
        if document.currentPageIndex < document.pages.count - 1 {
            goToPage(document.currentPageIndex + 1)
        } else {
            addPage()
        }
    }

    func previousPage() {
        guard document.currentPageIndex > 0 else { return }
        goToPage(document.currentPageIndex - 1)
    }

    /// Previous page, or — when already on the first page — create a new page
    /// before it (notepad-style: a firm pull past the top edge always lands on
    /// a page, prepending a blank one at the start when there is none).
    func previousPageOrCreate() {
        if document.currentPageIndex > 0 {
            goToPage(document.currentPageIndex - 1)
        } else {
            addPageBefore()
        }
    }

    func deleteCurrentPage() {
        guard document.pages.count > 1 else { clearCurrentPage(); return }
        snapshot()
        document.pages.remove(at: document.currentPageIndex)
        document.currentPageIndex = min(document.currentPageIndex, document.pages.count - 1)
        invalidateLayerImage(nil)
        Haptics.select()
    }

    /// Remove every page and start over with a single blank page.
    func deleteAllPages() {
        snapshot()
        document.pages = [Page()]
        document.currentPageIndex = 0
        invalidateLayerImage(nil)
        Haptics.select()
    }

    /// Wipe the current page's content back to one blank layer (keeps the page).
    func clearCurrentPage() {
        snapshot()
        document.pages[document.currentPageIndex] = Page()
        invalidateLayerImage(nil)
        Haptics.select()
    }

    /// Wipe every page's content but keep the page count.
    func clearAllPages() {
        snapshot()
        for i in document.pages.indices { document.pages[i] = Page() }
        invalidateLayerImage(nil)
        Haptics.select()
    }

    // MARK: - Pages sidebar (thumbnails, reorder, delete)

    var pageThumbCache: [UUID: UIImage] = [:]
    var layerThumbCache: [UUID: UIImage] = [:]

    /// Thumbnail for the pages sidebar. Cached per page (current page included —
    /// its entry is dropped on every undoable change, see `snapshot`), so the
    /// sidebar never re-renders a full page composite per view update.
    func pageThumbnail(_ index: Int) -> UIImage {
        guard document.pages.indices.contains(index) else { return UIImage() }
        let page = document.pages[index]
        if let cached = pageThumbCache[page.id] { return cached }
        let img = LayerCompositor.renderPage(page, canvasSize: document.canvasSize,
                                             backgroundHex: document.backgroundHex)
        pageThumbCache[page.id] = img
        return img
    }

    /// Small preview of one layer for the layers panel (Procreate-style).
    /// Cached per layer; the active layer's entry is dropped on each change.
    func layerThumbnail(_ index: Int) -> UIImage {
        guard document.layers.indices.contains(index) else { return UIImage() }
        let layer = document.layers[index]
        if let cached = layerThumbCache[layer.id] { return cached }
        let img = LayerCompositor.renderLayerThumb(layer, canvasSize: document.canvasSize,
                                                   backgroundHex: document.backgroundHex)
        layerThumbCache[layer.id] = img
        return img
    }

    /// True while a drag-reorder is in flight (one undo snapshot per drag).
    private var pageReorderSnapshotted = false

    func endPageReorder() { pageReorderSnapshotted = false }

    /// Reorder pages during a drag. Snapshots lazily on the FIRST move of a
    /// drag — snapshotting at drag-lift re-renders the sidebar and cancels the
    /// drag session.
    func movePage(fromIndex: Int, toIndex: Int) {
        guard document.pages.indices.contains(fromIndex),
              toIndex >= 0, toIndex < document.pages.count, fromIndex != toIndex else { return }
        if !pageReorderSnapshotted {
            snapshot()
            pageReorderSnapshotted = true
        }
        let currentId = document.pages[document.currentPageIndex].id
        let page = document.pages.remove(at: fromIndex)
        document.pages.insert(page, at: toIndex)
        if let idx = document.pages.firstIndex(where: { $0.id == currentId }) {
            document.currentPageIndex = idx
        }
        invalidateLayerImage(nil)
    }

    /// Delete a specific page (undoable). The last remaining page is cleared
    /// instead of removed.
    func deletePage(at index: Int) {
        guard document.pages.indices.contains(index) else { return }
        guard document.pages.count > 1 else { clearCurrentPage(); return }
        snapshot()
        pageThumbCache.removeValue(forKey: document.pages[index].id)
        document.pages.remove(at: index)
        if document.currentPageIndex >= document.pages.count {
            document.currentPageIndex = document.pages.count - 1
        } else if index < document.currentPageIndex {
            document.currentPageIndex -= 1
        }
        invalidateLayerImage(nil)
        Haptics.select()
    }

    /// Next page without auto-creating (used by the swipe gesture).
    func nextPage() {
        guard document.currentPageIndex < document.pages.count - 1 else { return }
        goToPage(document.currentPageIndex + 1)
    }

    /// Ensure the latest PencilKit strokes are committed to the model before a
    /// page switch (the canvas pushes changes asynchronously).
    private func flushActiveDrawing() {
        guard document.layers.indices.contains(activeIndex) else { return }
        invalidateLayerImage(document.layers[activeIndex].id)
    }

    // MARK: - Layers

    /// Whether the page can take another layer (the sketch's Maximum Layers).
    var canAddLayer: Bool { document.layers.count < document.layerLimit }

    /// False, with a toast, when the page is at its layer limit.
    func ensureLayerRoom() -> Bool {
        guard !canAddLayer else { return true }
        showToast("Layer limit reached (\(document.layerLimit)). Merge or delete a layer first.")
        Haptics.warning()
        return false
    }

    func addLayer() {
        guard ensureLayerRoom() else { return }
        snapshot()
        let layer = Layer(name: "Layer \(document.layers.count + 1)")
        document.layers.append(layer)
        document.activeLayerIndex = document.layers.count - 1
    }

    func addSublayer(to index: Int) {
        guard document.layers.indices.contains(index), ensureLayerRoom() else { return }
        commitPendingShape()
        commitSelection()
        let parent = document.layers[index]
        guard !parent.isReference, document.layers.renderedLayers[index].isVisible else {
            showToast("Choose a visible drawing layer")
            return
        }
        let slot = document.layers.subtree(at: index).upperBound
        var number = document.layers.filter { $0.parentID == parent.id }.count + 1
        while document.layers.contains(where: { $0.parentID == parent.id && $0.name == "Sublayer \(number)" }) {
            number += 1
        }
        var child = Layer(name: "Sublayer \(number)", groupName: parent.groupName)
        child.parentID = parent.id
        snapshot()
        invalidateLayerImage(document.layers[activeIndex].id)
        document.layers.insert(child, at: slot)
        document.activeLayerIndex = slot
        Haptics.select()
    }

    func detachSublayer(at index: Int) {
        guard document.layers.indices.contains(index), document.layers[index].parentID != nil else { return }
        commitPendingShape()
        commitSelection()
        var layers = document.layers
        let selected = layers[activeIndex].id
        let block = layers.subtree(at: index)
        var root = index
        while let parent = layers[root].parentID,
              let p = layers[..<root].lastIndex(where: { $0.id == parent }) { root = p }
        let destination = layers.subtree(at: root).upperBound
        snapshot()
        layers[index].parentID = nil
        layers.move(fromOffsets: IndexSet(integersIn: block), toOffset: destination)
        document.layers = layers
        document.activeLayerIndex = layers.firstIndex(where: { $0.id == selected }) ?? index
        invalidateLayerImage(nil)
    }

    func duplicateActiveLayer() { duplicateLayer(at: activeIndex) }

    /// Copy a layer (strokes, raster, text, flags) directly above itself and
    /// select the copy. One undo step.
    func duplicateLayer(at index: Int) {
        guard document.layers.indices.contains(index), ensureLayerRoom() else { return }
        commitSelection()
        snapshot()
        var copy = document.layers[index]
        copy.id = UUID()
        copy.name += " copy"
        let slot = document.layers.subtree(at: index).upperBound
        document.layers.insert(copy, at: slot)
        document.activeLayerIndex = slot
        Haptics.select()
    }

    /// Alpha Lock: paint only where the layer already has pixels.
    func toggleAlphaLock(_ index: Int) {
        guard document.layers.indices.contains(index) else { return }
        snapshot()
        document.layers[index].isAlphaLocked = !(document.layers[index].isAlphaLocked ?? false)
        Haptics.select()
    }

    /// Fill Reference: the fill tool uses this layer's lines as boundaries.
    func toggleFillReference(_ index: Int) {
        guard document.layers.indices.contains(index) else { return }
        snapshot()
        document.layers[index].isFillReference = !(document.layers[index].isFillReference ?? false)
        Haptics.select()
    }

    func deleteLayer(at index: Int) {
        guard document.layers.count > 1, document.layers.indices.contains(index) else { return }
        snapshot()
        let selected = document.layers[activeIndex].id
        document.layers.removePromotingChildren(at: index)
        document.activeLayerIndex = document.layers.firstIndex(where: { $0.id == selected })
            ?? min(index, document.layers.count - 1)
        invalidateLayerImage(nil)
    }

    func moveLayer(from source: IndexSet, to destination: Int) {
        guard let first = source.first, document.layers.indices.contains(first) else { return }
        commitPendingShape()
        commitSelection()
        let layers = document.layers
        let id = layers[activeIndex].id
        let parent = layers[first].parentID
        let siblings = layers.indices.filter { layers[$0].parentID == parent }
        var moving = IndexSet()
        for i in source where siblings.contains(i) {
            moving.insert(integersIn: layers.subtree(at: i))
        }
        // Snap a drop inside another family to its nearest sibling boundary.
        let end = layers.subtree(at: siblings.last ?? first).upperBound
        let boundaries = siblings + [end]
        let target = destination > first
            ? (boundaries.first { $0 >= destination } ?? end)
            : (boundaries.last { $0 <= destination } ?? siblings.first ?? first)
        var reordered = layers
        reordered.move(fromOffsets: moving, toOffset: target)
        guard reordered.map(\.id) != layers.map(\.id) else { return }
        snapshot()
        document.layers = reordered
        if let i = document.layers.firstIndex(where: { $0.id == id }) { document.activeLayerIndex = i }
        invalidateLayerImage(nil)
    }

    func setActiveLayer(_ index: Int) {
        guard document.layers.indices.contains(index) else { return }
        if index != activeIndex { commitSelection() }
        // The layer we're leaving may have changed — drop its cached image so it
        // re-renders correctly as an inactive layer.
        if document.layers.indices.contains(activeIndex) {
            invalidateLayerImage(document.layers[activeIndex].id)
        }
        document.activeLayerIndex = index
        invalidateLayerImage(document.layers[index].id)
    }

    func renameLayer(at index: Int, to name: String) {
        guard document.layers.indices.contains(index) else { return }
        document.layers[index].name = name
    }

    func setLayerOpacity(_ index: Int, _ value: Double, snapshotFirst: Bool = false) {
        guard document.layers.indices.contains(index) else { return }
        if snapshotFirst { snapshot() }
        document.layers[index].opacity = value
        layerThumbCache.removeValue(forKey: document.layers[index].id)
    }

    func setBlendMode(_ index: Int, _ mode: LayerBlendMode) {
        guard document.layers.indices.contains(index) else { return }
        snapshot()
        document.layers[index].blendMode = mode
        Haptics.select()
    }

    /// Clipping mask: the layer only shows where the layer below has paint.
    func toggleClipping(_ index: Int) {
        guard document.layers.indices.contains(index), index > 0 else { return }
        snapshot()
        document.layers[index].isClipped = !(document.layers[index].isClipped ?? false)
        Haptics.select()
    }

    /// Nearest non-clipped layer below `index` (the clipping base).
    func clipBaseIndex(for index: Int) -> Int? {
        guard document.layers.indices.contains(index),
              document.layers[index].isClipped == true else { return nil }
        var i = index - 1
        while i >= 0 {
            if document.layers[i].isClipped != true { return i }
            i -= 1
        }
        return nil
    }

    /// Erase everything on one layer (undoable).
    func clearLayer(_ index: Int) {
        guard document.layers.indices.contains(index), !document.layers[index].isLocked else { return }
        snapshot()
        document.layers[index].drawing = PKDrawing()
        document.layers[index].effects = nil
        document.layers[index].imageData = nil
        document.layers[index].placedShapes = nil
        invalidateLayerImage(document.layers[index].id)
        layerThumbCache.removeValue(forKey: document.layers[index].id)
        Haptics.select()
    }

    /// Merge a layer into the one below it, honouring opacity, blend mode
    /// and clipping. The result is raster (like Adjustments).
    func mergeDown(_ index: Int) {
        guard index > 0, document.layers.indices.contains(index),
              !document.layers[index - 1].isLocked else { return }
        snapshot()
        let size = document.canvasSize
        let merged = LayerCompositor.merge(upper: document.layers[index],
                                           lower: document.layers[index - 1],
                                           size: size)
        document.layers[index - 1].effects = nil
        document.layers[index - 1].imageData = merged.pngData()
        document.layers[index - 1].drawing = PKDrawing()
        document.layers.removePromotingChildren(at: index)
        document.activeLayerIndex = index - 1
        invalidateLayerImage(nil)
        layerThumbCache.removeAll()
        Haptics.select()
    }

    /// Distinct group names currently in use.
    var groupNames: [String] {
        var seen = [String]()
        for l in document.layers { if let g = l.groupName, !seen.contains(g) { seen.append(g) } }
        return seen
    }

    func setGroup(at index: Int, to name: String?) {
        guard document.layers.indices.contains(index) else { return }
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines)
        document.layers[index].groupName = (trimmed?.isEmpty ?? true) ? nil : trimmed
    }

    /// Toggle visibility for every layer in a group at once.
    func toggleGroupVisibility(_ group: String) {
        let anyVisible = document.layers.contains { $0.groupName == group && $0.isVisible }
        for i in document.layers.indices where document.layers[i].groupName == group {
            document.layers[i].isVisible = !anyVisible
        }
    }

    // MARK: - Color fill

    /// Fill from a tap, in canvas pixel coordinates. If the tap lands inside a
    /// vector shape on the active layer, the shape takes a crisp vector fill in
    /// the current colour (tap again with a new colour to replace it); anywhere
    /// else falls back to the raster flood fill. Both are single undo steps.
    ///
    /// With a gradient fill style the area takes a gradient: across the area's
    /// bounding box on a tap, or along the drag (`dragTo`) when the user drags.
    func performFill(at point: CGPoint, dragTo: CGPoint? = nil) {
        guard document.layers.indices.contains(activeIndex),
              !document.layers[activeIndex].isLocked else { return }
        if fillStyle != .solid { performGradientFill(at: point, dragTo: dragTo); return }
        if let placed = (document.layers[activeIndex].placedShapes ?? [])
            .last(where: { ShapeFactory.hitTest($0, point: point) }) {
            let strokes = ShapeFactory.refillStrokes(for: placed, fillColor: UIColor(color))
            guard !strokes.isEmpty else { return }
            var drawing = activeDrawing
            drawing.strokes.append(contentsOf: strokes)
            activeDrawing = drawing   // snapshots + commits (one undo step)
            Haptics.select()
            return
        }
        // Boundaries come from the ARTWORK only (no background/template):
        // otherwise ruled/grid template lines fence the flood fill into thin
        // bands and fills look broken on any non-blank paper.
        // A Fill Reference layer supplies the boundaries on its own (lines on
        // one layer, colour on another).
        let refs = document.layers.renderedLayers.filter { $0.isFillReference == true && $0.isVisible }
        let base = refs.isEmpty
            ? LayerCompositor.composite(document, includeReference: false,
                                        includeBackground: false, scale: 1)
            : LayerCompositor.renderLayers(refs, size: document.canvasSize)
        guard let patch = FloodFill.fill(in: base, at: point, with: UIColor(color)) else { return }
        snapshot()
        noteColorUsed()
        let size = document.canvasSize
        let layer = document.layers[activeIndex]
        let merged: UIImage
        if layer.isAlphaLocked == true {
            // Alpha Lock: the patch only lands on existing pixels.
            merged = LayerCompositor.paintAlphaLocked(base: LayerCompositor.renderLayer(layer, size: size),
                                                      paint: patch, size: size)
            document.layers[activeIndex].drawing = PKDrawing()
        } else {
            // Composite the filled patch onto the active layer's raster image.
            let format = UIGraphicsImageRendererFormat.default()
            format.scale = 1
            format.opaque = false
            merged = UIGraphicsImageRenderer(size: size, format: format).image { _ in
                let rect = CGRect(origin: .zero, size: size)
                layer.image?.draw(in: rect)
                patch.draw(in: rect)
            }
        }
        document.layers[activeIndex].imageData = merged.pngData()
        document.layers[activeIndex].imageModifiedAt = Date()
        invalidateLayerImage(document.layers[activeIndex].id)
        layerThumbCache.removeValue(forKey: document.layers[activeIndex].id)
    }

    // MARK: - Insert image content (Procreate-style "Add")

    /// Insert an image (from Photos or Files) as a NEW content layer, scaled to
    /// fit within the canvas and centred. Unlike a tracing reference it is part
    /// of the artwork and included in exports. One undo step.
    func insertImage(_ image: UIImage) {
        guard image.size.width > 0, image.size.height > 0, ensureLayerRoom() else { return }
        snapshot()
        let size = document.canvasSize
        let ratio = min(size.width * 0.85 / image.size.width,
                        size.height * 0.85 / image.size.height, 1)
        let target = CGSize(width: image.size.width * ratio, height: image.size.height * ratio)
        let origin = CGPoint(x: (size.width - target.width) / 2,
                             y: (size.height - target.height) / 2)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = false
        let composed = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: origin, size: target))
        }
        var layer = Layer(name: "Image \((document.layers.filter { $0.image != nil }.count) + 1)",
                          imageData: composed.pngData())
        layer.imageModifiedAt = Date()
        document.layers.append(layer)
        document.activeLayerIndex = document.layers.count - 1
        Haptics.select()
    }

    // MARK: - Particle (stamp) brushes — Stardust, stars, hearts, spray …

    /// Particles sprinkled during the current drag, previewed by the overlay.
    @Published var particles: [StampParticle] = []
    private var lastSprinklePoint: CGPoint?

    /// A particle brush is active: drawing with it, or erasing with it.
    var isStampActive: Bool { !drawsSolidColour && activeBrush.isStamp && (toolMode == .draw || isBrushErasing) }

    /// Scatter particles along the drag. `point` is in canvas coordinates;
    /// `displayScale` converts the nominal brush size to canvas pixels so the
    /// sprinkle matches the on-screen brush size.
    func sprinkle(at point: CGPoint, displayScale: CGFloat) {
        let settings = activeBrushSettings
        guard let style = activeBrush.stampStyle(settings), !activeLayerLocked,
              particles.count < StampEngine.maxParticlesPerStroke else { return }
        // Particle eraser: the preview reveals the layers beneath.
        if isBrushErasing, lastSprinklePoint == nil { stampEraseBackdrop = eraseBackdrop() }
        let brushSize = brushDiameter / max(displayScale, 0.0001)
        let new = StampEngine.scatter(style, from: lastSprinklePoint, to: point,
                                      brushSize: brushSize,
                                      color: activeInkColor.multiplyingAlpha(activeBrush.inkOpacity(settings)))
        guard !new.isEmpty || lastSprinklePoint == nil else { return }
        lastSprinklePoint = point
        particles.append(contentsOf: StampEngine.prepared(new, pixelScale: displayScale * UIScreen.main.scale))
    }

    /// Bake the sprinkled particles into the active layer as one undo step.
    func endSprinkle() {
        defer { particles = []; lastSprinklePoint = nil; stampEraseBackdrop = nil }
        guard !activeLayerLocked, !particles.isEmpty else { return }
        // Exactly the strokes the preview showed.
        var strokes = particles.flatMap(\.strokes)
        if symmetry != .off {
            strokes += SymmetryEngine.mirror(strokes: strokes, mode: symmetry,
                                             canvasSize: document.canvasSize)
        }
        guard !strokes.isEmpty else { return }
        if isBrushErasing { eraseWithStrokes(strokes); return }
        var drawing = activeDrawing
        drawing.strokes.append(contentsOf: strokes)
        activeDrawing = drawing   // snapshots + commits
        Haptics.select()
    }

    // MARK: - Adjustments (apply to active layer, undoable)

    func applyAdjustment(_ adjustment: SketchAdjustment, params: [String: Double],
                         gradient: SketchGradient? = nil) {
        guard document.layers.indices.contains(activeIndex),
              !document.layers[activeIndex].isLocked else { return }
        snapshot()
        let size = document.canvasSize
        let rendered = LayerCompositor.renderLayer(document.layers[activeIndex], size: size, scale: 1)
        let adjusted = AdjustmentEngine.apply(adjustment, to: rendered, params: params, gradient: gradient)
        document.layers[activeIndex].imageData = adjusted.pngData()
        document.layers[activeIndex].drawing = PKDrawing() // baked into the image
        invalidateLayerImage(document.layers[activeIndex].id)
        Haptics.select()
    }

    /// Small composite of the active layer used for the adjustments live preview.
    func adjustmentPreviewBase(maxDimension: CGFloat = 480) -> UIImage {
        let size = document.canvasSize
        let ratio = min(maxDimension / size.width, maxDimension / size.height, 1)
        let target = CGSize(width: max(size.width * ratio, 1), height: max(size.height * ratio, 1))
        guard document.layers.indices.contains(activeIndex) else {
            return UIGraphicsImageRenderer(size: target).image { _ in }
        }
        let layer = document.layers[activeIndex]
        let full = LayerCompositor.renderLayer(layer, size: size, scale: 1)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            full.draw(in: CGRect(origin: .zero, size: target))
        }
    }

    // MARK: - Reference image (upload + overlay for tracing)

    func importReference(_ image: UIImage) {
        guard ensureLayerRoom() else { return }
        snapshot()
        let layer = Layer(name: "Reference",
                          opacity: referenceOpacity,
                          imageData: image.pngData(),
                          isReference: true)
        document.layers.append(layer)
        // Keep the active (drawing) layer selected so the user traces over it.
    }

    var referenceLayerIndex: Int? { document.layers.firstIndex { $0.isReference } }

    func updateReferenceOpacity(_ value: Double) {
        referenceOpacity = value
        if let i = referenceLayerIndex { document.layers[i].opacity = value }
    }

    // MARK: - Filters (apply to active layer)

    var activeEffects: [SketchFilter] {
        guard document.layers.indices.contains(activeIndex) else { return [] }
        return document.layers[activeIndex].effects ?? []
    }

    func applyFilter(_ filter: SketchFilter) {
        guard document.layers.indices.contains(activeIndex), !activeLayerLocked,
              !document.layers[activeIndex].isReference else { return }
        commitPendingShape()
        commitSelection()
        if SketchFilter.distort.contains(filter) {
            let raw = LayerCompositor.renderLayer(document.layers[activeIndex], size: document.canvasSize)
            guard let data = FilterEngine.apply(filter, to: raw).pngData() else { return }
            snapshot()
            document.layers[activeIndex].imageData = data
            document.layers[activeIndex].drawing = PKDrawing()
        } else {
            var stack = activeEffects
            if filter == .none { stack.removeAll() }
            else if let i = stack.firstIndex(of: filter) { stack.remove(at: i) }
            else { stack.append(filter) }
            guard stack != activeEffects else { return }
            snapshot()
            document.layers[activeIndex].effects = stack.isEmpty ? nil : stack
        }
        invalidateLayerImage(document.layers[activeIndex].id)
    }

    // MARK: - Templates / background

    func setTemplate(_ template: TemplateKind) {
        snapshot()
        document.template = template
        templateCache = nil
    }

    // MARK: - Persistence

    func save() {
        document.thumbnailData = LayerCompositor.thumbnail(document).pngData()
        guard let store else { return }
        let saved = store.save(document)
        document = saved
        lastSavedAt = saved.modifiedAt
    }

    /// Flattened export used by AR / share (excludes tracing references).
    func exportedImage() -> UIImage {
        LayerCompositor.composite(document, includeReference: false, includeBackground: true, scale: 2)
    }
}

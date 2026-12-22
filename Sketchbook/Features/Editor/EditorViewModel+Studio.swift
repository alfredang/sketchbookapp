import PencilKit
import CoreText
import SwiftUI

/// 1.8 studio features on the editor model: Alpha Lock baking, recent
/// colours, eyedropper, Colour Drop, Brush Settings and text layers.
extension EditorViewModel {

    // MARK: - Alpha Lock

    /// Paint `added` onto the active layer only where it already has pixels.
    /// PencilKit strokes cannot be clipped as vectors, so the layer is baked:
    /// its current pixels (raster + strokes) and the new paint are composited
    /// source-atop into the layer image, and the vector strokes are cleared.
    /// One undo step.
    func bakeAlphaLocked(_ added: [PKStroke]) {
        guard document.layers.indices.contains(activeIndex) else { return }
        snapshot()
        let size = document.canvasSize
        let layer = document.layers[activeIndex]
        let base = LayerCompositor.renderLayer(layer, size: size, scale: 1)
        let paint = LayerCompositor.renderStrokes(added, size: size, scale: 1)
        let result = LayerCompositor.paintAlphaLocked(base: base, paint: paint, size: size)
        document.layers[activeIndex].imageData = result.pngData()
        document.layers[activeIndex].drawing = PKDrawing()
        document.layers[activeIndex].imageModifiedAt = Date()
        document.layers[activeIndex].placedShapes = nil
        invalidateLayerImage(document.layers[activeIndex].id)
        layerThumbCache.removeValue(forKey: document.layers[activeIndex].id)
    }

    // MARK: - Recent colours

    func clearColourHistory() {
        recentColors = []
        UserDefaults.standard.removeObject(forKey: "recentColors")
    }

    /// Remember the current colour as recently used (newest first, max 12).
    func noteColorUsed() {
        let hex = (document.colourProfile == .displayP3 ? "P3:" : "") + document.colourProfile.hex(UIColor(color))
        var list = recentColors.filter { $0 != hex }
        list.insert(hex, at: 0)
        if list.count > 12 { list.removeLast(list.count - 12) }
        guard list != recentColors else { return }
        recentColors = list
        UserDefaults.standard.set(list, forKey: "recentColors")
    }

    // MARK: - Eyedropper

    func toggleEyedropper() {
        if eyedropperArmed { eyedropperEnd(commit: false) } else { armEyedropper() }
    }

    func armEyedropper() {
        eyedropperArmed = true
        showToast("Touch the canvas to pick a colour")
        Haptics.select()
    }

    /// Start sampling: snapshot the composited artwork (paper included) once.
    func eyedropperBegin(at point: CGPoint) {
        let snapshotImage = LayerCompositor.composite(document, includeReference: false,
                                                      includeBackground: true, scale: 1, isolatedIndex: isolateActiveLayer ? activeIndex : nil)
        colorSampler = ColorSampler(image: snapshotImage, canvasSize: document.canvasSize, profile: document.colourProfile)
        eyedropperMove(to: point)
    }

    func eyedropperMove(to point: CGPoint) {
        guard let sampler = colorSampler else { return }
        let size = document.canvasSize
        let clamped = CGPoint(x: min(max(point.x, 0), size.width - 1), y: min(max(point.y, 0), size.height - 1))
        guard let c = sampler.color(at: clamped) else { return }
        eyedropper = EyedropperState(point: clamped, color: c, previous: eyedropper?.previous ?? UIColor(color))
    }

    /// Release: set the sampled colour as the current colour.
    func eyedropperEnd(commit: Bool = true) {
        if commit, let c = eyedropper?.color {
            color = Color(uiColor: c)
            noteColorUsed()
            Haptics.select()
        }
        eyedropper = nil
        colorSampler = nil
        eyedropperArmed = false
    }

    // MARK: - Colour Drop

    /// Colour dragged from the colour button and released over the canvas:
    /// flood fill (or vector-shape fill) at `point` with the current colour.
    func colorDrop(at point: CGPoint) {
        let size = document.canvasSize
        guard point.x >= 0, point.y >= 0, point.x < size.width, point.y < size.height else { return }
        commitSelection()
        if continueFilling && fillStyle == .solid { toolMode = .fill }
        performFill(at: point)
        Haptics.select()
    }

    // MARK: - Brush Settings

    func updateBrushSettings(_ settings: BrushSettings, for brush: BrushType) {
        BrushSettingsStore.save(settings, for: brush)
        if brush == self.brush { brushSettings = settings }
        if brush == eraserBrush { eraserBrushSettings = settings }
    }

    func resetBrushSettings(for brush: BrushType) {
        BrushSettingsStore.reset(brush)
        if brush == self.brush { brushSettings = BrushSettingsStore.settings(for: brush) }
        if brush == eraserBrush { eraserBrushSettings = BrushSettingsStore.settings(for: brush) }
    }

    // MARK: - Text layers

    /// Add a text layer above the active layer (one undo step).
    func addTextLayer(_ info: TextLayerInfo) {
        guard ensureLayerRoom() else { return }
        commitSelection()
        snapshot()
        let image = TextRenderer.render(info, canvasSize: document.canvasSize)
        let title = info.string.split(separator: "\n").first.map(String.init) ?? "Text"
        var layer = Layer(name: "Text: " + String(title.prefix(18)), imageData: image.pngData())
        layer.text = info
        layer.imageModifiedAt = Date()
        let at = min(activeIndex + 1, document.layers.count)
        // A text layer joins the active layer's group.
        if document.layers.indices.contains(activeIndex) { layer.groupID = document.layers[activeIndex].groupID }
        document.layers.insert(layer, at: at)
        document.activeLayerIndex = at
        Haptics.select()
    }

    /// Re-render an existing text layer after an edit or move.
    func updateTextLayer(at index: Int, _ info: TextLayerInfo, snapshotFirst: Bool = true) {
        guard document.layers.indices.contains(index) else { return }
        if snapshotFirst { snapshot() }
        document.layers[index].text = info
        document.layers[index].imageData = TextRenderer.render(info, canvasSize: document.canvasSize).pngData()
        document.layers[index].imageModifiedAt = Date()
        invalidateLayerImage(document.layers[index].id)
        layerThumbCache.removeValue(forKey: document.layers[index].id)
    }

    var activeTextInfo: TextLayerInfo? {
        document.layers.indices.contains(activeIndex) ? document.layers[activeIndex].text : nil
    }
}

/// Renders a text layer's source into a full-canvas transparent image.
enum TextRenderer {
    static let fonts: [(name: String, title: String)] = [
        ("System", "System"), ("SystemRounded", "Rounded"), ("SystemSerif", "Serif"),
        ("SystemMono", "Monospaced"), ("AvenirNext-Regular", "Avenir Next"),
        ("Georgia", "Georgia"), ("Noteworthy-Light", "Noteworthy"),
        ("ChalkboardSE-Regular", "Chalkboard"), ("MarkerFelt-Thin", "Marker Felt"),
        ("SnellRoundhand", "Snell Roundhand"), ("AmericanTypewriter", "Typewriter"),
    ]

    static func font(_ info: TextLayerInfo) -> UIFont {
        let size = CGFloat(info.size)
        let weight: UIFont.Weight = info.bold ? .bold : .regular
        let base: UIFont
        switch info.fontName {
        case "System": base = .systemFont(ofSize: size, weight: weight)
        case "SystemRounded", "SystemSerif", "SystemMono":
            let design: UIFontDescriptor.SystemDesign =
                info.fontName == "SystemRounded" ? .rounded : info.fontName == "SystemSerif" ? .serif : .monospaced
            let d = UIFont.systemFont(ofSize: size, weight: weight).fontDescriptor.withDesign(design)
            base = d.map { UIFont(descriptor: $0, size: size) } ?? .systemFont(ofSize: size, weight: weight)
        default:
            base = UIFont(name: info.fontName, size: size) ?? .systemFont(ofSize: size, weight: weight)
            if info.bold, let d = base.fontDescriptor.withSymbolicTraits(.traitBold) {
                return UIFont(descriptor: d, size: size)
            }
        }
        return base
    }

    static func attributes(_ info: TextLayerInfo) -> [NSAttributedString.Key: Any] {
        let para = NSMutableParagraphStyle()
        para.alignment = .center
        para.lineSpacing = CGFloat(info.lineSpacing ?? 0)
        var result: [NSAttributedString.Key: Any] = [
            .font: font(info), .foregroundColor: UIColor(hex: info.colorHex), .paragraphStyle: para
        ]
        if let spacing = info.letterSpacing, spacing != 0 { result[.kern] = spacing }
        return result
    }

    // A single shaped line preserves ligatures and font fallback. Use each
    // glyph's advance to place its centre on the arc, then rotate to the tangent.
    private struct Arc {
        let line: CTLine
        let angle: CGFloat
        let radius: CGFloat
        let width: CGFloat
        let rise: CGFloat
        let height: CGFloat
        let scale: CGFloat

        init?(_ info: TextLayerInfo, canvasSize: CGSize) {
            let degrees = min(180, max(-180, info.curveDegrees ?? 0))
            guard abs(degrees) >= 1, !info.string.contains(where: \.isNewline) else { return nil }
            let text = NSAttributedString(string: info.string, attributes: TextRenderer.attributes(info))
            let shaped = CTLineCreateWithAttributedString(text)
            let length = CGFloat(CTLineGetTypographicBounds(shaped, nil, nil, nil))
            guard length > 0 else { return nil }
            line = shaped
            width = length
            angle = CGFloat(degrees) * .pi / 180
            radius = length / angle
            rise = radius * (1 - cos(angle / 2))
            height = TextRenderer.font(info).lineHeight
            let span = 2 * radius * sin(angle / 2) + height
            scale = min(1, canvasSize.width * 0.95 / span)
        }

        var bounds: CGSize {
            CGSize(width: (2 * radius * sin(angle / 2) + height) * scale,
                   height: (abs(rise) + height) * scale)
        }

        func draw(_ ctx: CGContext, center: CGPoint) {
            ctx.saveGState()
            defer { ctx.restoreGState() }
            ctx.translateBy(x: center.x, y: center.y)
            ctx.scaleBy(x: scale, y: scale)
            ctx.textMatrix = .identity
            guard let runs = CTLineGetGlyphRuns(line) as? [CTRun] else { return }
            for run in runs {
                let count = CTRunGetGlyphCount(run)
                guard count > 0 else { continue }
                var positions = [CGPoint](repeating: .zero, count: count)
                var advances = [CGSize](repeating: .zero, count: count)
                let all = CFRange(location: 0, length: count)
                CTRunGetPositions(run, all, &positions)
                CTRunGetAdvances(run, all, &advances)
                for i in 0..<count {
                    let x = positions[i].x + advances[i].width / 2
                    let theta = (x / width - 0.5) * angle
                    ctx.saveGState()
                    ctx.translateBy(x: radius * sin(theta), y: radius * (1 - cos(theta)) - rise / 2)
                    ctx.rotate(by: theta)
                    ctx.scaleBy(x: 1, y: -1)
                    ctx.textPosition = CGPoint(x: -x, y: -height * 0.3)
                    CTRunDraw(run, ctx, CFRange(location: i, length: 1))
                    ctx.restoreGState()
                }
            }
        }
    }

    /// Size of the rendered text block (canvas points).
    static func blockSize(_ info: TextLayerInfo, canvasSize: CGSize) -> CGSize {
        if let arc = Arc(info, canvasSize: canvasSize) { return arc.bounds }
        let str = NSAttributedString(string: info.string, attributes: attributes(info))
        let r = str.boundingRect(with: CGSize(width: canvasSize.width * 0.95, height: .greatestFiniteMagnitude),
                                 options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        return CGSize(width: ceil(r.width), height: ceil(r.height))
    }

    static func render(_ info: TextLayerInfo, canvasSize: CGSize) -> UIImage {
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = false
        let block = blockSize(info, canvasSize: canvasSize)
        let origin = CGPoint(x: info.centerX - block.width / 2, y: info.centerY - block.height / 2)
        return UIGraphicsImageRenderer(size: canvasSize, format: format).image { context in
            context.cgContext.translateBy(x: info.centerX, y: info.centerY)
            context.cgContext.rotate(by: CGFloat(info.rotation ?? 0))
            context.cgContext.translateBy(x: -info.centerX, y: -info.centerY)
            if let arc = Arc(info, canvasSize: canvasSize) {
                arc.draw(context.cgContext, center: info.center)
                return
            }
            NSAttributedString(string: info.string, attributes: attributes(info))
                .draw(with: CGRect(origin: origin, size: block),
                      options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        }
    }
}

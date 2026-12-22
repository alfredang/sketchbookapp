import PencilKit
import SwiftUI

/// Selection modes (Freehand / Rectangle / Ellipse / Invert) and transforms
/// (Freeform / Uniform / Distort, Flip, Rotate 45°) on PencilKit strokes.
extension EditorViewModel {

    /// What the live canvas shows: the active layer minus the strokes that a
    /// selection session is currently moving (the overlay draws those).
    var canvasDrawing: PKDrawing {
        if smudgeHidesActive { return PKDrawing() }
        guard let s = selection, document.layers.indices.contains(activeIndex),
              document.layers[activeIndex].id == s.layerID else { return activeDrawing }
        let hidden = Set(s.indices)
        let strokes = activeDrawing.strokes.enumerated().filter { !hidden.contains($0.offset) }.map(\.element)
        return PKDrawing(strokes: strokes)
    }

    /// The active layer's raster image is part of the moving selection.
    var selectionHidesActiveImage: Bool {
        guard let s = selection, s.includesImage, document.layers.indices.contains(activeIndex) else { return false }
        return document.layers[activeIndex].id == s.layerID
    }

    // MARK: - Making a selection

    /// Select the strokes inside a dragged region on the active layer.
    func selectRegion(points: [CGPoint]) {
        commitSelection()
        guard document.layers.indices.contains(activeIndex), !activeLayerLocked,
              let path = SelectionEngine.regionPath(selectionShape, points: points) else { return }
        let indices = SelectionEngine.strokes(in: activeDrawing, region: path)
        guard !indices.isEmpty else { showToast("Nothing selected"); return }
        beginSession(indices: indices, includesImage: false)
    }

    /// Invert: everything on the layer that is NOT selected (or everything
    /// when nothing is selected yet).
    func invertSelection() {
        guard document.layers.indices.contains(activeIndex), !activeLayerLocked else { return }
        let current = Set(selection?.indices ?? [])
        commitSelection()
        let all = Array(activeDrawing.strokes.indices)
        let inverted = all.filter { !current.contains($0) }
        guard !inverted.isEmpty else { showToast("Nothing selected"); return }
        beginSession(indices: inverted, includesImage: false)
        Haptics.select()
    }

    /// Transform the whole active layer (strokes + raster image) — used by the
    /// Transform menu when nothing is selected.
    func selectWholeLayer() {
        guard document.layers.indices.contains(activeIndex), !activeLayerLocked else { return }
        let layer = document.layers[activeIndex]
        let indices = Array(activeDrawing.strokes.indices)
        guard !indices.isEmpty || layer.image != nil else { showToast("Layer is empty"); return }
        beginSession(indices: indices, includesImage: layer.image != nil)
    }

    private func beginSession(indices: [Int], includesImage: Bool) {
        let layer = document.layers[activeIndex]
        let strokes = indices.map { activeDrawing.strokes[$0] }
        let size = document.canvasSize
        var bounds = includesImage ? CGRect(origin: .zero, size: size) : SelectionEngine.bounds(of: strokes)
        guard !bounds.isNull, bounds.width > 0 || bounds.height > 0 else { return }
        bounds = bounds.insetBy(dx: -2, dy: -2)
        let preview = renderPreview(strokes: strokes, image: includesImage ? layer.image : nil, bounds: bounds)
        selection = SelectionSession(layerID: layer.id, indices: indices, includesImage: includesImage,
                                     bounds: bounds, preview: preview)
        if toolMode != .lasso { toolMode = .lasso }
        Haptics.select()
    }

    private func renderPreview(strokes: [PKStroke], image: UIImage?, bounds: CGRect) -> UIImage {
        let scale = min(2, 1600 / max(bounds.width, bounds.height, 1))
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = scale
        format.opaque = false
        let ink = LayerCompositor.renderDrawing(PKDrawing(strokes: strokes), rect: bounds, scale: scale)
        return UIGraphicsImageRenderer(size: bounds.size, format: format).image { _ in
            if let image {
                image.draw(in: CGRect(x: -bounds.minX, y: -bounds.minY,
                                      width: document.canvasSize.width, height: document.canvasSize.height))
            }
            ink.draw(in: CGRect(origin: .zero, size: bounds.size))
        }
    }

    // MARK: - Editing the session

    func flipSelection(horizontal: Bool) {
        guard selection != nil else { return }
        let a = selection!.rotation
        // Flip in the selection's own frame: rotate back, mirror, rotate again.
        let mirror = CGAffineTransform(rotationAngle: -a)
            .concatenating(horizontal ? CGAffineTransform(scaleX: -1, y: 1) : CGAffineTransform(scaleX: 1, y: -1))
            .concatenating(CGAffineTransform(rotationAngle: a))
        selection?.apply(about: mirror)
        Haptics.select()
    }

    func rotateSelection(by angle: CGFloat) {
        guard selection != nil else { return }
        if selection?.quad != nil {
            selection?.apply(about: CGAffineTransform(rotationAngle: angle))
        } else {
            selection?.rotation += angle
        }
        Haptics.select()
    }

    /// Transform menu: Flip / Rotate act on the selection when there is one,
    /// otherwise on the whole active layer (committed straight away).
    func flipSelectionOrLayer(horizontal: Bool) {
        if selection != nil { flipSelection(horizontal: horizontal) }
        else if horizontal { flipHorizontal() } else { flipVertical() }
    }

    func rotateSelectionOrLayer(by angle: CGFloat) {
        if selection != nil { rotateSelection(by: angle); return }
        let previousMode = toolMode
        selectWholeLayer()
        guard selection != nil else { return }
        rotateSelection(by: angle)
        commitSelection()
        if toolMode != previousMode { toolMode = previousMode }
    }

    /// Start a Freeform / Uniform / Distort transform on the selection, or on
    /// the whole layer when nothing is selected.
    func beginTransform(_ mode: TransformMode) {
        transformMode = mode
        if selection == nil { selectWholeLayer() }
    }

    func cancelSelection() {
        selection = nil
    }

    /// Bake the session's transform into the layer (one undo step).
    func commitSelection() {
        guard let s = selection else { return }
        selection = nil
        guard !s.isIdentity, let li = document.layers.firstIndex(where: { $0.id == s.layerID }) else { return }
        let h = s.homography
        var drawing = document.layers[li].drawing
        for i in s.indices where drawing.strokes.indices.contains(i) {
            drawing.strokes[i] = SelectionEngine.transformed(drawing.strokes[i], by: h)
        }
        snapshot()
        document.layers[li].drawing = drawing
        if s.includesImage, let img = document.layers[li].image {
            document.layers[li].imageData = SelectionEngine.transformed(image: img, by: h,
                                                                       canvasSize: document.canvasSize).pngData()
            document.layers[li].imageModifiedAt = Date()
        }
        // Vector-shape records no longer match moved strokes.
        if !s.indices.isEmpty { document.layers[li].placedShapes = nil }
        invalidateLayerImage(document.layers[li].id)
        layerThumbCache.removeValue(forKey: document.layers[li].id)
    }

    func warpUnavailable(_ selected: SelectionSession) -> String? {
        guard selected.isIdentity else { return "Apply the current transform and select again before warping." }
        guard let layer = document.layers.first(where: { $0.id == selected.layerID }),
              !layer.isLocked, !layer.isReference else { return "Choose an unlocked drawing layer." }
        if selected.includesImage && layer.text != nil { return "Editable text cannot be warped." }
        if layer.edits?.mask.isEmpty == false { return "Mesh Warp is unavailable on layers with a mask." }
        let drawing = layer.drawing
        if selected.indices.contains(where: { !drawing.strokes.indices.contains($0) || drawing.strokes[$0].mask != nil }) {
            return "Mesh Warp cannot preserve partially erased strokes."
        }
        return nil
    }

    func applyWarp(_ grid: WarpGrid) {
        guard grid != WarpGrid(), let s = selection, warpUnavailable(s) == nil,
              let index = document.layers.firstIndex(where: { $0.id == s.layerID }) else { return }
        var layer = document.layers[index]
        if s.includesImage {
            guard let image = layer.image,
                  let data = grid.render(image, size: document.canvasSize, bounds: s.bounds).pngData() else {
                showToast("Could not render the warped layer.")
                return
            }
            layer.imageData = data
            layer.imageModifiedAt = Date()
        }
        if !s.indices.isEmpty {
            var drawing = layer.drawing
            for i in s.indices {
                let stroke = drawing.strokes[i]
                drawing.strokes[i] = SelectionEngine.remapped(stroke) { grid.map($0, in: s.bounds) }
            }
            layer.drawing = drawing
            layer.placedShapes = nil
        }
        selection = nil
        snapshot()
        document.layers[index] = layer
        invalidateLayerImage(layer.id)
        layerThumbCache.removeValue(forKey: layer.id)
    }

    /// Delete the selected strokes (one undo step).
    func deleteSelection() {
        guard let s = selection, let li = document.layers.firstIndex(where: { $0.id == s.layerID }) else { return }
        selection = nil
        snapshot()
        var drawing = document.layers[li].drawing
        let remove = Set(s.indices)
        drawing.strokes = drawing.strokes.enumerated().filter { !remove.contains($0.offset) }.map(\.element)
        document.layers[li].drawing = drawing
        if s.includesImage { document.layers[li].imageData = nil }
        document.layers[li].placedShapes = nil
        invalidateLayerImage(document.layers[li].id)
        Haptics.select()
    }

    /// Duplicate: apply the current transform, then select a nudged copy.
    func duplicateSelection() {
        guard let s = selection, !s.includesImage else { return }
        let h = s.homography
        let copies = s.indices.compactMap { i -> PKStroke? in
            guard activeDrawing.strokes.indices.contains(i) else { return nil }
            let moved = SelectionEngine.transformed(activeDrawing.strokes[i], by: h)
            return ShapeFactory.applying(CGAffineTransform(translationX: 24, y: 24), to: moved)
        }
        commitSelection()
        guard !copies.isEmpty else { return }
        var drawing = activeDrawing
        let start = drawing.strokes.count
        drawing.strokes.append(contentsOf: copies)
        activeDrawing = drawing
        beginSession(indices: Array(start..<(start + copies.count)), includesImage: false)
    }
}

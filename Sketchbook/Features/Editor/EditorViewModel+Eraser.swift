import PencilKit
import UIKit

/// Brush eraser (1.12, Procreate-style): the eraser paints with any library
/// brush, and the stroke's alpha is cut out of the active layer. A spray
/// eraser leaves speckled holes, a soft airbrush fades the artwork, a pencil
/// erases with grain. PencilKit's eraser only removes vector ink, so the
/// layer is baked to raster (like Alpha Lock and Smudge); Editable Ink Only
/// keeps strokes editable. Standard uses the tiled pixel session.
extension EditorViewModel {

    /// Cut `strokes` (an eraser mask: only their alpha counts) out of the
    /// active layer. One undo step; the layer becomes raster.
    func eraseWithStrokes(_ strokes: [PKStroke]) {
        guard document.layers.indices.contains(activeIndex), !strokes.isEmpty else { return }
        let layer = document.layers[activeIndex]
        guard !layer.isLocked, document.resolvedLayers[activeIndex].isVisible, !layer.isReference else { return }
        // Nothing to erase on an empty layer: no bake, no undo step.
        guard layer.imageData != nil || !layer.drawing.strokes.isEmpty else { return }
        snapshot()
        let size = document.canvasSize
        let base = LayerCompositor.renderLayer(layer, size: size, scale: 1)
        let mask = LayerCompositor.renderStrokes(strokes, size: size, scale: 1)
        let result = LayerCompositor.erase(base: base, mask: mask, size: size)
        let i = activeIndex
        document.layers[i].imageData = result.pngData()
        document.layers[i].drawing = PKDrawing()
        document.layers[i].placedShapes = nil
        // An erased text layer is just pixels now (an edit would re-render
        // the text over the erasure).
        document.layers[i].text = nil
        document.layers[i].imageModifiedAt = Date()
        invalidateLayerImage(document.layers[i].id)
        layerThumbCache.removeValue(forKey: document.layers[i].id)
    }

    /// Everything beneath the active layer (paper, template and the visible
    /// layers below, references included as the editor shows them) at
    /// canvas size: the brush eraser's preview shows it through the stroke.
    /// Cached by content, so consecutive strokes on one layer are free.
    func eraseBackdrop() -> UIImage {
        let below: [Layer] = isolateActiveLayer ? [] : Array(document.resolvedLayers.prefix(max(activeIndex, 0)))
        var h = Hasher()
        h.combine(document.backgroundHex)
        h.combine(String(describing: document.template))
        h.combine(document.canvasWidth)
        h.combine(document.canvasHeight)
        for l in below {
            h.combine(l.id)
            h.combine(l.isVisible)
            h.combine(l.isReference)
            h.combine(l.opacity)
            h.combine(l.blendMode?.rawValue)
            h.combine(l.effects)
            h.combine(l.isClipped)
            h.combine(l.drawingData)
            h.combine(l.imageData)
        }
        let key = h.finalize()
        if let cached = eraseBackdropCache, cached.key == key { return cached.image }
        var doc = document
        doc.layers = below
        doc.layerGroups = []   // `below` already has the groups applied
        let image = LayerCompositor.composite(doc, includeReference: true, includeBackground: true, scale: 1)
        eraseBackdropCache = (key, image)
        return image
    }
}

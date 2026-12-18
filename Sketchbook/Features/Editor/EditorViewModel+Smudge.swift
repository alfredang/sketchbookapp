import PencilKit
import UIKit

/// Smudge tool (1.11): drag a layer's paint around like a wet finger.
/// Smudging works on pixels, so the stroke bakes the active layer to raster
/// (like Alpha Lock): its strokes and image become one image. One undo step
/// per stroke.
extension EditorViewModel {

    /// Hooks for the canvas; nil unless Smudge is the current tool.
    var smudgeHooks: SmudgeHooks? {
        guard toolMode == .smudge else { return nil }
        return SmudgeHooks(begin: { [weak self] in self?.beginSmudge() },
                           commit: { [weak self] in self?.commitSmudge($0) },
                           finish: { [weak self] in self?.smudgeHidesActive = false })
    }

    /// Touch down: bake the active layer into a smudge session.
    func beginSmudge() -> SmudgeSession? {
        guard document.layers.indices.contains(activeIndex) else { return nil }
        let layer = document.layers[activeIndex]
        guard !layer.isLocked, document.resolvedLayers[activeIndex].isVisible, !layer.isReference else { return nil }
        let size = document.canvasSize
        let image: CGImage?
        if let base = smudgeBase, base.layerID == layer.id, layer.drawing.strokes.isEmpty,
           let data = layer.imageData, data == base.data {
            image = base.image
        } else {
            image = LayerCompositor.renderLayer(layer, size: size, scale: 1).cgImage
        }
        guard let image,
              let session = SmudgeSession(image: image, canvasSize: size, layerID: layer.id,
                                          settings: smudgeSettings,
                                          alphaLocked: layer.isAlphaLocked == true) else { return nil }
        smudgeHidesActive = true
        return session
    }

    /// Touch up: the session's pixels become the layer (raster only).
    func commitSmudge(_ session: SmudgeSession) {
        guard let i = document.layers.firstIndex(where: { $0.id == session.layerID }),
              let image = session.makeImage(),
              let data = UIImage(cgImage: image).pngData() else { return }
        snapshot()
        document.layers[i].imageData = data
        document.layers[i].drawing = PKDrawing()
        document.layers[i].placedShapes = nil
        // A smudged text layer is just pixels now (an edit would re-render
        // the text over the smudge).
        document.layers[i].text = nil
        document.layers[i].imageModifiedAt = Date()
        invalidateLayerImage(document.layers[i].id)
        layerThumbCache.removeValue(forKey: document.layers[i].id)
        smudgeBase = (session.layerID, data, image)
    }
}

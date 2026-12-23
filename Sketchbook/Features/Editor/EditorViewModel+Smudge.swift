import PencilKit
import UIKit

/// Smudge tool (1.11): drag a layer's paint around like a wet finger.
/// Smudging works on pixels, so the stroke bakes the active layer to raster
/// (like Alpha Lock): its strokes and image become one image. One undo step
/// per stroke.
extension EditorViewModel {

    /// Hooks for the canvas; shared by Smudge and the hard pixel eraser.
    var smudgeHooks: SmudgeHooks? {
        guard toolMode == .smudge || cleanErase else { return nil }
        return SmudgeHooks(begin: { [weak self] in self?.beginSmudge() },
                           commit: { [weak self] in self?.commitSmudge($0) },
                           finish: { [weak self] in self?.smudgeHidesActive = false })
    }

    /// Render the selected brush across a small square. Only the resulting
    /// alpha is used, so the tip never adds a colour of its own.
    private func smudgeTip() -> CGImage? {
        guard smudgeSettings.useBrushTip else { return nil }
        var path: [CGPoint] = []
        for row in 0..<5 {
            for column in 0...16 {
                let x = (row.isMultiple(of: 2) ? column : 16 - column) * 4
                path.append(CGPoint(x: x, y: 6 + row * 13))
            }
        }
        return BrushPreviewRenderer.image(for: brush, color: .black, size: CGSize(width: 64, height: 64),
                                          settings: brushSettings, pointWidth: 15, path: path).cgImage
    }

    /// Touch down: bake the active layer into a smudge session.
    func beginSmudge() -> SmudgeSession? {
        guard document.layers.indices.contains(activeIndex) else { return nil }
        let layer = document.layers[activeIndex]
        guard !layer.isLocked, document.resolvedLayers[activeIndex].isVisible, !layer.isReference else { return nil }
        if cleanErase && layer.imageData == nil && layer.drawing.strokes.isEmpty { return nil }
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
                                          settings: cleanErase ? SmudgeSettings(size: eraseWidth) : smudgeSettings,
                                          alphaLocked: layer.isAlphaLocked == true,
                                          profile: document.colourProfile, tip: cleanErase ? nil : smudgeTip(),
                                          paint: UIColor(color), eraseWidth: cleanErase ? eraseWidth : nil) else { return nil }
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

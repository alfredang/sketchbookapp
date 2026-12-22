import SwiftUI
import PencilKit

/// Gradient fills for the Fill tool (1.11).
extension EditorViewModel {
    /// The gradient the Fill tool paints: a Gradient Library gradient when one
    /// is picked, else current colour → second colour.
    var fillGradientStops: [GradientFill.Stop] {
        if let id = fillGradientID, let g = GradientLibrary.shared.all.first(where: { $0.id == id }) {
            return g.sortedStops.map { (CGFloat($0.location), $0.color) }
        }
        return [(0, UIColor(color)), (1, UIColor(fillEndColor))]
    }

    /// SwiftUI preview of `fillGradientStops`.
    var fillGradientPreview: Gradient {
        Gradient(stops: fillGradientStops.map { .init(color: Color(uiColor: $0.color), location: $0.location) })
    }

    func swapFillColors() {
        let c = color
        color = fillEndColor
        fillEndColor = c
    }

    /// Flood-fill the tapped area with the gradient. A gradient is pixels, so
    /// it goes into the layer's raster image. When the tap lands on the
    /// layer's own strokes (a filled vector shape, a painted patch) those
    /// strokes would sit on top and hide it, so the layer is baked first
    /// (image + strokes → one image, as Alpha Lock and Smudge do).
    func performGradientFill(at point: CGPoint, dragTo: CGPoint?) {
        // Inside a vector shape: the gradient fills the shape's exact outline
        // (1.12), and the outline is kept on top.
        if document.layers[activeIndex].isAlphaLocked != true,
           let placed = (document.layers[activeIndex].placedShapes ?? [])
            .last(where: { ShapeFactory.hitTest($0, point: point) }) {
            fillShapeWithGradient(placed, stops: fillGradientStops, radial: fillStyle == .radial,
                                  from: dragTo == nil ? nil : point, to: dragTo, newShape: false)
            return
        }
        let refs = isolateActiveLayer ? [] : document.resolvedLayers.filter { $0.isFillReference == true && $0.isVisible }
        let base = refs.isEmpty
            ? LayerCompositor.composite(document, includeReference: false,
                                        includeBackground: false, scale: 1, isolatedIndex: isolateActiveLayer ? activeIndex : nil)
            : LayerCompositor.renderLayers(refs, size: document.canvasSize)
        guard let region = FloodFill.fillRegion(in: base, at: point, with: .black, tolerance: CGFloat(fillThreshold), profile: document.colourProfile),
              let patch = GradientFill.patch(mask: region.image, bounds: region.bounds,
                                             stops: fillGradientStops, radial: fillStyle == .radial,
                                             from: point, to: dragTo) else { return }
        snapshot()
        noteColorUsed()
        let size = document.canvasSize
        let layer = document.layers[activeIndex]
        let rect = CGRect(origin: .zero, size: size)
        let merged: UIImage
        if layer.isAlphaLocked == true {
            merged = LayerCompositor.paintAlphaLocked(base: LayerCompositor.renderLayer(layer, size: size),
                                                      paint: patch, size: size)
            document.layers[activeIndex].drawing = PKDrawing()
        } else {
            let bake = strokesCover(point, in: layer)
            let under = bake ? LayerCompositor.renderLayer(layer, size: size) : layer.image
            let format = UIGraphicsImageRendererFormat.default()
            format.scale = 1
            format.opaque = false
            merged = UIGraphicsImageRenderer(size: size, format: format).image { _ in
                under?.draw(in: rect)
                patch.draw(in: rect)
            }
            if bake {
                document.layers[activeIndex].drawing = PKDrawing()
                document.layers[activeIndex].placedShapes = nil
            }
        }
        document.layers[activeIndex].imageData = merged.pngData()
        document.layers[activeIndex].imageModifiedAt = Date()
        invalidateLayerImage(document.layers[activeIndex].id)
        layerThumbCache.removeValue(forKey: document.layers[activeIndex].id)
        Haptics.select()
    }

    /// The gradient a shape takes (shape tool, gradient style): a Gradient
    /// Library gradient when one is picked, else fill colour → second colour.
    var shapeGradientStops: [GradientFill.Stop] {
        if let id = fillGradientID, let g = GradientLibrary.shared.all.first(where: { $0.id == id }) {
            return g.sortedStops.map { (CGFloat($0.location), $0.color) }
        }
        return [(0, UIColor(shapeFillColor)), (1, UIColor(fillEndColor))]
    }

    var shapeGradientPreview: Gradient {
        Gradient(stops: shapeGradientStops.map { .init(color: Color(uiColor: $0.color), location: $0.location) })
    }

    /// Paint a gradient inside a shape's exact outline, into the active
    /// layer's pixels, with the outline redrawn on top as a vector stroke.
    /// One undo step. Without a drag the gradient runs down the shape's own
    /// (rotated) height, or out from its centre — as the shape preview shows.
    /// If the layer's strokes would otherwise draw over the new fill, the
    /// layer is baked to pixels first (like the gradient bucket fill).
    func fillShapeWithGradient(_ placed: PlacedShape, stops: [GradientFill.Stop], radial: Bool,
                               from: CGPoint?, to: CGPoint?, newShape: Bool) {
        guard document.layers.indices.contains(activeIndex), !activeLayerLocked else { return }
        let size = document.canvasSize
        let rect = CGRect(origin: .zero, size: size)
        let path = ShapeFactory.path(for: placed)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = false
        let mask = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            UIColor.black.setFill()
            path.fill()
        }
        let (a, b) = (from != nil && to != nil) ? (from!, to!) : ShapeFactory.gradientAxis(for: placed, radial: radial)
        guard let patch = GradientFill.patch(mask: mask, bounds: path.bounds, stops: stops, radial: radial,
                                             from: a, to: b) else { return }
        commitSelection()
        snapshot()
        noteColorUsed()
        let layer = document.layers[activeIndex]
        let shapeBounds = path.bounds.insetBy(dx: -placed.strokeWidth, dy: -placed.strokeWidth)
        let bake = layer.drawing.strokes.contains { $0.renderBounds.intersects(shapeBounds) }
        let under = bake ? LayerCompositor.renderLayer(layer, size: size) : layer.image
        let merged = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            under?.draw(in: rect)
            patch.draw(in: rect)
        }
        var drawing = bake ? PKDrawing() : layer.drawing
        drawing.strokes.append(contentsOf: ShapeFactory.outlineStrokes(for: placed))
        document.layers[activeIndex].drawing = drawing
        document.layers[activeIndex].imageData = merged.pngData()
        document.layers[activeIndex].imageModifiedAt = Date()
        if newShape {
            document.layers[activeIndex].placedShapes = (layer.placedShapes ?? []) + [placed]
        }
        invalidateLayerImage(document.layers[activeIndex].id)
        layerThumbCache.removeValue(forKey: document.layers[activeIndex].id)
        Haptics.select()
    }

    /// True when the layer's vector strokes paint the pixel at `point`.
    private func strokesCover(_ point: CGPoint, in layer: Layer) -> Bool {
        guard !layer.drawing.strokes.isEmpty else { return false }
        let probe = LayerCompositor.renderInLightMode {
            layer.drawing.image(from: CGRect(x: point.x - 1, y: point.y - 1, width: 2, height: 2), scale: 1)
        }
        guard let cg = probe.cgImage else { return false }
        var px = [UInt8](repeating: 0, count: 4)
        guard let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return px[3] > 12
    }
}

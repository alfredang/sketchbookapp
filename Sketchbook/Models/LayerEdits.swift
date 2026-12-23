import UIKit

/// Coordinates and diameter are fractions of the canvas, independent of preview scale.
struct MaskStroke: Codable, Equatable {
    var reveal: Bool
    var diameter: Double
    var points: [CGPoint]

    func draw(in context: CGContext, size: CGSize) {
        guard let first = points.first else { return }
        let width = max(0.001, CGFloat(diameter)) * min(size.width, size.height)
        func position(_ point: CGPoint) -> CGPoint {
            CGPoint(x: point.x * size.width, y: point.y * size.height)
        }
        let start = position(first)
        context.setBlendMode(reveal ? .normal : .clear)
        context.setFillColor(UIColor.white.cgColor)
        context.setStrokeColor(UIColor.white.cgColor)
        context.setLineWidth(width)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        if points.count == 1 {
            context.fillEllipse(in: CGRect(x: start.x - width / 2, y: start.y - width / 2,
                                          width: width, height: width))
        } else {
            context.beginPath()
            context.move(to: start)
            for point in points.dropFirst() { context.addLine(to: position(point)) }
            context.strokePath()
        }
    }
}

struct LayerEdits: Codable, Equatable {
    var mask: [MaskStroke] = []
    var maskEnabled = true
    var hue = 0.0
    var saturation = 1.0
    var brightness = 0.0
    var adjustmentEnabled = true

    var adjusted: Bool { hue != 0 || saturation != 1 || brightness != 0 }
    var active: Bool { (maskEnabled && !mask.isEmpty) || (adjusted && adjustmentEnabled) }

    /// White reveals and black hides. Preview the saved mask even when disabled.
    func maskThumbnail(size: CGSize) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let rect = CGRect(origin: .zero, size: size)
            ctx.cgContext.setFillColor(UIColor.white.cgColor)
            ctx.cgContext.fill(rect)
            for stroke in mask { stroke.draw(in: ctx.cgContext, size: size) }
            ctx.cgContext.setBlendMode(.destinationOver)
            ctx.cgContext.setFillColor(UIColor.black.cgColor)
            ctx.cgContext.fill(rect)
        }
    }

    func rendered(_ source: UIImage) -> UIImage {
        var image = source
        if adjusted && adjustmentEnabled {
            image = AdjustmentEngine.apply(.hsb, to: source, params: [
                "hue": hue, "saturation": saturation, "brightness": brightness
            ])
        }
        guard maskEnabled, !mask.isEmpty else { return image }
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        format.opaque = false
        let size = image.size
        let rect = CGRect(origin: .zero, size: size)
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let alpha = renderer.image { ctx in
            ctx.cgContext.setFillColor(UIColor.white.cgColor)
            ctx.cgContext.fill(rect)
            for stroke in mask { stroke.draw(in: ctx.cgContext, size: size) }
        }
        return renderer.image { _ in
            image.draw(in: rect)
            alpha.draw(in: rect, blendMode: .destinationIn, alpha: 1)
        }
    }
}

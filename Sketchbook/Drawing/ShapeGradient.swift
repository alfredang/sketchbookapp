import SwiftUI
import UIKit

/// Geometry stays local to the shape, so its gradient follows flips and rotation.
struct ShapeGradient: Equatable {
    struct Stop: Equatable {
        let location: CGFloat
        let color: Color
    }
    let stops: [Stop]
    let radial: Bool
    let horizontal: Bool

    func preview(size: CGSize) -> AnyShapeStyle {
        let gradient = Gradient(stops: stops.map { .init(color: $0.color, location: $0.location) })
        if radial {
            return AnyShapeStyle(RadialGradient(gradient: gradient, center: .center,
                startRadius: 0, endRadius: max(1, max(size.width, size.height) / 2)))
        }
        return AnyShapeStyle(LinearGradient(gradient: gradient,
            startPoint: horizontal ? .leading : .top, endPoint: horizontal ? .trailing : .bottom))
    }

    func render(_ shape: PendingShape, canvas: CGSize, over background: UIImage?) -> UIImage? {
        let rect = shape.normalizedRect
        guard shape.kind.canFill, rect.width > 1, rect.height > 1, stops.count >= 2,
              let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                  colors: stops.map { UIColor($0.color).cgColor } as CFArray,
                  locations: stops.map(\.location)) else { return nil }
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: canvas, format: format).image { renderer in
            background?.draw(in: CGRect(origin: .zero, size: canvas))
            let ctx = renderer.cgContext
            ctx.concatenate(ShapeFactory.transform(around: shape.center, angle: shape.rotation,
                                                   flipH: shape.flipH, flipV: shape.flipV))
            ctx.addPath(ShapeOutline(kind: shape.kind).path(in: rect).cgPath)
            ctx.clip()
            let options: CGGradientDrawingOptions = [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            if radial {
                ctx.drawRadialGradient(gradient, startCenter: shape.center, startRadius: 0,
                    endCenter: shape.center, endRadius: max(rect.width, rect.height) / 2, options: options)
            } else {
                let start = horizontal ? CGPoint(x: rect.minX, y: rect.midY) : CGPoint(x: rect.midX, y: rect.minY)
                let end = horizontal ? CGPoint(x: rect.maxX, y: rect.midY) : CGPoint(x: rect.midX, y: rect.maxY)
                ctx.drawLinearGradient(gradient, start: start, end: end, options: options)
            }
        }
    }
}

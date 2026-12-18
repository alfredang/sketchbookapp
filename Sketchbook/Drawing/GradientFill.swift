import UIKit
import PencilKit

/// How the Fill tool paints an area.
enum FillStyle: String, CaseIterable, Identifiable {
    case solid, linear, radial
    var id: String { rawValue }
    var title: String {
        switch self {
        case .solid: return "Solid"
        case .linear: return "Linear"
        case .radial: return "Radial"
        }
    }
}

/// Gradient version of the bucket fill: the flood-filled region is the mask,
/// the gradient runs across it.
enum GradientFill {
    typealias Stop = (location: CGFloat, color: UIColor)

    /// - Parameters:
    ///   - mask: the flood-fill patch (any opaque colour), canvas-sized.
    ///   - bounds: the patch's bounding box, used when there is no drag.
    ///   - from / to: the drag in canvas coordinates. Linear runs from → to;
    ///     radial is centred on `from` with the drag length as its radius.
    static func patch(mask: UIImage, bounds: CGRect, stops: [Stop], radial: Bool,
                      from: CGPoint?, to: CGPoint?) -> UIImage? {
        let sorted = stops.sorted { $0.location < $1.location }
        guard sorted.count >= 2,
              let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                        colors: sorted.map { $0.color.cgColor } as CFArray,
                                        locations: sorted.map { $0.location }) else { return nil }
        let size = mask.size
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = false
        let dragged: (CGPoint, CGPoint)? = {
            guard let a = from, let b = to, hypot(b.x - a.x, b.y - a.y) >= 4 else { return nil }
            return (a, b)
        }()
        return UIGraphicsImageRenderer(size: size, format: format).image { r in
            let ctx = r.cgContext
            let all: CGGradientDrawingOptions = [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            if radial {
                let c = dragged?.0 ?? CGPoint(x: bounds.midX, y: bounds.midY)
                let radius = dragged.map { hypot($0.1.x - $0.0.x, $0.1.y - $0.0.y) }
                    ?? hypot(bounds.width, bounds.height) / 2
                ctx.drawRadialGradient(gradient, startCenter: c, startRadius: 0,
                                       endCenter: c, endRadius: max(radius, 1), options: all)
            } else {
                let a = dragged?.0 ?? CGPoint(x: bounds.midX, y: bounds.minY)
                let b = dragged?.1 ?? CGPoint(x: bounds.midX, y: bounds.maxY)
                ctx.drawLinearGradient(gradient, start: a, end: b, options: all)
            }
            mask.draw(in: CGRect(origin: .zero, size: size), blendMode: .destinationIn, alpha: 1)
        }
    }
}

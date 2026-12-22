import UIKit

/// Nine handles in unit coordinates. Each cell uses the same diagonal
/// for the vector point mapping and the raster triangle renderer.
struct WarpGrid: Equatable {
    static let original = (0..<9).map { CGPoint(x: CGFloat($0 % 3) / 2, y: CGFloat($0 / 3) / 2) }
    static let triangles = [0, 1, 3, 4].flatMap { i in
        [[i, i + 1, i + 4], [i, i + 4, i + 3]]
    }
    private(set) var nodes = WarpGrid.original

    mutating func move(_ i: Int, to point: CGPoint) {
        guard nodes.indices.contains(i) else { return }
        var next = nodes
        next[i] = CGPoint(x: min(1, max(0, point.x)), y: min(1, max(0, point.y)))
        // Keep all triangles facing forward and wide enough to invert.
        for tri in Self.triangles where tri.contains(i) {
            let a = next[tri[0]], b = next[tri[1]], c = next[tri[2]]
            let area = (b.x - a.x) * (c.y - a.y) - (c.x - a.x) * (b.y - a.y)
            guard area > 0.01 else { return }
        }
        nodes = next
    }

    func map(_ point: CGPoint, in bounds: CGRect) -> CGPoint {
        let x = (point.x - bounds.minX) * 2 / bounds.width
        let y = (point.y - bounds.minY) * 2 / bounds.height
        let col = x < 1 ? 0 : 1, row = y < 1 ? 0 : 1
        let i = row * 3 + col
        let u = x - CGFloat(col), v = y - CGFloat(row)
        let a = nodes[i], b = nodes[i + (u >= v ? 1 : 3)], c = nodes[i + 4]
        func value(_ p: CGFloat, _ q: CGFloat, _ r: CGFloat) -> CGFloat {
            p * (1 - max(u, v)) + q * abs(u - v) + r * min(u, v)
        }
        return CGPoint(x: bounds.minX + bounds.width * value(a.x, b.x, c.x),
                       y: bounds.minY + bounds.height * value(a.y, b.y, c.y))
    }

    func render(_ image: UIImage, size: CGSize, bounds: CGRect) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        func basis(_ points: [CGPoint]) -> CGAffineTransform {
            let a = points[0], b = points[1], c = points[2]
            return CGAffineTransform(a: b.x - a.x, b: b.y - a.y, c: c.x - a.x, d: c.y - a.y, tx: a.x, ty: a.y)
        }
        func position(_ p: CGPoint) -> CGPoint {
            CGPoint(x: bounds.minX + bounds.width * p.x, y: bounds.minY + bounds.height * p.y)
        }
        return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let ctx = renderer.cgContext
            ctx.setShouldAntialias(false)
            ctx.interpolationQuality = .high
            for tri in Self.triangles {
                let source = tri.map { position(Self.original[$0]) }
                let destination = tri.map { position(nodes[$0]) }
                ctx.saveGState()
                ctx.beginPath()
                ctx.addLines(between: destination)
                ctx.closePath()
                ctx.clip()
                ctx.concatenate(basis(source).inverted().concatenating(basis(destination)))
                image.draw(in: CGRect(origin: .zero, size: size))
                ctx.restoreGState()
            }
        }
    }
}

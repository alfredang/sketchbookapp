import CoreGraphics

struct TransformSnap {
    var delta: CGVector
    var vertical: CGFloat?
    var horizontal: CGFloat?

    /// Use the visible bounds of rotated or distorted selections. Only compare
    /// matching anchors, so near-fitting objects don't jump to the wrong edge.
    init(corners: [CGPoint], drag: CGVector, canvas: CGSize, zoom: CGFloat) {
        delta = drag
        guard zoom > 0, !corners.isEmpty else { return }
        let tolerance = 6 / zoom
        func axis(_ values: [CGFloat], _ movement: CGFloat, _ extent: CGFloat) -> (CGFloat, CGFloat?) {
            guard let low = values.min(), let high = values.max() else { return (movement, nil) }
            let anchors: [(CGFloat, CGFloat)] = [((low + high) / 2, extent / 2), (low, 0), (high, extent)]
            var best: CGFloat?
            var target: CGFloat?
            for (anchor, guide) in anchors {
                let correction = guide - (anchor + movement)
                if abs(correction) <= tolerance, best == nil || abs(correction) < abs(best ?? 0) {
                    best = correction
                    target = guide
                }
            }
            return (movement + (best ?? 0), target)
        }
        let x = axis(corners.map(\.x), drag.dx, canvas.width)
        let y = axis(corners.map(\.y), drag.dy, canvas.height)
        delta = CGVector(dx: x.0, dy: y.0)
        vertical = x.1
        horizontal = y.1
    }
}

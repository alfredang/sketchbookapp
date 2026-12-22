import PencilKit

struct DrawingAssist {
    let guide: PerspectiveGuide
    let layout: GuideLayout
    let size: CGSize

    /// Pick the nearest direction through the stroke origin. Lock after the
    /// initial movement so a wobble late in a stroke cannot change axes.
    func direction(from start: CGPoint, toward point: CGPoint) -> CGVector? {
        let dx = point.x - start.x, dy = point.y - start.y
        guard guide != .off, hypot(dx, dy) > 0.001 else { return nil }
        let horizontal = CGVector(dx: 1, dy: 0)
        let vertical = CGVector(dx: 0, dy: 1)
        func ray(_ x: CGFloat, _ y: CGFloat) -> CGVector {
            CGVector(dx: size.width * x - start.x, dy: size.height * y - start.y)
        }
        let axes: [CGVector]
        switch guide {
        case .off: return nil
        case .grid: axes = [horizontal, vertical]
        case .isometric:
            let slope = tan(CGFloat.pi / 6)
            axes = [vertical, CGVector(dx: slope, dy: 1), CGVector(dx: -slope, dy: 1)]
        case .onePoint:
            axes = [horizontal, vertical, ray(layout.single, layout.horizon)]
        case .twoPoint, .threePoint:
            let third = guide == .threePoint ? ray(layout.third.x, layout.third.y) : vertical
            axes = [ray(layout.left, layout.horizon), ray(layout.right, layout.horizon), third]
        }
        var result: CGVector?
        var best: CGFloat = -1
        for axis in axes {
            let length = hypot(axis.dx, axis.dy)
            guard length > 0.001 else { continue }
            let score = abs(axis.dx * dx + axis.dy * dy) / length
            if score > best {
                result = CGVector(dx: axis.dx / length, dy: axis.dy / length)
                best = score
            }
        }
        return result
    }

    func project(_ stroke: PKStroke) -> PKStroke {
        let points = Array(stroke.path)
        guard let first = points.first, let last = points.last else { return stroke }
        let start = first.location.applying(stroke.transform)
        let initial = points.first { point in
            let p = point.location.applying(stroke.transform)
            return hypot(p.x - start.x, p.y - start.y) >= 12
        } ?? last
        guard let unit = direction(from: start, toward: initial.location.applying(stroke.transform)) else { return stroke }
        let inverse = stroke.transform.inverted()
        let projected = points.map { p -> PKStrokePoint in
            let q = p.location.applying(stroke.transform)
            let t = (q.x - start.x) * unit.dx + (q.y - start.y) * unit.dy
            let location = CGPoint(x: start.x + t * unit.dx, y: start.y + t * unit.dy)
            return PKStrokePoint(location: location.applying(inverse), timeOffset: p.timeOffset,
                size: p.size, opacity: p.opacity, force: p.force, azimuth: p.azimuth,
                altitude: p.altitude, secondaryScale: p.secondaryScale)
        }
        return PKStroke(ink: stroke.ink, path: PKStrokePath(controlPoints: projected, creationDate: stroke.path.creationDate),
                        transform: stroke.transform, mask: stroke.mask)
    }
}

import CoreGraphics
import Foundation

/// Shape Snap: fits a clean geometric shape to a freehand stroke.
///
/// Pure geometry (CoreGraphics only) so it can be exercised outside the app.
/// Open strokes become a line, an arc or a short polyline; closed strokes
/// become a circle, ellipse, triangle, rectangle, square or polygon. Returns
/// nil when nothing fits well enough — the stroke is then left untouched.
enum ShapeRecognizer {

    enum Kind: String {
        case line, arc, polyline, circle, ellipse, triangle, rectangle, square, polygon

        var title: String {
            switch self {
            case .line: return "Line"
            case .arc: return "Arc"
            case .polyline: return "Polyline"
            case .circle: return "Circle"
            case .ellipse: return "Ellipse"
            case .triangle: return "Triangle"
            case .rectangle: return "Rectangle"
            case .square: return "Square"
            case .polygon: return "Polygon"
            }
        }
    }

    struct Result {
        var kind: Kind
        /// Outline in drawing coordinates (closed shapes repeat the first point).
        var points: [CGPoint]
    }

    // MARK: - Entry point

    static func recognize(_ raw: [CGPoint]) -> Result? {
        // Light moving-average pre-pass so hand tremor doesn't inflate the
        // path length (which would hide a straight line behind its jitter).
        let pts = movingAverage(dedupe(raw), radius: 2)
        guard pts.count >= 4 else { return nil }
        let length = pathLength(pts)
        guard length >= 24 else { return nil }
        let box = bounds(pts)
        let diag = hypot(box.width, box.height)
        guard diag >= 16 else { return nil }
        let gap = distance(pts.first!, pts.last!)
        let closed = gap < max(0.2 * diag, 10) && length > 1.6 * diag
        return closed ? recognizeClosed(pts, diag: diag) : recognizeOpen(pts, length: length, diag: diag)
    }

    /// Automatic correction is stricter than an explicit hold. Require a
    /// single trip around the centre, with little backtracking or endpoint gap.
    static func roundLoop(_ raw: [CGPoint]) -> Result? {
        let stroke = dedupe(raw)
        guard stroke.count >= 8 else { return nil }
        let rawBox = bounds(stroke)
        let size = min(rawBox.width, rawBox.height)
        guard size >= 12, size >= 0.30 * max(rawBox.width, rawBox.height) else { return nil }

        // Look for the seam by distance along the stroke. A small loop can
        // overshoot the start or hook inward as the Pencil lifts. Limit the
        // total trim to 1/6 of the path and favour keeping the whole stroke.
        let path = resample(stroke, count: 97)
        let step = pathLength(stroke) / 96
        var seam = 0...96
        var best = distance(path[0], path[96])
        guard best <= size * 0.24 + 16 * step else { return nil }
        for trim in 1...16 {
            let penalty = CGFloat(trim) * step * 0.15
            if penalty >= best { break }
            for head in 0...trim {
                let tail = 96 - trim + head
                let cost = distance(path[head], path[tail]) + penalty
                if cost < best {
                    best = cost
                    seam = head...tail
                }
            }
        }
        let loop = Array(path[seam])
        let box = bounds(loop)
        let minor = min(box.width, box.height)
        guard minor >= 12, minor >= 0.33 * max(box.width, box.height),
              distance(loop[0], loop[loop.count - 1]) <= max(4, minor * 0.24) else { return nil }
        let pts = resample(loop + [loop[0]], count: 97)
        let center = CGPoint(x: box.midX, y: box.midY)
        var sweep: CGFloat = 0
        var travel: CGFloat = 0
        for (a, b) in zip(pts, pts.dropFirst()) {
            let u = CGPoint(x: a.x - center.x, y: a.y - center.y)
            let v = CGPoint(x: b.x - center.x, y: b.y - center.y)
            let turn = atan2(u.x * v.y - u.y * v.x, u.x * v.x + u.y * v.y)
            sweep += turn
            travel += abs(turn)
        }
        guard abs(abs(sweep) - 2 * .pi) < 0.1, travel < 2.3 * .pi,
              let result = recognizeClosed(pts, diag: hypot(box.width, box.height)),
              result.kind == .circle || result.kind == .ellipse else { return nil }
        return result
    }

    /// Constrain an already fitted oval around its centre. Use the mean
    /// of the two radii so the new circle keeps a similar footprint.
    static func constrainedCircle(_ loop: Result) -> Result {
        guard loop.kind == .ellipse else { return loop }
        let box = bounds(loop.points)
        let center = CGPoint(x: box.midX, y: box.midY)
        let radii = loop.points.map { distance(center, $0) }
        let r = ((radii.min() ?? 0) + (radii.max() ?? 0)) / 2
        return Result(kind: .circle, points: ellipsePoints(center: center, a: r, b: r, angle: 0))
    }

    // MARK: - Open strokes

    private static func recognizeOpen(_ pts: [CGPoint], length: CGFloat, diag: CGFloat) -> Result? {
        let a = pts.first!, b = pts.last!
        let chord = distance(a, b)

        // Line: every point close to the chord, no doubling back.
        if chord > 0.75 * length {
            let dev = pts.map { distanceToSegment($0, a, b) }.max() ?? 0
            if dev < max(0.07 * chord, 4) {
                return Result(kind: .line, points: densify([a, b], spacing: 3))
            }
        }

        // Arc: points lie on a circle and the sweep is meaningful.
        let even = resample(pts, count: 64)
        if let (c, r) = fitCircle(even), r < 6 * diag {
            let rms = sqrt(even.map { pow(distance($0, c) - r, 2) }.reduce(0, +) / CGFloat(even.count))
            if rms < 0.06 * r {
                var sweep: CGFloat = 0
                var prev = atan2(even[0].y - c.y, even[0].x - c.x)
                for p in even.dropFirst() {
                    let ang = atan2(p.y - c.y, p.x - c.x)
                    var d = ang - prev
                    if d > .pi { d -= 2 * .pi }
                    if d < -.pi { d += 2 * .pi }
                    sweep += d
                    prev = ang
                }
                if abs(sweep) > 0.35, abs(sweep) < 2 * .pi * 0.92 {
                    let start = atan2(a.y - c.y, a.x - c.x)
                    let n = max(24, Int(abs(sweep) * r / 3))
                    let arc = (0...n).map { i -> CGPoint in
                        let t = start + sweep * CGFloat(i) / CGFloat(n)
                        return CGPoint(x: c.x + r * cos(t), y: c.y + r * sin(t))
                    }
                    return Result(kind: .arc, points: arc)
                }
            }
        }

        // Polyline: a few straight segments with crisp corners.
        let simplified = rdp(pts, epsilon: max(0.04 * diag, 4))
        if simplified.count >= 3, simplified.count <= 6 {
            let err = meanDistance(even, toPolyline: simplified)
            if err < 0.025 * diag {
                return Result(kind: .polyline, points: densify(simplified, spacing: 3))
            }
        }
        return nil
    }

    // MARK: - Closed strokes

    private static func recognizeClosed(_ pts: [CGPoint], diag: CGFloat) -> Result? {
        let even = Array(resample(pts + [pts[0]], count: 97).dropLast())
        let centroid = CGPoint(x: even.map(\.x).reduce(0, +) / CGFloat(even.count),
                               y: even.map(\.y).reduce(0, +) / CGFloat(even.count))

        // Ellipse via principal axes, refined by least squares on the axes.
        var sxx: CGFloat = 0, syy: CGFloat = 0, sxy: CGFloat = 0
        for p in even {
            let dx = p.x - centroid.x, dy = p.y - centroid.y
            sxx += dx * dx; syy += dy * dy; sxy += dx * dy
        }
        let n = CGFloat(even.count)
        sxx /= n; syy /= n; sxy /= n
        var theta = 0.5 * atan2(2 * sxy, sxx - syy)
        let (ea, eb, ellErr) = ellipseAxes(even, center: centroid, angle: theta)

        // Polygon via Ramer–Douglas–Peucker on the loop.
        var poly = closedRDP(even, centroid: centroid, epsilon: 0.055 * diag)
        poly = mergeStraightVertices(poly)
        let polyErr = poly.count >= 3 ? meanDistance(even, toPolyline: poly + [poly[0]]) : .infinity
        let ellDist = ellErr * sqrt(ea * eb)

        let polyCandidate = poly.count >= 3 && poly.count <= 6
        if polyCandidate && polyErr < ellDist * 0.8 && polyErr < 0.04 * diag {
            if poly.count == 4, let rect = rectangle(from: poly, points: even) {
                return rect
            }
            let kind: Kind = poly.count == 3 ? .triangle : .polygon
            return Result(kind: kind, points: densify(poly + [poly[0]], spacing: 3))
        }

        guard ellErr < 0.11, ea > 4, eb > 2 else { return nil }
        // Circle when the axes are close; snap a near-axis-aligned ellipse.
        if eb / ea > 0.91 {
            let r = (ea + eb) / 2
            return Result(kind: .circle, points: ellipsePoints(center: centroid, a: r, b: r, angle: 0))
        }
        theta = snapAngle(theta)
        return Result(kind: .ellipse, points: ellipsePoints(center: centroid, a: ea, b: eb, angle: theta))
    }

    /// Fit semi-axes (a ≥ b) for an ellipse at `center` rotated by `angle`;
    /// returns the mean relative radial error.
    private static func ellipseAxes(_ pts: [CGPoint], center: CGPoint,
                                    angle: CGFloat) -> (CGFloat, CGFloat, CGFloat) {
        let ca = cos(angle), sa = sin(angle)
        var s_uu: CGFloat = 0, s_vv: CGFloat = 0, s_uv: CGFloat = 0, s_u: CGFloat = 0, s_v: CGFloat = 0
        var uv: [(CGFloat, CGFloat)] = []
        for p in pts {
            let dx = p.x - center.x, dy = p.y - center.y
            let u = dx * ca + dy * sa, v = -dx * sa + dy * ca
            let u2 = u * u, v2 = v * v
            uv.append((u2, v2))
            s_uu += u2 * u2; s_vv += v2 * v2; s_uv += u2 * v2; s_u += u2; s_v += v2
        }
        // Minimise Σ(A u² + B v² − 1)².
        let det = s_uu * s_vv - s_uv * s_uv
        guard abs(det) > 1e-9 else { return (0, 0, .infinity) }
        let A = (s_u * s_vv - s_v * s_uv) / det
        let B = (s_v * s_uu - s_u * s_uv) / det
        guard A > 0, B > 0 else { return (0, 0, .infinity) }
        let a = 1 / sqrt(A), b = 1 / sqrt(B)
        let err = uv.map { abs(sqrt(A * $0.0 + B * $0.1) - 1) }.reduce(0, +) / CGFloat(uv.count)
        return (max(a, b), min(a, b), err)
    }

    private static func ellipsePoints(center: CGPoint, a: CGFloat, b: CGFloat, angle: CGFloat) -> [CGPoint] {
        let n = max(48, Int(2 * .pi * max(a, b) / 3))
        let ca = cos(angle), sa = sin(angle)
        return (0...n).map { i in
            let t = i == n ? 0 : 2 * .pi * CGFloat(i) / CGFloat(n)
            let u = a * cos(t), v = b * sin(t)
            return CGPoint(x: center.x + u * ca - v * sa, y: center.y + u * sa + v * ca)
        }
    }

    /// Four corners near 90° → a clean (rotated) rectangle or square.
    private static func rectangle(from quad: [CGPoint], points: [CGPoint]) -> Result? {
        for i in 0..<4 {
            let p = quad[(i + 3) % 4], c = quad[i], n = quad[(i + 1) % 4]
            let v1 = CGVector(dx: p.x - c.x, dy: p.y - c.y), v2 = CGVector(dx: n.x - c.x, dy: n.y - c.y)
            let cosA = (v1.dx * v2.dx + v1.dy * v2.dy) / max(hypot(v1.dx, v1.dy) * hypot(v2.dx, v2.dy), 1e-6)
            if abs(cosA) > 0.36 { return nil }   // corner outside ~69°…111°
        }
        // Orientation from the longest edge; snap near-horizontal/vertical.
        var best: (CGFloat, CGFloat) = (0, 0)
        for i in 0..<4 {
            let a = quad[i], b = quad[(i + 1) % 4]
            let len = distance(a, b)
            if len > best.0 { best = (len, atan2(b.y - a.y, b.x - a.x)) }
        }
        let angle = snapAngle(best.1)
        let ca = cos(angle), sa = sin(angle)
        let local = quad.map { CGPoint(x: $0.x * ca + $0.y * sa, y: -$0.x * sa + $0.y * ca) }
        // Average opposite sides so the box sits on the drawn edges.
        let xs = local.map(\.x).sorted(), ys = local.map(\.y).sorted()
        var minX = (xs[0] + xs[1]) / 2, maxX = (xs[2] + xs[3]) / 2
        var minY = (ys[0] + ys[1]) / 2, maxY = (ys[2] + ys[3]) / 2
        var kind: Kind = .rectangle
        let w = maxX - minX, h = maxY - minY
        if abs(w - h) / max(w, h) < 0.15 {
            let s = (w + h) / 2, cx = (minX + maxX) / 2, cy = (minY + maxY) / 2
            minX = cx - s / 2; maxX = cx + s / 2; minY = cy - s / 2; maxY = cy + s / 2
            kind = .square
        }
        let corners = [CGPoint(x: minX, y: minY), CGPoint(x: maxX, y: minY),
                       CGPoint(x: maxX, y: maxY), CGPoint(x: minX, y: maxY)]
            .map { CGPoint(x: $0.x * ca - $0.y * sa, y: $0.x * sa + $0.y * ca) }
        _ = points
        return Result(kind: kind, points: densify(corners + [corners[0]], spacing: 3))
    }

    /// Snap an angle to the nearest multiple of 90° when within ~8°.
    private static func snapAngle(_ a: CGFloat) -> CGFloat {
        let quarter = CGFloat.pi / 2
        let nearest = (a / quarter).rounded() * quarter
        return abs(a - nearest) < 0.14 ? nearest : a
    }

    // MARK: - Geometry helpers

    static func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }

    static func pathLength(_ pts: [CGPoint]) -> CGFloat {
        zip(pts, pts.dropFirst()).map { distance($0, $1) }.reduce(0, +)
    }

    static func bounds(_ pts: [CGPoint]) -> CGRect {
        guard let f = pts.first else { return .zero }
        var r = CGRect(origin: f, size: .zero)
        for p in pts { r = r.union(CGRect(origin: p, size: .zero)) }
        return r
    }

    private static func dedupe(_ pts: [CGPoint]) -> [CGPoint] {
        var out: [CGPoint] = []
        for p in pts where out.last.map({ distance($0, p) >= 0.75 }) ?? true { out.append(p) }
        return out
    }

    private static func movingAverage(_ pts: [CGPoint], radius: Int) -> [CGPoint] {
        guard pts.count > 2 * radius + 1 else { return pts }
        return pts.indices.map { i in
            if i == 0 || i == pts.count - 1 { return pts[i] }
            let lo = max(0, i - radius), hi = min(pts.count - 1, i + radius)
            let slice = pts[lo...hi]
            let n = CGFloat(slice.count)
            return CGPoint(x: slice.map(\.x).reduce(0, +) / n, y: slice.map(\.y).reduce(0, +) / n)
        }
    }

    /// `count` points evenly spaced by arc length.
    static func resample(_ pts: [CGPoint], count: Int) -> [CGPoint] {
        guard pts.count > 1, count > 1 else { return pts }
        let total = pathLength(pts)
        guard total > 0 else { return pts }
        let step = total / CGFloat(count - 1)
        var out = [pts[0]]
        var acc: CGFloat = 0
        var i = 1
        var prev = pts[0]
        while i < pts.count && out.count < count {
            let p = pts[i]
            let d = distance(prev, p)
            if acc + d >= step && d > 0 {
                let t = (step - acc) / d
                let q = CGPoint(x: prev.x + (p.x - prev.x) * t, y: prev.y + (p.y - prev.y) * t)
                out.append(q)
                prev = q
                acc = 0
            } else {
                acc += d
                prev = p
                i += 1
            }
        }
        while out.count < count { out.append(pts.last!) }
        return out
    }

    /// Insert points along each segment so PencilKit keeps corners crisp.
    static func densify(_ verts: [CGPoint], spacing: CGFloat) -> [CGPoint] {
        guard verts.count > 1 else { return verts }
        var out: [CGPoint] = []
        for (a, b) in zip(verts, verts.dropFirst()) {
            let n = max(1, Int(distance(a, b) / spacing))
            for k in 0..<n {
                let t = CGFloat(k) / CGFloat(n)
                out.append(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
            }
        }
        out.append(verts.last!)
        return out
    }

    static func distanceToSegment(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y
        let len2 = dx * dx + dy * dy
        guard len2 > 1e-9 else { return distance(p, a) }
        let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / len2))
        return distance(p, CGPoint(x: a.x + t * dx, y: a.y + t * dy))
    }

    private static func meanDistance(_ pts: [CGPoint], toPolyline poly: [CGPoint]) -> CGFloat {
        guard poly.count > 1 else { return .infinity }
        let segs = Array(zip(poly, poly.dropFirst()))
        return pts.map { p in segs.map { distanceToSegment(p, $0.0, $0.1) }.min() ?? 0 }
            .reduce(0, +) / CGFloat(max(pts.count, 1))
    }

    /// Ramer–Douglas–Peucker simplification (open polyline).
    static func rdp(_ pts: [CGPoint], epsilon: CGFloat) -> [CGPoint] {
        guard pts.count > 2 else { return pts }
        var keep = [Bool](repeating: false, count: pts.count)
        keep[0] = true; keep[pts.count - 1] = true
        var stack = [(0, pts.count - 1)]
        while let (s, e) = stack.popLast() {
            guard e > s + 1 else { continue }
            var maxD: CGFloat = 0, idx = s
            for i in (s + 1)..<e {
                let d = distanceToSegment(pts[i], pts[s], pts[e])
                if d > maxD { maxD = d; idx = i }
            }
            if maxD > epsilon {
                keep[idx] = true
                stack.append((s, idx)); stack.append((idx, e))
            }
        }
        return pts.indices.filter { keep[$0] }.map { pts[$0] }
    }

    /// RDP on a closed loop: split at the point farthest from the centroid and
    /// the point farthest from that one, simplify both halves.
    private static func closedRDP(_ loop: [CGPoint], centroid: CGPoint, epsilon: CGFloat) -> [CGPoint] {
        guard loop.count > 4 else { return loop }
        let i0 = loop.indices.max { distance(loop[$0], centroid) < distance(loop[$1], centroid) }!
        let rotated = Array(loop[i0...] + loop[..<i0])
        let i1 = rotated.indices.max { distance(rotated[$0], rotated[0]) < distance(rotated[$1], rotated[0]) }!
        let first = rdp(Array(rotated[0...i1]), epsilon: epsilon)
        let second = rdp(Array(rotated[i1...]) + [rotated[0]], epsilon: epsilon)
        return Array(first.dropLast()) + Array(second.dropLast())
    }

    /// Drop vertices whose corner is nearly straight (> ~155°) or that sit
    /// almost on top of a neighbour.
    private static func mergeStraightVertices(_ poly: [CGPoint]) -> [CGPoint] {
        var v = poly
        var changed = true
        while changed && v.count > 3 {
            changed = false
            for i in v.indices {
                let p = v[(i + v.count - 1) % v.count], c = v[i], n = v[(i + 1) % v.count]
                let a = CGVector(dx: p.x - c.x, dy: p.y - c.y), b = CGVector(dx: n.x - c.x, dy: n.y - c.y)
                let la = hypot(a.dx, a.dy), lb = hypot(b.dx, b.dy)
                let cosA = (a.dx * b.dx + a.dy * b.dy) / max(la * lb, 1e-6)
                if cosA < -0.9 || min(la, lb) < 4 {
                    v.remove(at: i); changed = true; break
                }
            }
        }
        return v
    }

    /// Algebraic (Kåsa) least-squares circle fit.
    static func fitCircle(_ pts: [CGPoint]) -> (CGPoint, CGFloat)? {
        let n = CGFloat(pts.count)
        guard n >= 3 else { return nil }
        let mx = pts.map(\.x).reduce(0, +) / n, my = pts.map(\.y).reduce(0, +) / n
        var suu: CGFloat = 0, svv: CGFloat = 0, suv: CGFloat = 0
        var suuu: CGFloat = 0, svvv: CGFloat = 0, suvv: CGFloat = 0, svuu: CGFloat = 0
        for p in pts {
            let u = p.x - mx, v = p.y - my
            suu += u * u; svv += v * v; suv += u * v
            suuu += u * u * u; svvv += v * v * v; suvv += u * v * v; svuu += v * u * u
        }
        let det = suu * svv - suv * suv
        guard abs(det) > 1e-9 else { return nil }
        let b1 = 0.5 * (suuu + suvv), b2 = 0.5 * (svvv + svuu)
        let uc = (b1 * svv - b2 * suv) / det
        let vc = (b2 * suu - b1 * suv) / det
        let r = sqrt(uc * uc + vc * vc + (suu + svv) / n)
        guard r.isFinite, r > 0 else { return nil }
        return (CGPoint(x: uc + mx, y: vc + my), r)
    }
}

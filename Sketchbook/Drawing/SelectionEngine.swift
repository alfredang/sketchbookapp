import PencilKit
import QuartzCore
import CoreImage
import UIKit

/// How the Select tool marks out a region.
enum SelectionShape: String, CaseIterable, Identifiable {
    case freehand, rectangle, ellipse
    var id: String { rawValue }
    var title: String {
        switch self {
        case .freehand: return "Freehand"
        case .rectangle: return "Rectangle"
        case .ellipse: return "Ellipse"
        }
    }
    var systemImage: String {
        switch self {
        case .freehand: return "lasso"
        case .rectangle: return "rectangle.dashed"
        case .ellipse: return "circle.dashed"
        }
    }
}

/// How the transform handles behave.
enum TransformMode: String, CaseIterable, Identifiable {
    case freeform, uniform, distort
    var id: String { rawValue }
    var title: String {
        switch self {
        case .freeform: return "Freeform"
        case .uniform: return "Uniform"
        case .distort: return "Distort"
        }
    }
    var systemImage: String {
        switch self {
        case .freeform: return "arrow.up.left.and.arrow.down.right"
        case .uniform: return "square.resize"
        case .distort: return "skew"
        }
    }
}

/// Selected strokes (and optionally the layer's raster image) being moved,
/// scaled, rotated, flipped or distorted. The live content is hidden from the
/// canvas and drawn by the selection overlay until the session is committed
/// (one undo step) or cancelled.
struct SelectionSession {
    let layerID: UUID
    /// Indices of the selected strokes in the active layer's drawing.
    var indices: [Int]
    /// The layer's raster image moves too (whole-layer transform).
    var includesImage: Bool
    /// Untransformed bounds of the selected content (canvas coordinates).
    let bounds: CGRect
    /// Rendered selected content covering `bounds` (overlay preview).
    let preview: UIImage

    // Affine state about the bounds centre.
    var translation: CGVector = .zero
    var scaleX: CGFloat = 1
    var scaleY: CGFloat = 1
    var rotation: CGFloat = 0
    /// Free corner positions once distorted (TL, TR, BR, BL); overrides the
    /// affine state.
    var quad: [CGPoint]?

    var center0: CGPoint { CGPoint(x: bounds.midX, y: bounds.midY) }

    var affine: CGAffineTransform {
        CGAffineTransform(translationX: center0.x + translation.dx, y: center0.y + translation.dy)
            .rotated(by: rotation)
            .scaledBy(x: scaleX, y: scaleY)
            .translatedBy(x: -center0.x, y: -center0.y)
    }

    var boundsCorners: [CGPoint] {
        [CGPoint(x: bounds.minX, y: bounds.minY), CGPoint(x: bounds.maxX, y: bounds.minY),
         CGPoint(x: bounds.maxX, y: bounds.maxY), CGPoint(x: bounds.minX, y: bounds.maxY)]
    }

    /// Current corners (TL, TR, BR, BL) in canvas coordinates.
    var corners: [CGPoint] { quad ?? boundsCorners.map { $0.applying(affine) } }

    var center: CGPoint {
        let c = corners
        return CGPoint(x: c.map(\.x).reduce(0, +) / 4, y: c.map(\.y).reduce(0, +) / 4)
    }

    var isIdentity: Bool {
        quad == nil && translation == .zero && scaleX == 1 && scaleY == 1 && rotation == 0
    }

    /// Bounds rect → current quad (projective; affine when undistorted).
    var homography: Homography { Homography.rect(bounds, to: corners) }

    /// Apply an extra transform about the current centre (flip / rotate).
    mutating func apply(about t: CGAffineTransform) {
        let c = center
        let m = CGAffineTransform(translationX: c.x, y: c.y).concatenating(.identity)
        let full = CGAffineTransform(translationX: -c.x, y: -c.y).concatenating(t).concatenating(m)
        if let q = quad { quad = q.map { $0.applying(full) } }
        else {
            // Re-express in the affine parameters.
            let newCorners = boundsCorners.map { $0.applying(affine).applying(full) }
            quad = newCorners
            if let fitted = SelectionSession.affineParameters(bounds: bounds, corners: newCorners) {
                (translation, scaleX, scaleY, rotation) = fitted
                quad = nil
            }
        }
    }

    /// Recover (translation, sx, sy, rotation) when `corners` is an affine
    /// image of `bounds` without shear; nil otherwise.
    static func affineParameters(bounds: CGRect, corners c: [CGPoint])
        -> (CGVector, CGFloat, CGFloat, CGFloat)? {
        guard bounds.width > 0, bounds.height > 0 else { return nil }
        let ux = CGVector(dx: (c[1].x - c[0].x) / bounds.width, dy: (c[1].y - c[0].y) / bounds.width)
        let vy = CGVector(dx: (c[3].x - c[0].x) / bounds.height, dy: (c[3].y - c[0].y) / bounds.height)
        let angle = atan2(ux.dy, ux.dx)
        let sx = hypot(ux.dx, ux.dy)
        // v-axis in the rotated frame: (0, ±sy) when there is no shear.
        let ca = cos(-angle), sa = sin(-angle)
        let vLocalX = vy.dx * ca - vy.dy * sa, vLocalY = vy.dx * sa + vy.dy * ca
        guard abs(vLocalX) < 1e-3 * max(abs(vLocalY), 1) else { return nil }
        let sy = vLocalY
        let center = CGPoint(x: (c[0].x + c[2].x) / 2, y: (c[0].y + c[2].y) / 2)
        let t = CGVector(dx: center.x - bounds.midX, dy: center.y - bounds.midY)
        return (t, sx, sy, angle)
    }
}

/// 3×3 projective transform: x' = (a x + b y + c) / (g x + h y + i), etc.
struct Homography {
    var m: [CGFloat]   // row-major 3×3

    static let identity = Homography(m: [1, 0, 0, 0, 1, 0, 0, 0, 1])

    func apply(_ p: CGPoint) -> CGPoint {
        let w = m[6] * p.x + m[7] * p.y + m[8]
        let ww = abs(w) < 1e-9 ? 1e-9 : w
        return CGPoint(x: (m[0] * p.x + m[1] * p.y + m[2]) / ww,
                       y: (m[3] * p.x + m[4] * p.y + m[5]) / ww)
    }

    static func * (l: Homography, r: Homography) -> Homography {
        var out = [CGFloat](repeating: 0, count: 9)
        for i in 0..<3 { for j in 0..<3 {
            out[i * 3 + j] = (0..<3).map { l.m[i * 3 + $0] * r.m[$0 * 3 + j] }.reduce(0, +)
        } }
        return Homography(m: out)
    }

    var isAffine: Bool { abs(m[6]) < 1e-9 && abs(m[7]) < 1e-9 }

    var affine: CGAffineTransform {
        CGAffineTransform(a: m[0] / m[8], b: m[3] / m[8], c: m[1] / m[8], d: m[4] / m[8],
                          tx: m[2] / m[8], ty: m[5] / m[8])
    }

    /// Core Animation form (row-vector convention) for SwiftUI's projectionEffect.
    var transform3D: CATransform3D {
        var t = CATransform3DIdentity
        t.m11 = m[0]; t.m21 = m[1]; t.m41 = m[2]
        t.m12 = m[3]; t.m22 = m[4]; t.m42 = m[5]
        t.m14 = m[6]; t.m24 = m[7]; t.m44 = m[8]
        t.m13 = 0; t.m23 = 0; t.m31 = 0; t.m32 = 0; t.m33 = 1; t.m34 = 0; t.m43 = 0
        return t
    }

    /// Unit square → quad (Heckbert): (0,0)→q0, (1,0)→q1, (1,1)→q2, (0,1)→q3.
    static func unitSquare(to q: [CGPoint]) -> Homography {
        let dx1 = q[1].x - q[2].x, dx2 = q[3].x - q[2].x, dx3 = q[0].x - q[1].x + q[2].x - q[3].x
        let dy1 = q[1].y - q[2].y, dy2 = q[3].y - q[2].y, dy3 = q[0].y - q[1].y + q[2].y - q[3].y
        if abs(dx3) < 1e-9 && abs(dy3) < 1e-9 {
            return Homography(m: [q[1].x - q[0].x, q[3].x - q[0].x, q[0].x,
                                   q[1].y - q[0].y, q[3].y - q[0].y, q[0].y,
                                   0, 0, 1])
        }
        let det = dx1 * dy2 - dx2 * dy1
        guard abs(det) > 1e-12 else { return .identity }
        let g = (dx3 * dy2 - dx2 * dy3) / det
        let h = (dx1 * dy3 - dx3 * dy1) / det
        return Homography(m: [q[1].x - q[0].x + g * q[1].x, q[3].x - q[0].x + h * q[3].x, q[0].x,
                               q[1].y - q[0].y + g * q[1].y, q[3].y - q[0].y + h * q[3].y, q[0].y,
                               g, h, 1])
    }

    /// Rect → quad.
    static func rect(_ r: CGRect, to q: [CGPoint]) -> Homography {
        let w = max(r.width, 1e-6), h = max(r.height, 1e-6)
        let toUnit = Homography(m: [1 / w, 0, -r.minX / w, 0, 1 / h, -r.minY / h, 0, 0, 1])
        return unitSquare(to: q) * toUnit
    }
}

enum SelectionEngine {

    /// Indices of strokes whose samples fall mostly inside `region`.
    static func strokes(in drawing: PKDrawing, region: CGPath) -> [Int] {
        drawing.strokes.indices.filter { i in
            let s = drawing.strokes[i]
            let t = s.transform
            var pts = s.path.interpolatedPoints(by: .distance(8)).map { $0.location.applying(t) }
            if pts.isEmpty { pts = [s.renderBounds.center] }
            let inside = pts.filter { region.contains($0) }.count
            return Double(inside) >= Double(pts.count) * 0.5
        }
    }

    /// Path for a dragged region in canvas coordinates.
    static func regionPath(_ shape: SelectionShape, points: [CGPoint]) -> CGPath? {
        guard let a = points.first, let b = points.last else { return nil }
        switch shape {
        case .freehand:
            guard points.count >= 3 else { return nil }
            let p = CGMutablePath()
            p.addLines(between: points)
            p.closeSubpath()
            return p
        case .rectangle:
            let r = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
            return r.width > 2 && r.height > 2 ? CGPath(rect: r, transform: nil) : nil
        case .ellipse:
            let r = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
            return r.width > 2 && r.height > 2 ? CGPath(ellipseIn: r, transform: nil) : nil
        }
    }

    /// Union of the strokes' render bounds.
    static func bounds(of strokes: [PKStroke]) -> CGRect {
        strokes.reduce(CGRect.null) { $0.union($1.renderBounds) }
    }

    /// Transform one stroke by the session's mapping. Affine mappings go
    /// through `PKStroke.transform` (exact, widths scale with the content);
    /// projective distortion maps every (densified) control point.
    static func transformed(_ stroke: PKStroke, by h: Homography) -> PKStroke {
        if h.isAffine {
            var copy = stroke
            copy.transform = stroke.transform.concatenating(h.affine)
            return copy
        }
        return remapped(stroke, map: h.apply)
    }

    static func remapped(_ stroke: PKStroke, map: (CGPoint) -> CGPoint) -> PKStroke {
        let t = stroke.transform
        let src = stroke.path.interpolatedPoints(by: .distance(3)).map { $0 }
        guard !src.isEmpty else { return stroke }
        let pts: [PKStrokePoint] = src.map { p in
            let loc = p.location.applying(t)
            let q = map(loc)
            // Local scale from the Jacobian (finite differences).
            let qx = map(CGPoint(x: loc.x + 1, y: loc.y)), qy = map(CGPoint(x: loc.x, y: loc.y + 1))
            let det = abs((qx.x - q.x) * (qy.y - q.y) - (qx.y - q.y) * (qy.x - q.x))
            let k = max(0.2, min(sqrt(det) * sqrt(abs(t.a * t.d - t.b * t.c)), 5))
            return PKStrokePoint(location: q, timeOffset: p.timeOffset,
                                 size: CGSize(width: p.size.width * k, height: p.size.height * k),
                                 opacity: p.opacity, force: p.force, azimuth: p.azimuth, altitude: p.altitude,
                                 secondaryScale: p.secondaryScale)
        }
        return PKStroke.rebuilt(ink: stroke.ink, points: pts, creationDate: stroke.path.creationDate)
    }

    /// Transform a full-canvas raster image (whole-layer transforms).
    static func transformed(image: UIImage, by h: Homography, canvasSize: CGSize) -> UIImage {
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = false
        let rect = CGRect(origin: .zero, size: canvasSize)
        if h.isAffine {
            return UIGraphicsImageRenderer(size: canvasSize, format: format).image { ctx in
                ctx.cgContext.concatenate(h.affine)
                image.draw(in: rect)
            }
        }
        // Projective: Core Image perspective (CI's origin is bottom-left).
        guard let cg = image.cgImage else { return image }
        let input = CIImage(cgImage: cg)
        let sx = input.extent.width / canvasSize.width, sy = input.extent.height / canvasSize.height
        func ci(_ p: CGPoint) -> CIVector { CIVector(x: p.x * sx, y: input.extent.height - p.y * sy) }
        let corners = [CGPoint(x: 0, y: 0), CGPoint(x: canvasSize.width, y: 0),
                       CGPoint(x: canvasSize.width, y: canvasSize.height), CGPoint(x: 0, y: canvasSize.height)]
            .map { h.apply($0) }
        guard let f = CIFilter(name: "CIPerspectiveTransform") else { return image }
        f.setValue(input, forKey: kCIInputImageKey)
        f.setValue(ci(corners[0]), forKey: "inputTopLeft")
        f.setValue(ci(corners[1]), forKey: "inputTopRight")
        f.setValue(ci(corners[2]), forKey: "inputBottomRight")
        f.setValue(ci(corners[3]), forKey: "inputBottomLeft")
        guard let out = f.outputImage,
              let rendered = CIContext().createCGImage(out.cropped(to: input.extent), from: input.extent)
        else { return image }
        return UIImage(cgImage: rendered)
    }
}

extension CGRect {
    var center: CGPoint { CGPoint(x: midX, y: midY) }
}

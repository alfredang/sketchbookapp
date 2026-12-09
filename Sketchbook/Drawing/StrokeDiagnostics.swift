#if DEBUG
import PencilKit
import UIKit

/// DEBUG only: with `STROKE_DIAG_DIR` set, every finished stroke is written as
/// a PNG strip (one row per pipeline stage) plus a text dump of its points, so
/// width changes on lift can be measured.
enum StrokeDiagnostics {
    private static var counter = 0

    static func dump(_ stages: [(String, PKStroke)]) {
        guard let dir = ProcessInfo.processInfo.environment["STROKE_DIAG_DIR"] else { return }
        counter += 1
        var text = ""
        let rebuilt = rebuild(stages[0].1)
        let all = [stages[0]] + [("rebuilt", rebuilt)] + stages.dropFirst()
        for (name, s) in all {
            let pts = Array(s.path)
            let sizes = pts.map { $0.size.width }
            let ink = darkPixels(s)
            text += "\(name): ink=\(s.ink.inkType.rawValue) points=\(pts.count) "
            text += "size[min \(sizes.min() ?? 0) max \(sizes.max() ?? 0)] darkPixels=\(ink) "
            text += "transform=\(s.transform) seed=\(s.randomSeed)\n"
            for p in pts.prefix(2) + [pts[pts.count / 2]] {
                text += "   size=\(p.size) op=\(p.opacity) f=\(p.force) alt=\(p.altitude) az=\(p.azimuth) sec=\(p.secondaryScale) t=\(p.timeOffset)\n"
            }
        }
        let url = URL(fileURLWithPath: dir)
        try? text.write(to: url.appendingPathComponent("stroke-\(counter).txt"), atomically: true, encoding: .utf8)
        if let img = strip(all.map(\.1)) {
            try? img.pngData()?.write(to: url.appendingPathComponent("stroke-\(counter).png"))
        }
    }

    /// The same stroke rebuilt from its own control points, changing nothing.
    static func rebuild(_ s: PKStroke) -> PKStroke {
        PKStroke(ink: s.ink, path: PKStrokePath(controlPoints: Array(s.path), creationDate: s.path.creationDate),
                 transform: s.transform, mask: s.mask)
    }

    private static func render(_ s: PKStroke, rect: CGRect) -> UIImage {
        var img = UIImage()
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            img = PKDrawing(strokes: [s]).image(from: rect, scale: 2)
        }
        return img
    }

    private static func darkPixels(_ s: PKStroke) -> Int {
        let rect = s.renderBounds.insetBy(dx: -4, dy: -4)
        guard rect.width > 0, let cg = render(s, rect: rect).cgImage else { return 0 }
        let w = cg.width, h = cg.height
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &buf, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return 0 }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        var n = 0
        for i in stride(from: 3, to: buf.count, by: 4) where buf[i] > 60 { n += 1 }
        return n
    }

    private static func strip(_ strokes: [PKStroke]) -> UIImage? {
        let rect = strokes[0].renderBounds.insetBy(dx: -12, dy: -12)
        guard rect.width > 0 else { return nil }
        let rows = strokes.map { render($0, rect: rect) }
        let size = CGSize(width: rect.width, height: rect.height * CGFloat(rows.count))
        return UIGraphicsImageRenderer(size: size).image { ctx in
            UIColor.white.setFill(); ctx.fill(CGRect(origin: .zero, size: size))
            for (i, r) in rows.enumerated() { r.draw(at: CGPoint(x: 0, y: rect.height * CGFloat(i))) }
        }
    }
}
#endif

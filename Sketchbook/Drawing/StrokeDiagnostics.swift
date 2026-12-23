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
        var all = [stages[0]] + [("rebuilt", rebuilt)] + stages.dropFirst()
        for (k, o) in [(1.0, 1.0), (1.3, 1.0), (1.45, 1.0), (1.6, 1.0), (1.3, 1.25), (1.45, 1.25), (1.2, 1.5)] {
            all.append(("init k\(k) o\(o)", viaInit(stages[0].1, size: k, opacity: o)))
        }
        for (name, s) in all {
            let pts = Array(s.path)
            let sizes = pts.map { $0.size.width }
            let ink = darkPixels(s)
            text += "\(name): ink=\(s.ink.inkType.rawValue) points=\(pts.count) "
            text += "size[min \(sizes.min() ?? 0) max \(sizes.max() ?? 0)] darkPixels=\(ink) alpha=\(alphaSum) "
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

    static func viaInit(_ s: PKStroke, size k: CGFloat, opacity o: CGFloat) -> PKStroke {
        let pts = Array(s.path).map { p in
            PKStrokePoint(location: p.location, timeOffset: p.timeOffset,
                          size: CGSize(width: p.size.width * k, height: p.size.height * k),
                          opacity: min(p.opacity * o, 2), force: p.force, azimuth: p.azimuth,
                          altitude: p.altitude, secondaryScale: p.secondaryScale)
        }
        return PKStroke(ink: s.ink, path: PKStrokePath(controlPoints: pts, creationDate: s.path.creationDate),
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
        var sum = 0
        for i in stride(from: 3, to: buf.count, by: 4) { sum += Int(buf[i]) }
        alphaSum = sum / 255
        return n
    }
    static var alphaSum = 0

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

/// DEBUG only: snapshots of what the canvas shows on screen right at tool-up
/// ("live") and a second later ("settled"), with dark-pixel counts, to catch
/// a stroke that changes on screen after the pencil lifts.
enum CanvasProbe {
    private static var counter = 0
    /// RGBA pixels of the last "live" snapshot, compared with "settled".
    private static var livePixels: [UInt8] = []
    /// Brush id written on each line (set by the DEBUG brush sweep).
    static var label = ""
    static let settledNotification = Notification.Name("CanvasProbeSettled")

    static func snap(_ view: UIView, tag: String) {
        guard let dir = ProcessInfo.processInfo.environment["STROKE_DIAG_DIR"] else { return }
        if tag == "live" { counter += 1 }
        let img = UIGraphicsImageRenderer(bounds: view.bounds).image { _ in
            view.drawHierarchy(in: view.bounds, afterScreenUpdates: false)
        }
        var n = 0
        var buf: [UInt8] = []
        if let cg = img.cgImage {
            let w = cg.width, h = cg.height
            buf = [UInt8](repeating: 0, count: w * h * 4)
            if let ctx = CGContext(data: &buf, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                   space: CGColorSpaceCreateDeviceRGB(),
                                   bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
                for i in stride(from: 3, to: buf.count, by: 4) where buf[i] > 60 { n += 1 }
            }
        }
        var line = "canvas-\(counter)-\(tag): brush=\(label.isEmpty ? "-" : label) darkPixels=\(n)"
        if let canvas = view as? PKCanvasView {
            // Stroke count, and strokes left with hidden (invisible) live ink.
            let strokes = canvas.drawing.strokes
            line += " strokes=\(strokes.count) hidden=\(strokes.filter(\.hasHiddenInk).count)"
        }
        if tag == "live" {
            livePixels = buf
        } else if livePixels.count == buf.count {
            // A pixel "changed" when any channel moved by more than 48/255.
            var changed = 0
            for i in stride(from: 0, to: buf.count, by: 4) {
                for c in 0..<4 where abs(Int(buf[i + c]) - Int(livePixels[i + c])) > 48 {
                    changed += 1
                    break
                }
            }
            line += " changed=\(changed)"
        }
        line += "\n"
        let url = dir == "@temporary" ? FileManager.default.temporaryDirectory : URL(fileURLWithPath: dir)
        try? img.pngData()?.write(to: url.appendingPathComponent("canvas-\(counter)-\(tag).png"))
        let log = url.appendingPathComponent("canvas.txt")
        if let h = try? FileHandle(forWritingTo: log) { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close() }
        else { try? line.write(to: log, atomically: true, encoding: .utf8) }
        if tag == "settled" { NotificationCenter.default.post(name: settledNotification, object: nil) }
    }
}
#endif

#if DEBUG
import PencilKit
import UIKit

/// DEBUG-only QA aid for Shape Snap and Stroke Smoothing. Hand-drawn-like
/// (wobbly) strokes are run through the REAL finished-stroke pipeline
/// (`StrokeProcessing.snap` / `.smooth`) and drawn raw (grey) under the
/// result (black). Triggered by the `STROKE_LAB_PATH` environment variable;
/// never compiled into Release.
enum StrokeLabSheet {
    static func writeIfRequested() {
        guard let path = ProcessInfo.processInfo.environment["STROKE_LAB_PATH"] else { return }
        let cell = CGSize(width: 300, height: 260), cols = 4
        var cases: [(String, [CGPoint])] = []
        func wobble(_ pts: [CGPoint], seed: Double) -> [CGPoint] {
            pts.enumerated().map { i, p in
                let t = Double(i) / Double(max(pts.count, 1))
                return CGPoint(x: p.x + CGFloat(5 * sin(t * 17 + seed) + 2 * sin(t * 53 + seed * 2)),
                               y: p.y + CGFloat(5 * cos(t * 13 + seed) + 2 * cos(t * 61 + seed)))
            }
        }
        func loop(_ v: [CGPoint]) -> [CGPoint] { ShapeRecognizer.densify(v + [v[0]], spacing: 3) }
        let c = CGPoint(x: 150, y: 140)
        cases.append(("Circle", (0...140).map { i in
            let a = Double(i) / 140 * 2 * .pi * 1.04
            return CGPoint(x: c.x + 90 * cos(a), y: c.y + 90 * sin(a)) }))
        cases.append(("Ellipse", (0...140).map { i in
            let a = Double(i) / 140 * 2 * .pi * 1.03
            return CGPoint(x: c.x + 120 * cos(a), y: c.y + 60 * sin(a)) }))
        cases.append(("Rectangle", loop([CGPoint(x: 40, y: 70), CGPoint(x: 260, y: 70),
                                         CGPoint(x: 260, y: 210), CGPoint(x: 40, y: 210)])))
        cases.append(("Square", loop([CGPoint(x: 70, y: 50), CGPoint(x: 230, y: 50),
                                      CGPoint(x: 230, y: 210), CGPoint(x: 70, y: 210)])))
        cases.append(("Triangle", loop([CGPoint(x: 150, y: 40), CGPoint(x: 260, y: 220), CGPoint(x: 40, y: 220)])))
        cases.append(("Pentagon", loop((0..<5).map { i -> CGPoint in
            let a = Double(i) * 2 * .pi / 5 - .pi / 2
            return CGPoint(x: c.x + 100 * cos(a), y: c.y + 100 * sin(a)) })))
        cases.append(("Line", ShapeRecognizer.densify([CGPoint(x: 30, y: 200), CGPoint(x: 270, y: 80)], spacing: 3)))
        cases.append(("Arc", (0...100).map { i in
            let a = .pi + Double(i) / 100 * .pi
            return CGPoint(x: c.x + 110 * cos(a), y: c.y + 40 + 110 * sin(a)) }))

        let smoothingRows = [0.0, 0.5, 1.0]
        let rows = (cases.count + cols - 1) / cols + 1
        let size = CGSize(width: cell.width * CGFloat(cols), height: cell.height * CGFloat(rows))
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let label: [NSAttributedString.Key: Any] = [.font: UIFont.boldSystemFont(ofSize: 15), .foregroundColor: UIColor.darkGray]
        let ink = PKInkingTool(.pen, color: .black, width: 6).ink
        let grey = PKInkingTool(.pen, color: UIColor(white: 0.75, alpha: 1), width: 4).ink
        func stroke(_ pts: [CGPoint], _ ink: PKInk, w: CGFloat) -> PKStroke {
            let cps = pts.enumerated().map { i, p in
                PKStrokePoint(location: p, timeOffset: Double(i) / 120, size: CGSize(width: w, height: w),
                              opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
            }
            return PKStroke(ink: ink, path: PKStrokePath(controlPoints: cps, creationDate: Date()))
        }
        let img = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            UIColor.white.setFill(); ctx.fill(CGRect(origin: .zero, size: size))
            for (i, item) in cases.enumerated() {
                let o = CGPoint(x: CGFloat(i % cols) * cell.width, y: CGFloat(i / cols) * cell.height)
                let raw = wobble(item.1, seed: Double(i))
                let shifted = raw.map { CGPoint(x: $0.x + o.x, y: $0.y + o.y) }
                let source = stroke(shifted, ink, w: 6)
                let result = StrokeProcessing.snap(source)
                let title = "\(item.0) → \(result?.1.title ?? "no snap")"
                (title as NSString).draw(at: CGPoint(x: o.x + 8, y: o.y + 6), withAttributes: label)
                var strokes = [stroke(shifted, grey, w: 4)]
                if let r = result { strokes.append(r.0) }
                LayerCompositor.renderDrawing(PKDrawing(strokes: strokes), rect: CGRect(origin: .zero, size: size), scale: 1)
                    .draw(in: CGRect(origin: .zero, size: size))
                UIColor(white: 0.9, alpha: 1).setStroke(); ctx.stroke(CGRect(origin: o, size: cell))
            }
            // Smoothing row: the same jittery scribble at 0 / 50 / 100 %.
            let y0 = CGFloat(rows - 1) * cell.height
            for (k, amount) in smoothingRows.enumerated() {
                let o = CGPoint(x: CGFloat(k) * cell.width, y: y0)
                let pts = (0...120).map { i -> CGPoint in
                    let t = CGFloat(i) / 120
                    return CGPoint(x: o.x + 30 + t * 240,
                                   y: o.y + 140 + 50 * sin(t * 6) + CGFloat(6 * sin(Double(i) * 1.7)) + CGFloat(4 * cos(Double(i) * 2.9)))
                }
                let s = StrokeProcessing.smooth(stroke(pts, ink, w: 5), amount: amount, taper: amount > 0.9 ? 0.6 : 0)
                let title = amount > 0.9 ? "Smoothing 100% + taper" : "Smoothing \(Int(amount * 100))%"
                (title as NSString).draw(at: CGPoint(x: o.x + 8, y: o.y + 6), withAttributes: label)
                LayerCompositor.renderDrawing(PKDrawing(strokes: [s]), rect: CGRect(origin: .zero, size: size), scale: 1)
                    .draw(in: CGRect(origin: .zero, size: size))
                UIColor(white: 0.9, alpha: 1).setStroke(); ctx.stroke(CGRect(origin: o, size: cell))
            }
        }
        try? img.pngData()?.write(to: URL(fileURLWithPath: path))
    }
}
#endif

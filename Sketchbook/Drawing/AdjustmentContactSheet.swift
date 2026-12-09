#if DEBUG
import UIKit

/// DEBUG-only QA aid: applies every adjustment (and every mode of it) to a
/// sample layer and writes one labelled PNG grid, so a broken filter is
/// obvious at a glance. Launch with `ADJUST_SHEET_PATH=<png>`.
enum AdjustmentContactSheet {
    @MainActor
    static func writeIfRequested() {
        guard let path = ProcessInfo.processInfo.environment["ADJUST_SHEET_PATH"] else { return }
        let sample = sampleLayer(CGSize(width: 480, height: 360))
        var cells: [(String, UIImage)] = [("Original", sample)]
        for adj in SketchAdjustment.allCases {
            let modes = adj.parameters.first { $0.options != nil && $0.key != "reverse" }
            let count = modes?.options?.count ?? 1
            for m in 0..<count {
                var p = adj.defaultParams
                if let modes { p[modes.key] = Double(m) }
                if adj == .liquify { p["strength"] = 0.7 }
                if adj == .colorBalance { p["cr"] = 0.9; p["yb"] = -0.6 }
                if adj == .curves { p["midtones"] = 0.2; p["shadows"] = -0.1 }
                if adj == .gradientMap || adj == .gradientFill {
                    for (gi, g) in [SketchGradient.presets[0], SketchGradient.presets[6]].enumerated() where m == 0 || gi == 0 {
                        let img = AdjustmentEngine.apply(adj, to: sample, params: p, gradient: g, pixelScale: 480 / 2048)
                        cells.append(("\(adj.title) · \(modes?.options?[m] ?? "") \(g.name)", img))
                    }
                    continue
                }
                let img = AdjustmentEngine.apply(adj, to: sample, params: p, pixelScale: 480 / 2048)
                cells.append(("\(adj.title)\(modes.map { " · \($0.options![m])" } ?? "")", img))
            }
        }
        let cols = 6, cw: CGFloat = 330, ch: CGFloat = 270
        let rows = (cells.count + cols - 1) / cols
        let size = CGSize(width: cw * CGFloat(cols), height: ch * CGFloat(rows))
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let sheet = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            UIColor(white: 0.93, alpha: 1).setFill(); ctx.fill(CGRect(origin: .zero, size: size))
            for (i, (name, img)) in cells.enumerated() {
                let o = CGPoint(x: CGFloat(i % cols) * cw, y: CGFloat(i / cols) * ch)
                let r = CGRect(x: o.x + 8, y: o.y + 22, width: cw - 16, height: (cw - 16) * 0.75)
                UIColor.white.setFill(); ctx.fill(r)
                img.draw(in: r)
                (name as NSString).draw(at: CGPoint(x: o.x + 8, y: o.y + 3),
                                        withAttributes: [.font: UIFont.systemFont(ofSize: 13, weight: .semibold)])
            }
        }
        try? sheet.pngData()?.write(to: URL(fileURLWithPath: path))
    }

    /// Transparent layer with colourful shapes, a gradient and line work.
    private static func sampleLayer(_ s: CGSize) -> UIImage {
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: s, format: format).image { ctx in
            let c = ctx.cgContext
            let colors = [UIColor.systemRed, .systemOrange, .systemYellow, .systemGreen, .systemBlue, .systemPurple]
            for (i, col) in colors.enumerated() {
                col.setFill()
                c.fillEllipse(in: CGRect(x: 30 + CGFloat(i) * 70, y: 40 + CGFloat(i % 2) * 40, width: 90, height: 90))
            }
            let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                  colors: [UIColor.black.cgColor, UIColor.white.cgColor] as CFArray, locations: [0, 1])!
            c.saveGState()
            c.clip(to: CGRect(x: 30, y: 200, width: 420, height: 60))
            c.drawLinearGradient(grad, start: CGPoint(x: 30, y: 0), end: CGPoint(x: 450, y: 0), options: [])
            c.restoreGState()
            UIColor.black.setStroke()
            c.setLineWidth(4)
            for i in 0..<8 {
                c.move(to: CGPoint(x: 30 + CGFloat(i) * 55, y: 290))
                c.addLine(to: CGPoint(x: 60 + CGFloat(i) * 55, y: 340))
            }
            c.strokePath()
        }
    }
}
#endif

#if DEBUG
import UIKit

/// DEBUG-only: the smudge tool on test art. Each row smudges the same art
/// (colour bands + thin lines on a transparent layer, shown over white):
/// strength 20 / 50 / 80 / 100 % at full pressure, then light pressure,
/// a small and a large tip, and Alpha Lock. Each row also reports the time
/// the strokes took. Launch with `SMUDGE_SHEET_PATH=<png>` (SIMCTL_CHILD_
/// prefix via simctl).
enum SmudgeContactSheet {
    static func writeIfRequested() {
        guard let path = ProcessInfo.processInfo.environment["SMUDGE_SHEET_PATH"] else { return }
        let cell = CGSize(width: 560, height: 140)
        let rows: [(String, SmudgeSettings, CGFloat, Bool)] = [
            ("strength 20%", SmudgeSettings(size: 40, strength: 0.2), 1, false),
            ("strength 50%", SmudgeSettings(size: 40, strength: 0.5), 1, false),
            ("strength 80%", SmudgeSettings(size: 40, strength: 0.8), 1, false),
            ("strength 100%", SmudgeSettings(size: 40, strength: 1.0), 1, false),
            ("light pressure 70%", SmudgeSettings(size: 40, strength: 0.7), 0.15, false),
            ("small tip 12", SmudgeSettings(size: 12, strength: 0.7), 1, false),
            ("large tip 100", SmudgeSettings(size: 100, strength: 0.7), 1, false),
            ("alpha lock 80%", SmudgeSettings(size: 40, strength: 0.8), 1, true),
        ]
        let art = testArt(cell)
        let sheet = CGSize(width: cell.width, height: cell.height * CGFloat(rows.count + 1))
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let img = UIGraphicsImageRenderer(size: sheet, format: format).image { ctx in
            UIColor.white.setFill(); ctx.fill(CGRect(origin: .zero, size: sheet))
            art.draw(at: .zero)
            label("original", at: .zero)
            for (i, row) in rows.enumerated() {
                guard let cg = art.cgImage,
                      let s = SmudgeSession(image: cg, canvasSize: cell, layerID: UUID(),
                                            settings: row.1, alphaLocked: row.3) else { continue }
                let t0 = CACurrentMediaTime()
                // Three strokes: left→right through the bands, a wave, and a
                // vertical pull across the lines.
                stroke(s, from: CGPoint(x: 20, y: 40), to: CGPoint(x: 540, y: 40), pressure: row.2)
                var p = CGPoint(x: 20, y: 95)
                s.begin(at: p, pressure: row.2)
                for k in 1...260 {
                    p = CGPoint(x: 20 + CGFloat(k) * 2, y: 95 + sin(CGFloat(k) / 14) * 18)
                    s.move(to: p, pressure: row.2)
                }
                stroke(s, from: CGPoint(x: 470, y: 10), to: CGPoint(x: 470, y: 130), pressure: row.2)
                let ms = (CACurrentMediaTime() - t0) * 1000
                let y = cell.height * CGFloat(i + 1)
                if let out = s.makeImage() {
                    UIImage(cgImage: out).draw(in: CGRect(x: 0, y: y, width: cell.width, height: cell.height))
                }
                label(String(format: "%@  (%.0f ms)", row.0, ms), at: CGPoint(x: 0, y: y))
            }
        }
        try? img.pngData()?.write(to: URL(fileURLWithPath: path))
    }

    private static func stroke(_ s: SmudgeSession, from a: CGPoint, to b: CGPoint, pressure: CGFloat) {
        s.begin(at: a, pressure: pressure)
        for k in 1...60 {
            let t = CGFloat(k) / 60
            s.move(to: CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t), pressure: pressure)
        }
    }

    /// Colour bands with gaps (transparent) and thin dark lines.
    private static func testArt(_ size: CGSize) -> UIImage {
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let colors: [UIColor] = [.systemRed, .systemOrange, .systemYellow, .systemGreen, .systemBlue, .systemPurple]
            for (i, c) in colors.enumerated() {
                c.setFill()
                ctx.fill(CGRect(x: 30 + CGFloat(i) * 70, y: 20, width: 50, height: 100))
            }
            UIColor.black.setStroke()
            for k in 0..<5 {
                let path = UIBezierPath()
                path.move(to: CGPoint(x: 445 + CGFloat(k) * 12, y: 15))
                path.addLine(to: CGPoint(x: 445 + CGFloat(k) * 12, y: 125))
                path.lineWidth = 2
                path.stroke()
            }
        }
    }

    private static func label(_ text: String, at p: CGPoint) {
        (text as NSString).draw(at: CGPoint(x: p.x + 4, y: p.y + 2), withAttributes: [
            .font: UIFont.monospacedSystemFont(ofSize: 11, weight: .semibold),
            .foregroundColor: UIColor.darkGray,
        ])
    }
}
#endif

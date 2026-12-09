#if DEBUG
import PencilKit
import UIKit

/// DEBUG-only QA aid: renders every brush's preview stroke into one PNG so a
/// broken (blank) brush is obvious at a glance. Triggered by launching with
/// the `BRUSH_SHEET_PATH` environment variable; never compiled into Release.
enum BrushContactSheet {
    static func writeIfRequested() {
        guard let path = ProcessInfo.processInfo.environment["BRUSH_SHEET_PATH"] else { return }
        let brushes = BrushType.allCases
        let cell = CGSize(width: 420, height: 70), cols = 4
        let grades = PencilGrade.allCases
        let rows = (brushes.count + cols - 1) / cols + 1 + (grades.count + cols - 1) / cols
        let size = CGSize(width: cell.width * CGFloat(cols), height: cell.height * CGFloat(rows))
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let img = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            UIColor.white.setFill(); ctx.fill(CGRect(origin: .zero, size: size))
            for (i, b) in brushes.enumerated() {
                let o = CGPoint(x: CGFloat(i % cols) * cell.width, y: CGFloat(i / cols) * cell.height)
                (b.category.rawValue + " · " + b.title as NSString).draw(
                    at: CGPoint(x: o.x + 6, y: o.y + 2),
                    withAttributes: [.font: UIFont.systemFont(ofSize: 12), .foregroundColor: UIColor.gray])
                let preview = BrushPreviewRenderer.image(for: b, color: .black,
                                                         size: CGSize(width: cell.width - 12, height: 50))
                let st = BrushPreviewRenderer.lastStats
                ("\(st.0) strokes \(Int(st.1.minX)),\(Int(st.1.minY)) \(Int(st.1.width))x\(Int(st.1.height))" as NSString)
                    .draw(at: CGPoint(x: o.x + 220, y: o.y + 2),
                          withAttributes: [.font: UIFont.systemFont(ofSize: 11), .foregroundColor: UIColor.red])
                print("BRUSH \(b.rawValue) strokes=\(st.0) bounds=\(st.1)")
                preview.draw(in: CGRect(x: o.x + 6, y: o.y + 18, width: cell.width - 12, height: 50))
                UIColor(white: 0.9, alpha: 1).setStroke()
                ctx.stroke(CGRect(origin: o, size: cell))
            }
        }
        // Pencil grades (real pencil ink at each grade's width/darkness).
        let gradeImg = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            img.draw(at: .zero)
            let top = CGFloat((brushes.count + cols - 1) / cols + 1) * cell.height
            for (i, g) in grades.enumerated() {
                let o = CGPoint(x: CGFloat(i % cols) * cell.width, y: top + CGFloat(i / cols) * cell.height)
                ("Pencil " + g.title + " · \(g.pointWidth)pt slider \(Int(g.width))" as NSString).draw(
                    at: CGPoint(x: o.x + 6, y: o.y + 2),
                    withAttributes: [.font: UIFont.systemFont(ofSize: 12), .foregroundColor: UIColor.gray])
                BrushPreviewRenderer.image(for: .pencil, color: UIColor(g.color),
                                           size: CGSize(width: cell.width - 12, height: 50),
                                           pointWidth: g.pointWidth)
                    .draw(in: CGRect(x: o.x + 6, y: o.y + 18, width: cell.width - 12, height: 50))
            }
        }
        try? gradeImg.pngData()?.write(to: URL(fileURLWithPath: path))
    }
}
#endif

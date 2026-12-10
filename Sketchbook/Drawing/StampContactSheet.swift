#if DEBUG
import PencilKit
import SwiftUI
import UIKit

/// DEBUG-only: every particle shape, large and translucent, drawn as the
/// live preview shows it (left) and as it is baked into the layer (right,
/// rendered from the PencilKit strokes). The two must match. Launch with
/// `STAMP_SHEET_PATH=<png>` (SIMCTL_CHILD_ prefix via simctl).
enum StampContactSheet {
    static func writeIfRequested() {
        guard let path = ProcessInfo.processInfo.environment["STAMP_SHEET_PATH"] else { return }
        let shapes = StampStyle.Shape.allCases
        let cell: CGFloat = 90, cols = 2
        let size = CGSize(width: cell * CGFloat(shapes.count), height: cell * CGFloat(cols))
        let scale: CGFloat = 2
        var particles: [StampParticle] = []
        for (i, shape) in shapes.enumerated() {
            particles.append(StampParticle(shape: shape,
                                           center: CGPoint(x: cell * (CGFloat(i) + 0.5), y: cell * 0.5),
                                           size: 60, rotation: 0.2,
                                           color: UIColor.systemIndigo.withAlphaComponent(0.6)))
        }
        let prepared = StampEngine.prepared(particles, pixelScale: scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = scale
        let img = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            UIColor.white.setFill(); ctx.fill(CGRect(origin: .zero, size: size))
            // Row 1: the old flat SwiftUI preview.
            let flat = ImageRenderer(content: Canvas { gc, _ in
                for p in particles { StampEngine.draw(p, in: &gc, scale: 1) }
            }.frame(width: size.width, height: cell))
            flat.scale = scale
            flat.uiImage?.draw(at: .zero)
            // Row 2: the baked strokes (what the preview now shows, too).
            for p in prepared {
                guard let image = p.preview else { continue }
                image.draw(in: p.previewRect.offsetBy(dx: 0, dy: cell))
            }
        }
        try? img.pngData()?.write(to: URL(fileURLWithPath: path))
    }
}
#endif

import UIKit

/// Reads pixel colours from a composited snapshot of the artwork (eyedropper).
/// The snapshot is decoded once into an RGBA buffer when sampling starts, so
/// moving the loupe is just an array lookup.
final class ColorSampler {
    private let width: Int
    private let height: Int
    private var pixels: [UInt8]
    /// Canvas points per pixel column (snapshot may be rendered at any scale).
    private let scaleX: CGFloat
    private let scaleY: CGFloat

    private let profile: RGBProfile

    init?(image: UIImage, canvasSize: CGSize, profile: RGBProfile = .sRGB) {
        self.profile = profile
        guard let cg = image.cgImage else { return nil }
        width = cg.width
        height = cg.height
        pixels = [UInt8](repeating: 0, count: width * height * 4)
        guard let ctx = CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8,
                                  bytesPerRow: width * 4, space: profile.space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
        scaleX = CGFloat(width) / max(canvasSize.width, 1)
        scaleY = CGFloat(height) / max(canvasSize.height, 1)
    }

    /// Colour under `point` (canvas coordinates), averaged over a 3×3 patch
    /// so anti-aliased edges don't return a half-blended fringe pixel.
    func color(at point: CGPoint) -> UIColor? {
        let cx = Int(point.x * scaleX), cy = Int(point.y * scaleY)
        guard cx >= 0, cy >= 0, cx < width, cy < height else { return nil }
        var r = 0, g = 0, b = 0, a = 0, n = 0
        for y in max(cy - 1, 0)...min(cy + 1, height - 1) {
            for x in max(cx - 1, 0)...min(cx + 1, width - 1) {
                let i = (y * width + x) * 4
                r += Int(pixels[i]); g += Int(pixels[i + 1]); b += Int(pixels[i + 2]); a += Int(pixels[i + 3])
                n += 1
            }
        }
        guard n > 0 else { return nil }
        let alpha = CGFloat(a) / CGFloat(n) / 255
        guard alpha > 0.001 else { return .white }
        // Un-premultiply.
        func c(_ v: Int) -> CGFloat { min(1, CGFloat(v) / CGFloat(n) / 255 / alpha) }
        return profile.paint(UIColor(red: c(r), green: c(g), blue: c(b), alpha: 1))
    }
}

/// Live eyedropper sample shown in the loupe.
struct EyedropperState: Equatable {
    var point: CGPoint
    var color: UIColor
    var previous: UIColor
}

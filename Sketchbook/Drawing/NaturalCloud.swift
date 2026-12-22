import PencilKit
import UIKit

enum NaturalCloud {
    static let density = 0.65
    static let softness = 0.75

    /// A fixed number of editable paths, even for long strokes. Each path
    /// wanders independently, from broad crayon lobes to thin pencil wisps.
    static func render(_ stroke: PKStroke, density: Double, softness: Double) -> [PKStroke] {
        guard let start = stroke.path.first else { return [] }
        var points = StrokeEffects.samples(stroke)
        if points.count < 2 {
            let location = start.location.applying(stroke.transform)
            points = [CGFloat(-0.05), CGFloat(0.05)].map { offset in
                PKStrokePoint(location: CGPoint(x: location.x + offset, y: location.y),
                              timeOffset: start.timeOffset, size: start.size, opacity: start.opacity,
                              force: start.force, azimuth: start.azimuth, altitude: start.altitude)
            }
        }
        let first = points[0]
        let soft = CGFloat(min(1, max(0, softness)))
        let strength = CGFloat(min(1, max(0, density)))
        let seed = StrokeRandom.seed(for: first.location)
        // Measure travel in local brush diameters so larger brushes produce
        // larger billows, independent of drawing speed.
        var travel: CGFloat = 0
        var previous = first.location
        let distances = points.map { p -> CGFloat in
            travel += hypot(p.location.x - previous.x, p.location.y - previous.y) / max(1, p.size.width)
            previous = p.location
            return travel
        }

        return (0..<16).map { i -> PKStroke in
            let radius = sqrt(CGFloat(i) / 16)
            let angle = CGFloat(i) * 2.399963 + CGFloat(seed % 628) / 100
            let dx = cos(angle), dy = sin(angle)
            let scale: CGFloat = i < 4 ? 0.84 : (i < 10 ? 0.51 : 0.31)
            let falloff = 1 - soft * radius * 0.85
            let alpha = (0.025 + 0.23 * strength) * falloff
            let ink = PKInk(i < 10 ? .crayon : .pencil, color: stroke.ink.color.multiplyingAlpha(alpha))
            let key = seed &+ UInt64(i) &* 97
            let path = points.enumerated().map { index, p -> PKStrokePoint in
                let t = distances[index] / scale
                let lobe = noise(t, key)
                let grain = noise(t * 3.7, key &+ 31)
                let width = max(1, p.size.width)
                let offset = width * radius * (0.28 + 0.19 * soft + 0.13 * lobe)
                let drift = width * (0.09 * grain + 0.1 * lobe)
                let x = p.location.x + dx * offset - dy * drift
                let y = p.location.y + dy * offset + dx * drift
                let size = max(0.5, width * scale * (1 + 0.32 * lobe + 0.18 * grain))
                let opacity = p.opacity * (0.65 + 0.22 * lobe + 0.13 * grain)
                return PKStrokePoint(location: CGPoint(x: x, y: y), timeOffset: p.timeOffset,
                                     size: CGSize(width: size, height: size), opacity: opacity,
                                     force: p.force, azimuth: p.azimuth, altitude: p.altitude,
                                     secondaryScale: 1 / size)
            }
            return PKStroke.rebuilt(ink: ink, points: path, creationDate: stroke.path.creationDate)
        }
    }

    // Smooth value noise indexed by distance. Extending a live stroke never
    // changes the random sequence of the other paths.
    private static func noise(_ t: CGFloat, _ key: UInt64) -> CGFloat {
        func value(_ cell: UInt64) -> CGFloat {
            let x = StrokeRandom.Generator.mix(key &+ cell &* 0x9E3779B97F4A7C15)
            return CGFloat(x >> 40) / 8388608 - 1
        }
        let cell = UInt64(t)
        let f = t - CGFloat(cell)
        let a = value(cell)
        return a + (value(cell + 1) - a) * f * f * (3 - 2 * f)
    }
}

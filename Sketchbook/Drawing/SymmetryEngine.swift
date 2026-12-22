import Foundation
import PencilKit

enum SymmetryMode: String, CaseIterable, Codable, Identifiable {
    case off
    case vertical    // mirror left/right
    case horizontal  // mirror top/bottom
    case quad        // mirror both axes (4-way kaleidoscope)

    case radial8, radial12, radial16

    var sectors: Int {
        switch self {
        case .radial8: return 8
        case .radial12: return 12
        case .radial16: return 16
        default: return 0
        }
    }

    var id: String { rawValue }
    var title: String {
        switch self {
        case .off: return "Off"
        case .vertical: return "Vertical"
        case .horizontal: return "Horizontal"
        case .quad: return "Quad"
        case .radial8, .radial12, .radial16: return "Radial · \(sectors)-way"
        }
    }
    var systemImage: String {
        switch self {
        case .off: return "circle.slash"
        case .vertical: return "rectangle.split.2x1"
        case .horizontal: return "rectangle.split.1x2"
        case .quad: return "rectangle.split.2x2"
        case .radial8, .radial12, .radial16: return "circle.hexagongrid"
        }
    }
}

/// Produces mirrored copies of freshly drawn strokes for live symmetry guides.
enum SymmetryEngine {
    static func mirror(strokes: [PKStroke], mode: SymmetryMode, canvasSize: CGSize) -> [PKStroke] {
        let cx = canvasSize.width / 2
        let cy = canvasSize.height / 2
        if mode.sectors > 0 {
            // The canvas already holds the original at angle zero.
            return (1..<mode.sectors).flatMap { i -> [PKStroke] in
                let angle = 2 * CGFloat.pi * CGFloat(i) / CGFloat(mode.sectors)
                let turn = CGAffineTransform(translationX: cx, y: cy)
                    .rotated(by: angle).translatedBy(x: -cx, y: -cy)
                return strokes.map { transformed($0, by: turn) }
            }
        }
        let mirrorX = CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: 2 * cx, ty: 0)
        let mirrorY = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: 2 * cy)
        let mirrorXY = mirrorX.concatenating(mirrorY)

        var result: [PKStroke] = []
        for stroke in strokes {
            switch mode {
            case .off, .radial8, .radial12, .radial16:
                break
            case .vertical:
                result.append(transformed(stroke, by: mirrorX))
            case .horizontal:
                result.append(transformed(stroke, by: mirrorY))
            case .quad:
                result.append(transformed(stroke, by: mirrorX))
                result.append(transformed(stroke, by: mirrorY))
                result.append(transformed(stroke, by: mirrorXY))
            }
        }
        return result
    }

    private static func transformed(_ stroke: PKStroke, by t: CGAffineTransform) -> PKStroke {
        var copy = stroke
        copy.transform = stroke.transform.concatenating(t)
        return copy
    }
}

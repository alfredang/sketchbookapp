import SwiftUI

/// Graphite pencil hardness grades. Harder (H) leaves a lighter, thinner line;
/// softer (B) leaves a darker, broader line. Selecting a grade configures the
/// pencil ink with the matching darkness and width.
enum PencilGrade: String, CaseIterable, Identifiable, Codable {
    case h2, h, hb, b2, b4, b6

    var id: String { rawValue }

    var title: String {
        switch self {
        case .h2: return "2H"
        case .h:  return "H"
        case .hb: return "HB"
        case .b2: return "2B"
        case .b4: return "4B"
        case .b6: return "6B"
        }
    }

    /// Actual stroke width on the canvas, in points: hard grades are fine,
    /// soft grades broad. PencilKit's pencil ink can't draw below 2.4 pt
    /// (`validWidthRange` 2.4…16), so the grades are spread above that.
    var pointWidth: CGFloat {
        switch self {
        case .h2: return 2.5
        case .h:  return 3.1
        case .hb: return 3.9
        case .b2: return 5.2
        case .b4: return 7
        case .b6: return 9.5
        }
    }

    /// The size-slider value that gives `pointWidth` with the pencil brush
    /// (the slider maps onto the brush's own size range).
    var width: CGFloat { BrushType.pencil.nominalSize(forPoints: pointWidth) }

    /// Graphite darkness as a white level (0 = black, 1 = white). PencilKit's
    /// pencil ink already lightens with grain and pressure, so even 2H must
    /// start well below mid-grey to stay visible.
    var graphiteWhite: Double {
        switch self {
        case .h2: return 0.42
        case .h:  return 0.32
        case .hb: return 0.22
        case .b2: return 0.12
        case .b4: return 0.05
        case .b6: return 0.0
        }
    }

    var color: Color { Color(white: graphiteWhite) }
}

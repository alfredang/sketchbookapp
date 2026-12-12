import SwiftUI

/// Sidebar preview for smudge strength: a dab of the current colour pulled
/// into a tail whose length follows the strength.
struct SmudgeStrengthPreview: View {
    var strength: Double
    var color: Color

    var body: some View {
        GeometryReader { geo in
            let h = geo.size.height
            let tail = max(h * 0.6, geo.size.width * strength)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(LinearGradient(colors: [color, color.opacity(0)],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: tail, height: h * 0.7)
                Circle().fill(color).frame(width: h * 0.7, height: h * 0.7)
            }
            .frame(width: geo.size.width, height: h, alignment: .leading)
        }
        .accessibilityHidden(true)
    }
}

import SwiftUI
import UIKit

/// Brand design tokens. Reference these everywhere instead of raw `Color` literals
/// so a re-theme is a one-file change (see mobile-ios-design skill).
enum Theme {
    // LahLah Video palette. Use ink on ember fills and emberInk for text.
    static let primary = Color(hex: "#E8743B")
    static let onEmber = Color(hex: "#1A1A1E")
    static let emberInk = dyn(light: "#AD4B1A", dark: "#F7A077")
    static let secondary = emberInk
    static let highlight = Color(hex: "#EE8450")
    static let background = dyn(light: "#F1F1F3", dark: "#141417")
    static let surface = dyn(light: "#FFFFFF", dark: "#1F1F23")
    static let ink = dyn(light: "#1A1A1E", dark: "#F2F2F4")
    static let mutedInk = dyn(light: "#66666F", dark: "#A3A3AD")
    static let cornerRadius: CGFloat = 18

    private static func dyn(light: String, dark: String) -> Color {
        Color(uiColor: UIColor { trait in
            UIColor(hex: trait.userInterfaceStyle == .dark ? dark : light)
        })
    }
}

/// Reusable elevated card surface modifier.
struct AppCard: ViewModifier {
    var padding: CGFloat = 16
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
            .shadow(color: Color.black.opacity(0.08), radius: 10, x: 0, y: 4)
    }
}

extension View {
    func appCard(padding: CGFloat = 16) -> some View { modifier(AppCard(padding: padding)) }
}

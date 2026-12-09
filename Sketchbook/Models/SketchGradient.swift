import SwiftUI
import UIKit

/// A multi-stop colour gradient (Procreate's Gradient Library: 2 to 12 colour
/// points; the left end maps to shadows, the right end to highlights).
struct SketchGradient: Codable, Identifiable, Hashable {
    struct Stop: Codable, Hashable {
        var location: Double   // 0…1
        var hex: String
        var color: UIColor { UIColor(hex: hex) }
    }

    var id = UUID()
    var name: String
    var stops: [Stop]
    var isCustom = false

    static let maxStops = 12

    var sortedStops: [Stop] { stops.sorted { $0.location < $1.location } }

    /// Colour at `t` (0…1), interpolated in RGB between the nearest stops.
    func color(at t: Double) -> UIColor {
        let s = sortedStops
        guard let first = s.first, let last = s.last else { return .black }
        if t <= first.location { return first.color }
        if t >= last.location { return last.color }
        for i in 1..<s.count where t <= s[i].location {
            let a = s[i - 1], b = s[i]
            let f = CGFloat((t - a.location) / max(b.location - a.location, 0.0001))
            var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
            var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
            a.color.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
            b.color.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
            return UIColor(red: r1 + (r2 - r1) * f, green: g1 + (g2 - g1) * f,
                           blue: b1 + (b2 - b1) * f, alpha: a1 + (a2 - a1) * f)
        }
        return last.color
    }

    /// SwiftUI gradient for swatches and the editor bar.
    var linear: LinearGradient {
        LinearGradient(stops: sortedStops.map { .init(color: Color(uiColor: $0.color), location: $0.location) },
                       startPoint: .leading, endPoint: .trailing)
    }

    /// 256×1 lookup strip (for Core Image colour mapping).
    func lookupImage(width: Int = 256) -> CGImage? {
        var px = [UInt8](repeating: 0, count: width * 4)
        for x in 0..<width {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            color(at: Double(x) / Double(width - 1)).getRed(&r, green: &g, blue: &b, alpha: &a)
            px[x * 4] = UInt8(max(0, min(255, r * 255)))
            px[x * 4 + 1] = UInt8(max(0, min(255, g * 255)))
            px[x * 4 + 2] = UInt8(max(0, min(255, b * 255)))
            px[x * 4 + 3] = 255
        }
        guard let provider = CGDataProvider(data: Data(px) as CFData) else { return nil }
        return CGImage(width: width, height: 1, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    private static func make(_ name: String, _ hexes: [String]) -> SketchGradient {
        let n = Double(max(hexes.count - 1, 1))
        return SketchGradient(name: name, stops: hexes.enumerated().map { Stop(location: Double($0.offset) / n, hex: $0.element) })
    }

    /// Built-in library, dark → light so each maps shadows to highlights.
    static let presets: [SketchGradient] = [
        make("Sunset", ["#2A0845", "#8E2DE2", "#F2546B", "#FFB347", "#FFF3B0"]),
        make("Mystic", ["#0B0221", "#3A0CA3", "#7209B7", "#F72585", "#FFD6E8"]),
        make("Noir", ["#000000", "#2B2B2B", "#8A8A8A", "#FFFFFF"]),
        make("Venice", ["#0B1D3A", "#145C7A", "#2EC4B6", "#F6D186", "#FFF8E7"]),
        make("Moonlight", ["#030B26", "#1B3B6F", "#5C7FB8", "#C9DAF8"]),
        make("Ocean", ["#001427", "#00507A", "#00A6A6", "#7AF0E6"]),
        make("Neon", ["#12002E", "#6A00F4", "#00E5FF", "#E5FF00"]),
        make("Forest", ["#071A0E", "#1F5130", "#6A994E", "#D9ED92"]),
        make("Rose", ["#3D0814", "#9E2A2B", "#E5989B", "#FFE5EC"]),
        make("Copper", ["#1A0A00", "#6F2C00", "#C46A2F", "#F7C59F"]),
        make("Thermal", ["#000033", "#5B00A6", "#E6005C", "#FF8C00", "#FFF200", "#FFFFFF"]),
        make("Retro", ["#264653", "#2A9D8F", "#E9C46A", "#F4A261", "#E76F51"]),
        make("Aurora", ["#06142E", "#1B998B", "#9DF7E5", "#C77DFF", "#F2E9FF"]),
        make("Peach", ["#4A1C1C", "#E07A5F", "#F2CC8F", "#FFF1E6"]),
        make("Sepia", ["#2B1708", "#704214", "#C8A27A", "#F6EBD9"]),
        make("Ice", ["#0A1A2F", "#3A6EA5", "#A9D6E5", "#FFFFFF"]),
    ]
}

/// The Gradient Library: presets plus the user's own gradients (saved).
@MainActor
final class GradientLibrary: ObservableObject {
    static let shared = GradientLibrary()
    private let key = "customGradients.v1"

    @Published private(set) var custom: [SketchGradient] = []
    /// Index into `all` of the gradient last picked (shared by Gradient Map
    /// and Gradient Fill).
    @Published var selectedID: UUID?

    var all: [SketchGradient] { custom + SketchGradient.presets }

    var selected: SketchGradient {
        all.first { $0.id == selectedID } ?? SketchGradient.presets[0]
    }

    private init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode([SketchGradient].self, from: data) {
            custom = saved
        }
    }

    func save(_ g: SketchGradient) {
        var g = g
        g.isCustom = true
        if let i = custom.firstIndex(where: { $0.id == g.id }) { custom[i] = g } else { custom.insert(g, at: 0) }
        selectedID = g.id
        persist()
    }

    func delete(_ g: SketchGradient) {
        custom.removeAll { $0.id == g.id }
        if selectedID == g.id { selectedID = nil }
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(custom) { UserDefaults.standard.set(data, forKey: key) }
    }
}

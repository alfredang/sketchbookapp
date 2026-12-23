import UIKit

/// Units a canvas size can be given in. Physical units convert to pixels at
/// the spec's DPI.
enum CanvasUnit: String, Codable, CaseIterable, Identifiable {
    case px, inch, cm, mm

    var id: String { rawValue }

    var title: String {
        switch self {
        case .px: return "px"
        case .inch: return "in"
        case .cm: return "cm"
        case .mm: return "mm"
        }
    }

    /// Pixels for `value` of this unit at `dpi`.
    func pixels(_ value: Double, dpi: Double) -> Double {
        switch self {
        case .px: return value
        case .inch: return value * dpi
        case .cm: return value / 2.54 * dpi
        case .mm: return value / 25.4 * dpi
        }
    }
}

/// A canvas size: a built-in preset or one the user saved ("My Sizes").
/// The canvas is drawn in points with 1 pt = 1 output pixel, so the pixel
/// size is the canvas size.
struct CanvasSpec: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var width: Double
    var height: Double
    var unit: CanvasUnit = .px
    var dpi: Double = 300
    /// The layer cap chosen in Custom Size; nil = the most this device can
    /// hold at this size (`CanvasLimits.maxLayers`).
    var maxLayers: Int? = nil

    var pixelSize: CGSize {
        CGSize(width: unit.pixels(width, dpi: dpi).rounded(), height: unit.pixels(height, dpi: dpi).rounded())
    }

    /// The size with the requested orientation (squares stay as they are).
    func size(landscape: Bool) -> CGSize {
        let s = pixelSize
        guard s.width != s.height else { return s }
        return (s.width > s.height) == landscape ? s : CGSize(width: s.height, height: s.width)
    }

    var megapixels: Double { Double(pixelSize.width * pixelSize.height) / 1_000_000 }

    /// "210 × 297 mm" for print sizes, "2048 × 2048 px" otherwise.
    func dimensionText(landscape: Bool) -> String {
        let flip = size(landscape: landscape) != pixelSize
        let (w, h) = flip ? (height, width) : (width, height)
        return "\(Self.format(w)) × \(Self.format(h)) \(unit.title)"
    }

    func pixelText(landscape: Bool) -> String {
        let s = size(landscape: landscape)
        return "\(Int(s.width)) × \(Int(s.height)) px"
    }

    /// Up to two decimals, no trailing zeros: 210, 8.5, 6.63.
    static func format(_ v: Double) -> String {
        var t = String(format: "%.2f", v)
        while t.hasSuffix("0") { t.removeLast() }
        if t.hasSuffix(".") { t.removeLast() }
        return t
    }

    /// Why this size can't be created on this device, or nil when it can.
    var problem: String? { CanvasLimits.problem(for: pixelSize) }

    /// The layer cap for a sketch of this size on this device.
    var layerLimit: Int {
        let device = CanvasLimits.maxLayers(for: pixelSize)
        return min(maxLayers ?? device, device)
    }

    /// The printed size at the DPI: "7.67 × 10 in" (pixel sizes) or the
    /// pixels for print sizes.
    func printText(landscape: Bool) -> String {
        let s = size(landscape: landscape)
        return "\(Self.format(s.width / dpi)) × \(Self.format(s.height / dpi)) in"
    }
}

/// The largest canvas this device can edit safely. Every layer, fill and
/// filter works on full-size images (4 bytes a pixel), and a bucket fill
/// holds about four of them at once, so the limit follows the device's memory
/// (Procreate limits canvas size per device too).
enum CanvasLimits {
    static let minSide: CGFloat = 100
    static let maxSide: CGFloat = 8192

    static var maxPixels: Double {
        let gb = Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824
        switch gb {
        case 7.5...: return 26_000_000   // 8 GB and up: 5000 × 5000, 5760 × 3240
        case 5.5...: return 20_000_000   // 6 GB
        case 3.5...: return 16_800_000   // 4 GB: 4096 × 4096
        default: return 9_000_000
        }
    }

    static var maxMegapixelsText: String { String(format: "%.0f MP", maxPixels / 1_000_000) }

    static let minDPI: Double = 72
    static let maxDPI: Double = 1200
    static let maxLayerCount = 999

    /// Like Procreate: the most layers a canvas of this size can hold on this
    /// device, from a share of its memory (about a third) at 4 bytes a pixel.
    /// 2300 × 3000 on an 8 GB iPad gives 99.
    static func maxLayers(for size: CGSize) -> Int {
        let bytesPerLayer = max(Double(size.width * size.height) * 4, 1)
        let budget = Double(ProcessInfo.processInfo.physicalMemory) * 0.33
        return min(max(Int(budget / bytesPerLayer), 2), maxLayerCount)
    }

    static func problem(for size: CGSize) -> String? {
        if size.width < minSide || size.height < minSide { return "At least \(Int(minSide)) px each side" }
        if size.width > maxSide || size.height > maxSide { return "At most \(Int(maxSide)) px each side" }
        if Double(size.width * size.height) > maxPixels {
            return "Too large for this device (max \(maxMegapixelsText))"
        }
        return nil
    }
}

/// Groups of canvas sizes in the New Sketch sheet.
enum CanvasCategory: String, CaseIterable, Identifiable {
    case popular, print, social, video, large, mine

    var id: String { rawValue }

    var title: String {
        switch self {
        case .popular: return "Popular"
        case .print: return "Print"
        case .social: return "Social"
        case .video: return "Video"
        case .large: return "Large"
        case .mine: return "My Sizes"
        }
    }

    var presets: [CanvasSpec] {
        switch self {
        case .popular: return [CanvasPresets.screen, CanvasPresets.standard, CanvasPresets.square,
                               CanvasPresets.a4, CanvasPresets.hd]
        case .print: return CanvasPresets.print
        case .social: return CanvasPresets.social
        case .video: return CanvasPresets.video
        case .large: return CanvasPresets.large
        case .mine: return CustomCanvasStore.load()
        }
    }
}

enum CanvasWorkspace {
    static let gutter: CGFloat = 52
    static let barHeight: CGFloat = 44.5

    static func landscapePage(in window: CGSize) -> CGSize {
        CGSize(width: window.width - 2 * gutter, height: window.height - barHeight)
    }

    // Preserve the entire page. A side toolbar only helps if height limits fit.
    static func usesSideTools(in window: CGSize, page: CGSize) -> Bool {
        guard window.width > window.height, window.height >= 680, page.height > 0 else { return false }
        let space = landscapePage(in: window)
        let aspect = page.width / page.height
        let gain = min(space.width, window.height * aspect) - space.height * aspect
        return gain > 4
    }

    static func preset(screen: CGSize, scale: CGFloat) -> CanvasSpec {
        let page = landscapePage(in: CGSize(width: max(screen.width, screen.height),
                                            height: min(screen.width, screen.height)))
        return CanvasSpec(id: "workspace", name: "iPad Workspace",
                          width: (page.height * scale).rounded(), height: (page.width * scale).rounded())
    }
}

enum CanvasPresets {
    static var workspace: CanvasSpec {
        CanvasWorkspace.preset(screen: UIScreen.main.bounds.size, scale: UIScreen.main.scale)
    }

    /// This device's screen in pixels (portrait).
    static var screen: CanvasSpec {
        let b = UIScreen.main.nativeBounds
        return CanvasSpec(id: "screen", name: "Screen Size",
                          width: Double(min(b.width, b.height)), height: Double(max(b.width, b.height)))
    }

    /// The default (the size every sketch had before 1.11).
    static let standard = CanvasSpec(id: "standard", name: "Standard 3:4", width: 1536, height: 2048)
    static let square = CanvasSpec(id: "square", name: "Square", width: 2048, height: 2048)
    static let a4 = CanvasSpec(id: "a4", name: "A4", width: 210, height: 297, unit: .mm)
    static let hd = CanvasSpec(id: "hd", name: "HD 1080p", width: 1920, height: 1080)

    static let print: [CanvasSpec] = [
        CanvasSpec(id: "a5", name: "A5", width: 148, height: 210, unit: .mm),
        a4,
        CanvasSpec(id: "a3", name: "A3", width: 297, height: 420, unit: .mm),
        CanvasSpec(id: "letter", name: "US Letter", width: 8.5, height: 11, unit: .inch),
        CanvasSpec(id: "legal", name: "US Legal", width: 8.5, height: 14, unit: .inch),
        CanvasSpec(id: "tabloid", name: "Tabloid", width: 11, height: 17, unit: .inch),
        CanvasSpec(id: "photo4x6", name: "4 × 6 Photo", width: 4, height: 6, unit: .inch),
        CanvasSpec(id: "photo5x7", name: "5 × 7 Photo", width: 5, height: 7, unit: .inch),
        CanvasSpec(id: "photo8x10", name: "8 × 10 Photo", width: 8, height: 10, unit: .inch),
        CanvasSpec(id: "comic", name: "Comic Page", width: 6.625, height: 10.25, unit: .inch),
    ]

    // Social sizes at twice the posted size, so detail survives the upload.
    static let social: [CanvasSpec] = [
        CanvasSpec(id: "igSquare", name: "Instagram Square", width: 2160, height: 2160),
        CanvasSpec(id: "igPortrait", name: "Instagram Portrait 4:5", width: 2160, height: 2700),
        CanvasSpec(id: "igStory", name: "Story / Reels 9:16", width: 2160, height: 3840),
        CanvasSpec(id: "ytThumb", name: "YouTube Thumbnail", width: 2560, height: 1440),
        CanvasSpec(id: "xPost", name: "X Post 16:9", width: 3200, height: 1800),
        CanvasSpec(id: "pin", name: "Pinterest Pin 2:3", width: 2000, height: 3000),
        CanvasSpec(id: "fbPost", name: "Facebook Post", width: 2400, height: 1260),
        CanvasSpec(id: "wallpaper", name: "Phone Wallpaper", width: 1320, height: 2868),
    ]

    static let video: [CanvasSpec] = [
        hd,
        CanvasSpec(id: "qhd", name: "2K QHD", width: 2560, height: 1440),
        CanvasSpec(id: "uhd", name: "4K UHD", width: 3840, height: 2160),
        CanvasSpec(id: "dci4k", name: "4K Cinema", width: 4096, height: 2160),
        CanvasSpec(id: "scope", name: "Cinema Wide 2.39:1", width: 4096, height: 1714),
    ]

    static var large: [CanvasSpec] {
        let s = screen
        return [
            CanvasSpec(id: "square3500", name: "Large Square", width: 3500, height: 3500),
            CanvasSpec(id: "square4096", name: "4K Square", width: 4096, height: 4096),
            CanvasSpec(id: "screen2", name: "Screen × 2", width: s.width * 2, height: s.height * 2),
            CanvasSpec(id: "large4k", name: "Large 4K", width: 5760, height: 3240),
            CanvasSpec(id: "square5000", name: "Big Square", width: 5000, height: 5000),
        ]
    }
}

/// The user's saved custom sizes ("My Sizes").
enum CustomCanvasStore {
    private static let key = "customCanvasSizes"

    static func load() -> [CanvasSpec] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let list = try? JSONDecoder().decode([CanvasSpec].self, from: data) else { return [] }
        return list
    }

    static func save(_ list: [CanvasSpec]) {
        if let data = try? JSONEncoder().encode(list) { UserDefaults.standard.set(data, forKey: key) }
    }

    /// Adds `spec` (replacing one with the same name), newest first.
    static func add(_ spec: CanvasSpec) {
        var list = load().filter { $0.name != spec.name }
        list.insert(spec, at: 0)
        save(list)
    }

    static func remove(id: String) {
        save(load().filter { $0.id != id })
    }
}

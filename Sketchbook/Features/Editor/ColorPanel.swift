import SwiftUI
import UIKit
import PhotosUI
import UniformTypeIdentifiers

/// Hue / saturation / brightness / alpha, kept separately from `Color` so the
/// hue survives at zero saturation or brightness while dragging.
struct HSBA: Equatable {
    var h: Double, s: Double, b: Double, a: Double

    init(h: Double, s: Double, b: Double, a: Double = 1) { self.h = h; self.s = s; self.b = b; self.a = a }

    init(_ ui: UIColor, keepingHue hue: Double? = nil) {
        var hh: CGFloat = 0, ss: CGFloat = 0, bb: CGFloat = 0, aa: CGFloat = 1
        if !ui.getHue(&hh, saturation: &ss, brightness: &bb, alpha: &aa) {
            var w: CGFloat = 0
            ui.getWhite(&w, alpha: &aa)
            hh = 0; ss = 0; bb = w
        }
        h = (ss < 0.001 || bb < 0.001) ? (hue ?? Double(hh)) : Double(hh)
        s = Double(ss); b = Double(bb); a = Double(aa)
    }

    var uiColor: UIColor { UIColor(hue: h, saturation: s, brightness: b, alpha: a) }
    var color: Color { Color(uiColor: uiColor) }

    func withHue(_ nh: Double) -> HSBA { var c = self; c.h = (nh.truncatingRemainder(dividingBy: 1) + 1).truncatingRemainder(dividingBy: 1); return c }
}

enum ColorPanelMode: String, CaseIterable, Identifiable {
    case disc, classic, harmony, value, palettes
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var systemImage: String {
        switch self {
        case .disc: return "circle.circle"
        case .classic: return "square.lefthalf.filled"
        case .harmony: return "circle.hexagonpath"
        case .value: return "slider.horizontal.3"
        case .palettes: return "paintpalette"
        }
    }
    var accessibilityLabel: String {
        switch self {
        case .disc: return "Disc colour mode"
        case .classic: return "Classic colour mode"
        case .harmony: return "Harmony colour mode"
        case .value: return "Value colour mode"
        case .palettes: return "Palettes colour mode"
        }
    }
}

enum HarmonyKind: String, CaseIterable, Identifiable {
    case complementary, splitComplementary, analogous, triadic, tetradic
    var id: String { rawValue }
    var title: String {
        switch self {
        case .complementary: return "Complementary"
        case .splitComplementary: return "Split Complementary"
        case .analogous: return "Analogous"
        case .triadic: return "Triadic"
        case .tetradic: return "Tetradic"
        }
    }
    /// Hue offsets (turns) of the companion colours.
    var offsets: [Double] {
        switch self {
        case .complementary: return [0.5]
        case .splitComplementary: return [5.0 / 12, 7.0 / 12]
        case .analogous: return [-1.0 / 12, 1.0 / 12]
        case .triadic: return [1.0 / 3, 2.0 / 3]
        case .tetradic: return [0.25, 0.5, 0.75]
        }
    }
}

/// A named list of colours (built-in palettes are read-only).
struct ColorPalette: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var colors: [String]
    // Absent on legacy and built-in palettes. Indices track non-empty swatches.
    var profiles: [RGBProfile]? = nil
    // Sparse source positions are independent of the compact colour and profile arrays.
    var positions: [Int]? = nil
    var labels: [String]? = nil

    func slots(keepingGaps: Bool) -> [Int?] {
        let compact = colors.indices.map { Optional($0) }
        guard keepingGaps, let positions, positions.count == colors.count,
              let last = positions.last, last >= 0, last < 4096 else { return compact }
        var result = [Int?](repeating: nil, count: last + 1)
        for (index, position) in positions.enumerated() {
            guard result.indices.contains(position), result[position] == nil else { return compact }
            result[position] = index
        }
        return result
    }

    func profile(at index: Int) -> RGBProfile {
        guard let profiles, profiles.indices.contains(index) else { return .sRGB }
        return profiles[index]
    }

    func paint(at index: Int) -> UIColor {
        profile(at: index).paint(UIColor(hex: colors[index]))
    }

    mutating func append(_ hex: String, profile: RGBProfile) {
        guard !colors.indices.contains(where: { colors[$0] == hex && self.profile(at: $0) == profile }) else { return }
        if profiles == nil && profile != .sRGB { profiles = Array(repeating: .sRGB, count: colors.count) }
        let next = (positions?.last ?? -1) + 1
        positions?.append(next)
        profiles?.append(profile)
        labels?.append("")
        colors.append(hex)
    }

    mutating func remove(at index: Int) {
        colors.remove(at: index)
        if labels?.indices.contains(index) == true { labels?.remove(at: index) }
        if positions?.indices.contains(index) == true { positions?.remove(at: index) }
        if profiles?.indices.contains(index) == true { profiles?.remove(at: index) }
    }
}

/// User palettes persisted in UserDefaults.
final class PaletteStore: ObservableObject {
    static let shared = PaletteStore()
    private let key = "userPalettes.v1"
    @Published var palettes: [ColorPalette] = [] { didSet { persist() } }

    static let builtIn: [ColorPalette] = [
        ColorPalette(name: "Essentials", colors: ["#111418", "#5B5F66", "#9AA0A6", "#FFFFFF", "#E53935", "#FB8C00",
                                                  "#FDD835", "#43A047", "#1E88E5", "#3949AB", "#8E24AA", "#D81B60"]),
        ColorPalette(name: "Warm Sunset", colors: ["#3D1A2E", "#7A2E3A", "#C0463F", "#E8743B", "#F6A64A", "#FBD38D"]),
        ColorPalette(name: "Ocean", colors: ["#0B1E3F", "#123E6B", "#1F6F9F", "#3FA7C9", "#86D3E3", "#D7F1F5"]),
        ColorPalette(name: "Forest", colors: ["#1B2A1F", "#2F4A31", "#4F7342", "#7FA35B", "#B9CF8C", "#E8EFD0"]),
        ColorPalette(name: "Pastel", colors: ["#F8B4C4", "#F9D2A7", "#FAF0A0", "#BDE6B6", "#A8D8F0", "#CDB8EE"]),
        ColorPalette(name: "Earth", colors: ["#3B2A20", "#6B4A35", "#9A6B4C", "#C39A73", "#DFC4A0", "#F1E6D3"]),
        ColorPalette(name: "Greys", colors: ["#000000", "#2B2B2B", "#555555", "#808080", "#AAAAAA", "#D5D5D5", "#FFFFFF"]),
        ColorPalette(name: "Dreamy Island", colors: ["#19394A", "#367B78", "#82C6BB", "#A6AFD8", "#F2B6BB", "#FFD89D", "#FFF5D6"]),
        ColorPalette(name: "Moonlit Lake", colors: ["#10152E", "#232C57", "#384C87", "#526EB3", "#85AFE1", "#BADFED", "#EDF8FF"]),
        ColorPalette(name: "Wildflowers", colors: ["#35482E", "#879C55", "#F4CA52", "#FFF0BF", "#F39194", "#C44970", "#754189"]),
        ColorPalette(name: "Skin Tones", colors: ["#381F1B", "#61372C", "#8E5039", "#B77551", "#D89C72", "#EFBF99", "#FBE0CA"]),
        ColorPalette(name: "Neon City", colors: ["#160F32", "#5530CF", "#AE43FF", "#FF369B", "#FF8652", "#C0FF45", "#2FF7EA"]),
        ColorPalette(name: "Desert Canyon", colors: ["#49243F", "#893F42", "#C56342", "#E69B5B", "#F5D49B", "#9DBDB8", "#427B8C"]),
        ColorPalette(name: "Vintage Print", colors: ["#283A3B", "#40756E", "#A5B395", "#F2E3C3", "#D9A340", "#BF5543", "#753A39"]),
    ]

    private init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let list = try? JSONDecoder().decode([ColorPalette].self, from: data) {
            palettes = list
        }
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(palettes) { UserDefaults.standard.set(data, forKey: key) }
    }

    func newPalette(with hex: String?, profile: RGBProfile = .sRGB) {
        palettes.append(ColorPalette(name: "Palette \(palettes.count + 1)", colors: hex.map { [$0] } ?? [], profiles: hex.map { _ in [profile] }))
    }

    func addCopy(_ palette: ColorPalette, duplicate: Bool = false) {
        let base = duplicate ? "\(palette.name) copy" : palette.name
        var name = base
        var suffix = 2
        let used = Set((Self.builtIn + palettes).map { $0.name.lowercased() })
        while used.contains(name.lowercased()) {
            name = "\(base) \(suffix)"
            suffix += 1
        }
        palettes.insert(ColorPalette(name: name, colors: palette.colors, profiles: palette.profiles, positions: palette.positions, labels: palette.labels), at: 0)
    }
}

/// Sheet wrapper used on iPhone.
struct ColorPanelSheet: View {
    @ObservedObject var vm: EditorViewModel
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ColorPanel(vm: vm)
                .onChange(of: vm.eyedropperArmed) { _, armed in
                    if armed { dismiss() }
                }
                .navigationTitle("Colour")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

/// The colour panel: Disc, Classic, Harmony, Value and Palettes modes plus a
/// row of recently used colours. Embedded in the iPad side panel, or shown as
/// a sheet on iPhone.
struct ColorPanel: View {
    @State private var deletion: DeletionPrompt?
    @ObservedObject var vm: EditorViewModel
    @ObservedObject private var store = PaletteStore.shared
    @State private var renameID: UUID?
    @State private var renamingPalette = false
    @State private var paletteName = ""
    @State private var editingSwatch: PaletteSwatchTarget?
    @State private var comparingSwatch: PaletteSwatchTarget?
    @State private var swatchName = ""
    @AppStorage("colorPanelMode") private var modeRaw = ColorPanelMode.disc.rawValue
    @AppStorage("harmonyKind") private var harmonyRaw = HarmonyKind.complementary.rawValue
    @State private var hsba = HSBA(h: 0, s: 0, b: 0)
    /// Hex last written by this panel (to tell our own writes from outside ones).
    @State private var lastWritten = ""
    @State private var hexText = ""
    @State private var initial: Color = .black
    @State private var wheelDragging = false
    @State private var importingPalette = false
    @State private var palettePhoto: PhotosPickerItem?
    @State private var paletteShare: SharePayload?
    @State private var paletteError: String?
    @State private var paletteBusy = false
    @AppStorage("tenColumnPalette") private var tenColumns = true
    private var columnCount: Int { tenColumns ? 10 : 7 }
    @AppStorage("discPalette") private var discPaletteKey = "Dreamy Island"

    private var mode: ColorPanelMode { ColorPanelMode(rawValue: modeRaw) ?? .disc }
    private var profile: RGBProfile { vm.document.colourProfile }
    private func wheelColour(_ hue: Double, saturation: Double = 1) -> Color {
        Color(uiColor: profile.paint(UIColor(hue: hue, saturation: saturation, brightness: 1, alpha: 1)))
    }
    private var currentPaint: Color { Color(uiColor: profile.paint(hsba.uiColor)) }
    private var harmony: HarmonyKind { HarmonyKind(rawValue: harmonyRaw) ?? .complementary }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if mode == .disc { discHeader } else { header }
                    switch mode {
                    case .disc:
                        discMode
                        discHistory
                        discPalette
                    case .classic: classicMode
                    case .harmony: harmonyMode
                    case .value: valueMode
                    case .palettes: palettesMode
                    }
                    if mode != .disc { recentRow }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
            }
            .id(mode)
            Divider()
            modePicker.padding(8).background(Theme.surface)
        }
        .background(Theme.background)
        .confirmDeletion($deletion)
        .onAppear {
            initial = vm.color
            pull(profile.channels(of: UIColor(vm.color)))
        }
        .onChange(of: profile.hex(UIColor(vm.color)) + "\(UIColor(vm.color).cgColor.alpha)") { _, _ in
            let ui = profile.channels(of: UIColor(vm.color))
            if ui.hexString + "\(ui.cgColor.alpha)" != lastWritten {
                initial = currentPaint
                pull(ui)
            }
        }
    }

    // MARK: - State sync

    private func pull(_ ui: UIColor) {
        hsba = HSBA(ui, keepingHue: hsba.h)
        hexText = ui.hexString
        lastWritten = ui.hexString + "\(ui.cgColor.alpha)"
    }

    private func push(_ c: HSBA, exact: UIColor? = nil) {
        hsba = c
        let ui = exact ?? c.uiColor
        lastWritten = ui.hexString + "\(ui.cgColor.alpha)"
        hexText = ui.hexString
        vm.color = Color(uiColor: profile.paint(ui))
    }

    private func select(_ paint: UIColor, opaque: Bool = false) {
        let ui = profile.channels(of: paint).withAlphaComponent(opaque ? 1 : hsba.a)
        if profile.hex(UIColor(vm.color)) != ui.hexString { initial = vm.color }
        push(HSBA(ui, keepingHue: hsba.h), exact: ui)
    }

    // MARK: - Header + mode picker

    private var header: some View {
        HStack(spacing: 12) {
            HStack(spacing: 0) {
                Rectangle().fill(initial).accessibilityLabel("Previous colour")
                Rectangle().fill(currentPaint).accessibilityLabel("Current colour")
                    .colourHighlight(true, shape: RoundedRectangle(cornerRadius: 8))
            }
            .frame(width: 84, height: 34)
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(Theme.ink.opacity(0.15)))
            Text(hsba.uiColor.hexString)
                .font(.subheadline.monospaced())
                .foregroundStyle(Theme.ink)
                .accessibilityIdentifier("currentColorHex")
            Spacer(minLength: 0)
            eyedropperButton
        }
    }

    private var eyedropperButton: some View {
        Button {
            vm.toggleEyedropper()
        } label: {
            Image(systemName: "eyedropper")
                .font(.title3)
                .foregroundStyle(vm.eyedropperArmed ? Theme.onEmber : Theme.emberInk)
                .frame(width: 44, height: 44)
                .background(vm.eyedropperArmed ? Theme.primary : Theme.primary.opacity(0.1),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("colorPanelEyedropper")
        .accessibilityLabel("Eyedropper")
        .accessibilityValue(vm.eyedropperArmed ? "On" : "Off")
        .accessibilityHint("Touch the canvas to pick a colour")
    }

    private var modePicker: some View {
        HStack(spacing: 4) {
            ForEach(ColorPanelMode.allCases) { m in
                Button { modeRaw = m.rawValue } label: {
                    VStack(spacing: 2) {
                        Image(systemName: m.systemImage).font(.body)
                        Text(m.title).font(.caption2).lineLimit(1).minimumScaleFactor(0.75)
                    }
                    .foregroundStyle(mode == m ? Theme.onEmber : Theme.ink)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(mode == m ? Theme.primary : Theme.surface,
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(m.accessibilityLabel)
                .accessibilityAddTraits(mode == m ? .isSelected : [])
            }
        }
    }

    // MARK: - Disc: hue ring + saturation/brightness disc (Procreate-style)

    private var discHeader: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Colours").font(.headline)
                Text(hsba.uiColor.hexString).font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("currentColorHex")
            }
            Spacer()
            eyedropperButton
            Button {
                let previous = initial
                initial = vm.color
                let channels = profile.channels(of: UIColor(previous))
                push(HSBA(channels, keepingHue: hsba.h), exact: channels)
            } label: {
                RoundedRectangle(cornerRadius: 6).fill(initial).frame(width: 40, height: 26)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.ink.opacity(0.35)))
                    .frame(height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Previous colour")
            RoundedRectangle(cornerRadius: 6).fill(currentPaint).frame(width: 40, height: 26)
                .colourHighlight(true, shape: RoundedRectangle(cornerRadius: 6))
                .accessibilityLabel("Current colour")
        }
        .foregroundStyle(Theme.ink)
    }

    private var discHistory: some View {
        VStack(spacing: 4) {
            HStack {
                Text("History").font(.subheadline.weight(.semibold))
                Spacer()
                Button("Clear") {
                    deletion = DeletionPrompt("Clear colour history?", message: "Your saved palettes will stay available.", button: "Clear") {
                        vm.clearColourHistory()
                    }
                }
                    .font(.caption).buttonStyle(.bordered).disabled(vm.recentColors.isEmpty)
                    .accessibilityLabel("Clear colour history")
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    ForEach(vm.recentColors, id: \.self) { hex in
                        discSwatch(String(hex.suffix(7)), label: "Recent colour", source: hex.hasPrefix("P3:") ? .displayP3 : .sRGB).frame(width: 32)
                    }
                    ForEach(0..<max(0, 10 - vm.recentColors.count), id: \.self) { _ in
                        Theme.ink.opacity(0.09).frame(width: 32, height: 32)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 7))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recentColors")
    }

    private func discSwatch(_ hex: String, label: String, source: RGBProfile = .sRGB) -> some View {
        let paint = source.paint(UIColor(hex: hex))
        return RoundedRectangle(cornerRadius: 3).fill(Color(uiColor: paint)).frame(height: 32)
            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Theme.ink.opacity(0.15)))
            .swatchTap("\(label) \(hex)") { select(paint) }
            .colourHighlight(profile.hex(UIColor(vm.color)) == profile.hex(paint), shape: RoundedRectangle(cornerRadius: 3))
    }

    private var discPalette: some View {
        // Built-in IDs are regenerated on launch. Custom IDs survive renames.
        let builtIns = PaletteStore.builtIn
        let selected = store.palettes.first { $0.id.uuidString == discPaletteKey }
            ?? builtIns.first { $0.name == discPaletteKey } ?? builtIns[0]
        return VStack(alignment: .leading, spacing: 5) {
            Menu {
                Picker("Active palette", selection: $discPaletteKey) {
                    ForEach(store.palettes) { Text($0.name).tag($0.id.uuidString) }
                    ForEach(builtIns) { Text($0.name).tag($0.name) }
                }
                Button("Manage Palettes") { modeRaw = ColorPanelMode.palettes.rawValue }
            } label: {
                HStack {
                    Text(selected.name).lineLimit(1)
                    Image(systemName: "chevron.down").font(.caption)
                    Spacer()
                }
                .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                .frame(minHeight: 32).contentShape(Rectangle())
            }
            .accessibilityLabel("Active palette")
            .accessibilityValue(selected.name)
            if selected.colors.isEmpty {
                Text("Add colours in Palettes.").font(.caption)
            }
            paletteGrid(selected, spacing: 2) { index in
                discSwatch(selected.colors[index], label: "Swatch", source: selected.profile(at: index))
            }
        }
    }

    private func beginWheelDrag() {
        if !wheelDragging {
            initial = vm.color
            wheelDragging = true
        }
    }

    private var discMode: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let ring = side * 0.15
            let r = side / 2
            let inner = (r - ring - 12) * 2
            ZStack {
                Circle()
                    .strokeBorder(AngularGradient(colors: Array(hueStops.reversed()), center: .center), lineWidth: ring)
                    .frame(width: side, height: side)
                    .contentShape(Circle())
                    .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .local).onChanged { v in
                        beginWheelDrag()
                        let a = atan2(v.location.y - r, v.location.x - r)
                        push(hsba.withHue(-Double(a) / (2 * .pi)))
                    }.onEnded { _ in wheelDragging = false })
                    .accessibilityElement()
                    .accessibilityLabel("Hue ring")
                    .accessibilityValue("\(Int(hsba.h * 360)) degrees")
                    .accessibilityAdjustableAction { dir in
                        push(hsba.withHue(hsba.h + (dir == .increment ? 1 : -1) / 36))
                    }
                knob(wheelColour(hsba.h))
                    .scaleEffect(ring / 29)
                    .position(x: r + (r - ring / 2) * cos(hsba.h * 2 * .pi),
                              y: r - (r - ring / 2) * sin(hsba.h * 2 * .pi))
                    .allowsHitTesting(false)
                sbDisc(diameter: inner)
                    .position(x: r, y: r)
            }
            .frame(width: side, height: side)
            .frame(maxWidth: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(maxWidth: 320)
        .frame(maxWidth: .infinity)
    }

    /// Saturation × brightness on a disc: the SB square stretched onto a circle
    /// (`DiscMapping`), so white sits upper-left, the pure hue upper-right and black
    /// along the bottom, and every SB value (corners included) stays reachable.
    private func sbDisc(diameter d: CGFloat) -> some View {
        let rad = d / 2
        let p = DiscMapping.point(s: hsba.s, b: hsba.b)
        return ZStack {
            wheelColour(hsba.h)
            Image(uiImage: DiscMapping.whiteMask).resizable().interpolation(.high)
            Image(uiImage: DiscMapping.blackMask).resizable().interpolation(.high)
        }
        .frame(width: d, height: d)
        .clipShape(Circle())
        .overlay(Circle().stroke(.black.opacity(0.25), lineWidth: 1))
        .overlay(
            Circle().stroke(.white, lineWidth: 2)
                .frame(width: 18, height: 18)
                .background(Circle().fill(currentPaint.opacity(1)))
                .overlay(Circle().stroke(.black.opacity(0.3), lineWidth: 1).padding(-2))
                .shadow(color: .black.opacity(0.3), radius: 3, y: 1)
                .position(x: rad + p.x * rad, y: rad + p.y * rad)
                .allowsHitTesting(false)
        )
        .contentShape(Circle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { v in
            beginWheelDrag()
            let sb = DiscMapping.sb(u: (v.location.x - rad) / rad, v: (v.location.y - rad) / rad)
            var c = hsba
            c.s = sb.s
            c.b = sb.b
            push(c)
        }.onEnded { _ in wheelDragging = false })
        .accessibilityElement()
        .accessibilityLabel("Saturation and brightness")
        .accessibilityValue("Saturation \(Int(hsba.s * 100)) percent, brightness \(Int(hsba.b * 100)) percent")
        .accessibilityIdentifier("saturationBrightnessField")
        .accessibilityAdjustableAction { dir in
            var c = hsba
            c.b = min(1, max(0, c.b + (dir == .increment ? 0.05 : -0.05)))
            push(c)
        }
    }

    private var hueStops: [Color] {
        (0...12).map { wheelColour(Double($0) / 12) }
    }

    private func knob(_ fill: Color) -> some View {
        Circle().fill(fill)
            .frame(width: 22, height: 22)
            .overlay(Circle().stroke(.white, lineWidth: 3))
            .overlay(Circle().stroke(.black.opacity(0.3), lineWidth: 1).padding(-1.5))
            .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
    }

    /// Saturation (x) × brightness (y) field for the current hue.
    private func sbSquare(width: CGFloat, height: CGFloat) -> some View {
        ZStack {
            wheelColour(hsba.h)
            LinearGradient(colors: [.white, .white.opacity(0)], startPoint: .leading, endPoint: .trailing)
            LinearGradient(colors: [.black.opacity(0), .black], startPoint: .top, endPoint: .bottom)
            knob(currentPaint.opacity(1))
                .position(x: hsba.s * width, y: (1 - hsba.b) * height)
                .allowsHitTesting(false)
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { v in
            var c = hsba
            c.s = Double(min(max(v.location.x / width, 0), 1))
            c.b = Double(1 - min(max(v.location.y / height, 0), 1))
            push(c)
        })
        .accessibilityElement()
        .accessibilityLabel("Saturation and brightness")
        .accessibilityValue("Saturation \(Int(hsba.s * 100)) percent, brightness \(Int(hsba.b * 100)) percent")
        .accessibilityIdentifier("saturationBrightnessField")
    }

    // MARK: - Classic: SB square + hue and opacity sliders

    private var classicMode: some View {
        VStack(spacing: 14) {
            GeometryReader { geo in
                sbSquare(width: geo.size.width, height: geo.size.height)
            }
            .frame(height: 220)
            GradientSlider(value: Binding(get: { hsba.h }, set: { push(hsba.withHue($0)) }),
                           colors: hueStops, label: "Hue")
            GradientSlider(value: Binding(get: { hsba.a }, set: { var c = hsba; c.a = max($0, 0.02); push(c) }),
                           colors: [currentPaint.opacity(0), currentPaint.opacity(1)], label: "Opacity")
        }
    }

    // MARK: - Harmony

    private var harmonyMode: some View {
        VStack(alignment: .leading, spacing: 12) {
            Menu {
                ForEach(HarmonyKind.allCases) { k in
                    Button { harmonyRaw = k.rawValue } label: {
                        Label(k.title, systemImage: harmony == k ? "checkmark" : "circle")
                    }
                }
            } label: {
                HStack {
                    Text(harmony.title).font(.subheadline.weight(.semibold))
                    Image(systemName: "chevron.down").font(.caption)
                }
                .foregroundStyle(Theme.emberInk)
            }
            .accessibilityLabel("Harmony type, \(harmony.title)")

            GeometryReader { geo in
                let side = min(geo.size.width, 260)
                let r = side / 2
                ZStack {
                    Circle().fill(AngularGradient(colors: hueStops, center: .center))
                    Circle().fill(RadialGradient(colors: [.white, .white.opacity(0)], center: .center,
                                                 startRadius: 0, endRadius: r))
                    Circle().fill(Color.black.opacity(1 - hsba.b))
                    ForEach(Array(harmonyColors.dropFirst().enumerated()), id: \.offset) { _, c in
                        knob(Color(uiColor: profile.paint(c.uiColor))).scaleEffect(0.75)
                            .position(wheelPoint(c, r: r))
                    }
                    knob(currentPaint).position(wheelPoint(hsba, r: r))
                }
                .frame(width: side, height: side)
                .contentShape(Circle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                    let dx = v.location.x - r, dy = v.location.y - r
                    var c = hsba.withHue(Double(atan2(dy, dx)) / (2 * .pi))
                    c.s = Double(min(hypot(dx, dy) / r, 1))
                    push(c)
                })
                .frame(maxWidth: .infinity)
                .accessibilityElement()
                .accessibilityLabel("Harmony wheel")
            }
            .frame(height: 260)
            GradientSlider(value: Binding(get: { hsba.b }, set: { var c = hsba; c.b = $0; push(c) }),
                           colors: [.black, wheelColour(hsba.h, saturation: hsba.s)],
                           label: "Brightness")
            HStack(spacing: 10) {
                ForEach(Array(harmonyColors.enumerated()), id: \.offset) { i, c in
                    RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(uiColor: profile.paint(c.uiColor)))
                        .frame(height: 40)
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.ink.opacity(0.15)))
                        .swatchTap(i == 0 ? "Main colour" : "Harmony colour \(i)") { push(c) }
                        .colourHighlight(i == 0, shape: RoundedRectangle(cornerRadius: 8))
                }
            }
        }
    }

    private var harmonyColors: [HSBA] {
        [hsba] + harmony.offsets.map { hsba.withHue(hsba.h + $0) }
    }

    private func wheelPoint(_ c: HSBA, r: CGFloat) -> CGPoint {
        let a = c.h * 2 * .pi
        return CGPoint(x: r + r * c.s * cos(a), y: r + r * c.s * sin(a))
    }

    // MARK: - Value: HSB, RGB, hex

    private var valueMode: some View {
        let ui = hsba.uiColor
        var rr: CGFloat = 0, gg: CGFloat = 0, bb: CGFloat = 0, aa: CGFloat = 0
        ui.getRed(&rr, green: &gg, blue: &bb, alpha: &aa)
        return VStack(alignment: .leading, spacing: 10) {
            RGBProfilePicker(profile: Binding(get: { profile }, set: { next in
                guard profile != next else { return }
                vm.document.colourProfile = next
                pull(next.channels(of: UIColor(vm.color)))
            }))
            Text("Sets RGB and HEX values for new colours. Existing artwork stays unchanged.")
                .font(.caption).foregroundStyle(.secondary)
            valueRow("H", Binding(get: { hsba.h * 360 }, set: { push(hsba.withHue($0 / 360)) }), 0...360, "°", id: "Hue")
            valueRow("S", Binding(get: { hsba.s * 100 }, set: { var c = hsba; c.s = $0 / 100; push(c) }), 0...100, "%", id: "Saturation")
            valueRow("B", Binding(get: { hsba.b * 100 }, set: { var c = hsba; c.b = $0 / 100; push(c) }), 0...100, "%", id: "Brightness")
            Divider()
            valueRow("R", Binding(get: { Double(rr) * 255 }, set: { setRGB(r: $0 / 255, g: Double(gg), b: Double(bb)) }), 0...255, "", id: "Red")
            valueRow("G", Binding(get: { Double(gg) * 255 }, set: { setRGB(r: Double(rr), g: $0 / 255, b: Double(bb)) }), 0...255, "", id: "Green")
            valueRow("B", Binding(get: { Double(bb) * 255 }, set: { setRGB(r: Double(rr), g: Double(gg), b: $0 / 255) }), 0...255, "", id: "Blue")
            Divider()
            HStack {
                Text("Hex").font(.subheadline.weight(.semibold)).frame(width: 40, alignment: .leading)
                TextField("#RRGGBB", text: $hexText)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .font(.body.monospaced())
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("hexField")
                    .accessibilityLabel("Hex colour")
                    .onSubmit { applyHex() }
                Button("Set") { applyHex() }
                    .accessibilityLabel("Apply hex colour")
            }
        }
    }

    private func applyHex() {
        guard let paint = profile.input(hexText) else { hexText = hsba.uiColor.hexString; return }
        select(paint, opaque: true)
    }

    private func setRGB(r: Double, g: Double, b: Double) {
        let ui = UIColor(red: r, green: g, blue: b, alpha: hsba.a)
        push(HSBA(ui, keepingHue: hsba.h))
    }

    private func valueRow(_ name: String, _ value: Binding<Double>, _ range: ClosedRange<Double>,
                          _ unit: String, id: String? = nil) -> some View {
        HStack(spacing: 10) {
            Text(name).font(.subheadline.weight(.semibold)).frame(width: 18)
            Slider(value: value, in: range)
                .accessibilityLabel(id ?? name)
            ExactValue(title: id ?? name, value: value, range: range, suffix: unit)
                .font(.caption.monospacedDigit())
                .frame(width: 46, alignment: .trailing)
        }
    }

    // MARK: - Palettes

    private func paletteGrid<Cell: View>(_ palette: ColorPalette, spacing: CGFloat,
                                          @ViewBuilder cell: @escaping (Int) -> Cell) -> some View {
        let slots = palette.slots(keepingGaps: tenColumns)
        let columns = Array(repeating: GridItem(.flexible(minimum: 1), spacing: spacing), count: columnCount)
        return LazyVGrid(columns: columns, spacing: spacing) {
            ForEach(slots.indices, id: \.self) { position in
                if let index = slots[position] {
                    cell(index)
                } else {
                    RoundedRectangle(cornerRadius: 3).fill(Theme.ink.opacity(0.07))
                        .frame(height: 32).accessibilityHidden(true)
                }
            }
        }
    }

    private var palettesMode: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("MY PALETTES").font(.caption.weight(.semibold)).foregroundStyle(Theme.mutedInk)
                Spacer()
                Button {
                    store.newPalette(with: hsba.uiColor.hexString, profile: profile)
                } label: { Label("New Palette", systemImage: "plus") .font(.subheadline) }
                .accessibilityLabel("New palette")
            }
            Picker("Palette layout", selection: $tenColumns) {
                Text("7 columns").tag(false)
                Text("10 columns").tag(true)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("paletteColumns")
            HStack(spacing: 12) {
                Button { importingPalette = true } label: {
                    Label("Import", systemImage: "folder")
                }
                PhotosPicker(selection: $palettePhoto, matching: .images) {
                    Label("From Photo", systemImage: "photo")
                }
                if paletteBusy { ProgressView().controlSize(.small) }
            }
            .font(.subheadline)
            .disabled(paletteBusy)
            Button {
                guard let palette = ColorPalette.fromHexList(UIPasteboard.general.string ?? "") else {
                    paletteError = "Copy one or more six-digit HEX colours, such as #53A09E, #ABE1D1. Use up to 4,096 colours."
                    return
                }
                store.addCopy(palette)
            } label: { Label("Paste HEX colours", systemImage: "doc.on.clipboard") }
            Text("Hold a swatch to compare colours or name your own swatches.")
                .font(.caption).foregroundStyle(Theme.mutedInk)
            Text("Import a .swatches file, ZIP, or folder containing Swatches.json. Choose an image to extract up to 14 colours.")
                .font(.caption).foregroundStyle(Theme.mutedInk)
            if store.palettes.isEmpty {
                Text("Create a palette to keep colours you use often. It starts with the current colour.")
                    .font(.caption).foregroundStyle(Theme.mutedInk)
            }
            ForEach(store.palettes) { palette in
                paletteView(palette, editable: true)
            }
            Text("BUILT-IN").font(.caption.weight(.semibold)).foregroundStyle(Theme.mutedInk)
            ForEach(PaletteStore.builtIn) { palette in
                paletteView(palette, editable: false)
            }
        }
        .fileImporter(isPresented: $importingPalette, allowedContentTypes: [.data, .folder]) { result in
            switch result {
            case .success(let url):
                importPalette { try PaletteTransfer.read(url) }
            case .failure(let error):
                if (error as? CocoaError)?.code != .userCancelled { paletteError = error.localizedDescription }
            }
        }
        .onChange(of: palettePhoto) { _, item in
            guard let item else { return }
            palettePhoto = nil
            importPalette {
                guard let data = try await item.loadTransferable(type: Data.self) else {
                    throw PaletteTransfer.Failure.format
                }
                return try PaletteTransfer.photo(data)
            }
        }
        .sheet(item: $comparingSwatch) { target in
            CompareSwatchView(original: vm.color,
                               candidate: Color(uiColor: target.paint.withAlphaComponent(hsba.a)),
                               profile: profile) { select(target.paint) }
        }
        .alert("Name swatch", isPresented: Binding(get: { editingSwatch != nil },
            set: { if !$0 { editingSwatch = nil } }), presenting: editingSwatch) { target in
            TextField("Swatch name", text: $swatchName)
            Button("Save") {
                if let i = store.palettes.firstIndex(where: { $0.id == target.id }),
                   store.palettes[i].colors.indices.contains(target.index),
                   store.palettes[i].colors[target.index] == target.hex {
                    store.palettes[i].nameSwatch(at: target.index, swatchName)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { target in Text("Leave blank to remove the name for \(target.hex).") }
        .sheet(item: $paletteShare) { payload in
            ActivityShareSheet(items: [payload.url])
                .onDisappear { try? FileManager.default.removeItem(at: payload.url.deletingLastPathComponent()) }
        }
        .alert("Palette error", isPresented: Binding(get: { paletteError != nil },
                                                   set: { if !$0 { paletteError = nil } })) {
            Button("OK", role: .cancel) { paletteError = nil }
        } message: { Text(paletteError ?? "") }
        .alert("Rename Palette", isPresented: $renamingPalette) {
            TextField("Name", text: $paletteName)
            Button("Save") {
                let clean = paletteName.trimmingCharacters(in: .whitespacesAndNewlines)
                if !clean.isEmpty, let i = store.palettes.firstIndex(where: { $0.id == renameID }) {
                    store.palettes[i].name = clean
                }
                renameID = nil
            }
            Button("Cancel", role: .cancel) { renameID = nil }
        }
    }

    private func importPalette(_ load: @escaping @Sendable () async throws -> ColorPalette) {
        paletteBusy = true
        Task { @MainActor in
            defer { paletteBusy = false }
            do {
                let palette = try await Task.detached(priority: .userInitiated) { try await load() }.value
                store.addCopy(palette)
                vm.showToast("Palette added to My Palettes")
            } catch { paletteError = error.localizedDescription }
        }
    }

    private func paletteMenu(_ palette: ColorPalette) -> some View {
        Menu {
            Button { store.addCopy(palette, duplicate: true) } label: {
                Label("Duplicate", systemImage: "plus.square.on.square")
            }
            Button {
                do { paletteShare = SharePayload(url: try PaletteTransfer.export(palette)) }
                catch { paletteError = error.localizedDescription }
            } label: {
                Label("Share .swatches", systemImage: "square.and.arrow.up")
            }
            .disabled(palette.colors.isEmpty)
            ShareLink(item: ([palette.name] + palette.colors).joined(separator: "\n")) {
                Label("Share hex codes", systemImage: "number")
            }
            .disabled(palette.colors.isEmpty)
        } label: {
            Image(systemName: "ellipsis.circle").frame(width: 32, height: 36)
        }
        .accessibilityLabel("More options for \(palette.name)")
    }

    private func paletteView(_ palette: ColorPalette, editable: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(palette.name).font(.subheadline.weight(.medium)).foregroundStyle(Theme.ink)
                Spacer()
                if editable {
                    Button {
                        paletteName = palette.name
                        renameID = palette.id
                        renamingPalette = true
                    } label: {
                        Image(systemName: "pencil")
                    }.accessibilityLabel("Rename palette")
                    Button {
                        if let i = store.palettes.firstIndex(where: { $0.id == palette.id }) {
                            let hex = hsba.uiColor.hexString
                            store.palettes[i].append(hex, profile: profile)
                        }
                    } label: { Image(systemName: "plus.circle") }
                    .accessibilityLabel("Add current colour to \(palette.name)")
                    Button(role: .destructive) {
                        deletion = DeletionPrompt("Delete palette “\(palette.name)”?",
                                                  message: "All \(palette.colors.count) swatches will be removed from My Palettes. Your artwork will stay unchanged. This cannot be undone.") {
                            if discPaletteKey == palette.id.uuidString { discPaletteKey = "Dreamy Island" }
                            store.palettes.removeAll { $0.id == palette.id }
                        }
                    } label: { Image(systemName: "trash") }
                    .accessibilityLabel("Delete \(palette.name)")
                }
                paletteMenu(palette)
            }
            paletteGrid(palette, spacing: tenColumns ? 3 : 8) { index in
                let hex = palette.colors[index]
                let paint = palette.paint(at: index)
                let name = palette.label(at: index)
                let target = PaletteSwatchTarget(id: palette.id, index: index, hex: hex, label: name, paint: paint)
                RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color(uiColor: paint))
                    .frame(height: 32)
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(Theme.ink.opacity(0.15)))
                    .swatchTap(name.isEmpty ? "Swatch \(hex)" : "\(name), \(hex)") { select(paint) }
                    .help(name.isEmpty ? hex : name)
                    .colourHighlight(profile.hex(paint) == profile.hex(UIColor(vm.color)),
                                     shape: RoundedRectangle(cornerRadius: 7))
                    .contextMenu {
                        Text(name.isEmpty ? hex : "\(name) · \(hex)")
                        Button { comparingSwatch = target } label: {
                            Label("Compare colours", systemImage: "rectangle.split.2x1")
                        }
                        if editable {
                            Button {
                                swatchName = target.label
                                editingSwatch = target
                            } label: { Label("Name swatch", systemImage: "pencil") }
                            Button(role: .destructive) {
                                deletion = DeletionPrompt("Remove \(hex) from “\(palette.name)”?", button: "Remove") {
                                    if let i = store.palettes.firstIndex(where: { $0.id == palette.id }),
                                       store.palettes[i].colors.indices.contains(index),
                                       store.palettes[i].colors[index] == hex {
                                        store.palettes[i].remove(at: index)
                                    }
                                }
                            } label: { Label("Remove Colour", systemImage: "minus.circle") }
                        }
                    }
            }
        }
        .padding(10)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - Recent

    private var recentRow: some View {
        let currentHex = profile.hex(UIColor(vm.color))
        return VStack(alignment: .leading, spacing: 6) {
            Text("RECENT").font(.caption.weight(.semibold)).foregroundStyle(Theme.mutedInk)
            if vm.recentColors.isEmpty {
                Text("Colours you paint with appear here.").font(.caption).foregroundStyle(Theme.mutedInk)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 0) {
                        ForEach(vm.recentColors, id: \.self) { hex in
                            let source: RGBProfile = hex.hasPrefix("P3:") ? .displayP3 : .sRGB
                            let paint = source.paint(UIColor(hex: String(hex.suffix(7))))
                            let selected = profile.hex(paint) == currentHex
                            Circle().fill(Color(uiColor: paint)).frame(width: 30, height: 30)
                                .overlay(Circle().stroke(Theme.ink.opacity(0.2)))
                                .padding(4)
                                .swatchTap("Recent colour \(hex)") { select(paint) }
                                .colourHighlight(selected, shape: Circle())
                        }
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recentColors")
    }
}

private extension HSBA {
    func withAlpha(_ a: Double) -> HSBA { var c = self; c.a = a; return c }
}

/// Maps the saturation × brightness square onto the unit disc (elliptical grid
/// mapping) and back. Square x = saturation (left → right), y = 1 − brightness
/// (top → bottom); disc coordinates are in −1…1 with y pointing down.
enum DiscMapping {
    /// Disc point (−1…1, y down) for a saturation/brightness pair.
    static func point(s: Double, b: Double) -> CGPoint {
        let x = s * 2 - 1, y = (1 - b) * 2 - 1
        return CGPoint(x: x * sqrt(max(0, 1 - y * y / 2)), y: y * sqrt(max(0, 1 - x * x / 2)))
    }

    /// Saturation/brightness for a disc point; points outside are pulled onto the rim.
    static func sb(u: CGFloat, v: CGFloat) -> (s: Double, b: Double) {
        var u = Double(u), v = Double(v)
        let len = hypot(u, v)
        if len > 1 { u /= len; v /= len }
        let (x, y) = square(u, v)
        return (min(max((x + 1) / 2, 0), 1), 1 - min(max((y + 1) / 2, 0), 1))
    }

    private static func square(_ u: Double, _ v: Double) -> (Double, Double) {
        let r2 = 2 * 2.0.squareRoot()
        let uu = u * u, vv = v * v
        let x = 0.5 * sqrt(max(0, 2 + uu - vv + r2 * u)) - 0.5 * sqrt(max(0, 2 + uu - vv - r2 * u))
        let y = 0.5 * sqrt(max(0, 2 - uu + vv + r2 * v)) - 0.5 * sqrt(max(0, 2 - uu + vv - r2 * v))
        return (x, y)
    }

    // HSB at a fixed hue is hue·(b·s) + white·(b·(1−s)) + black·(1−b), i.e. the hue
    // fill, then white at alpha 1−s, then black at alpha 1−b (the same stack as the
    // Classic square). Both alpha maps are hue-independent, so they're built once.
    static let whiteMask = mask { s, _ in (1, 1 - s) }
    static let blackMask = mask { _, b in (0, 1 - b) }

    private static func mask(_ f: (Double, Double) -> (white: Double, alpha: Double)) -> UIImage {
        let n = 256
        var px = [UInt8](repeating: 0, count: n * n * 4)
        for j in 0..<n {
            for i in 0..<n {
                let u = (Double(i) + 0.5) / Double(n) * 2 - 1
                let v = (Double(j) + 0.5) / Double(n) * 2 - 1
                let sb = sb(u: CGFloat(u), v: CGFloat(v))
                let (w, a) = f(sb.s, sb.b)
                let k = (j * n + i) * 4
                let pa = UInt8((a * 255).rounded())
                let pc = UInt8((w * a * 255).rounded())   // premultiplied
                px[k] = pc; px[k + 1] = pc; px[k + 2] = pc; px[k + 3] = pa
            }
        }
        let ctx = CGContext(data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        return UIImage(cgImage: ctx.makeImage()!)
    }
}

/// Horizontal slider over a gradient track (hue / opacity / brightness).
struct GradientSlider: View {
    @Binding var value: Double
    var colors: [Color]
    var label: String

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                    .overlay(Capsule().stroke(Theme.ink.opacity(0.15)))
                Circle().fill(.white)
                    .frame(width: 26, height: 26)
                    .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
                    .offset(x: CGFloat(value) * (w - 26))
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                value = Double(min(max((v.location.x - 13) / max(w - 26, 1), 0), 1))
            })
        }
        .frame(height: 28)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue("\(Int(value * 100)) percent")
        .accessibilityAdjustableAction { dir in
            value = min(1, max(0, value + (dir == .increment ? 0.05 : -0.05)))
        }
    }
}


extension View {
    /// Mark the chosen base colour independently of brush opacity or effects.
    func colourHighlight<S: InsettableShape>(_ selected: Bool, shape: S) -> some View {
        overlay(alignment: .bottomTrailing) {
            if selected {
                shape.strokeBorder(Theme.primary, lineWidth: 2)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white, Color.black)
                    .background(Circle().fill(.white).padding(-1))
                    .padding(1)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Colour swatches are plain shapes with an exact tap area. (Small plain-style
/// `Button`s laid out side by side in a grid had enlarged, overlapping hit areas
/// on iPad, so a tap on one swatch picked its right-hand neighbour.)
extension View {
    func swatchTap(_ label: String, action: @escaping () -> Void) -> some View {
        contentShape(Rectangle())
            .onTapGesture(perform: action)
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { action() }
    }
}

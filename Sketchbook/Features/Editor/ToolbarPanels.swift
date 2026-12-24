import PencilKit
import SwiftUI

/// Sheet wrapper used on iPhone (compact width). The reusable picker content
/// lives in `BrushPickerContent` so the iPad side panel can embed it too.
struct BrushPanel: View {
    @ObservedObject var vm: EditorViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            BrushPickerContent(vm: vm)
                .background(Theme.background.ignoresSafeArea())
                .navigationTitle(vm.toolMode == .erase ? "Eraser" : "Brushes")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                }
        }
    }
}

/// Brush Library (Procreate layout): categories in a narrow left column,
/// the selected category's brushes on the right, each shown as a live stroke
/// preview rendered by the real brush engine. Embeddable anywhere.
/// While the eraser is the tool it picks the ERASER's brush (Procreate: any
/// brush can erase), with clean and editable erasers at the top.
struct BrushPickerContent: View {
    @ObservedObject var vm: EditorViewModel
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var onTablet: Bool { sizeClass == .regular }
    var onPick: () -> Void = {}
    @State private var query = ""
    @State private var category: BrushType.Category = .sparkles
    @State private var studio = false
    @State private var studioSet = StudioBrushSet.all[0]
    @State private var settingsFor: BrushType?
    private enum Shortcut: String { case favourites = "Favourites", recent = "Recent" }
    @State private var shortcut: Shortcut?
    @AppStorage("brushFavourites") private var favourites = ""
    @AppStorage("recentBrushes") private var recent = ""

    private func ids(_ value: String) -> [String] {
        value.split(separator: ",").map(String.init)
    }

    private func remember(_ id: String) {
        recent = ([id] + ids(recent).filter { $0 != id }).prefix(12).joined(separator: ",")
    }

    private func favouriteButton(_ id: String) -> some View {
        let saved = ids(favourites).contains(id)
        return Button {
            var list = ids(favourites)
            if saved { list.removeAll { $0 == id } } else { list.append(id) }
            favourites = list.joined(separator: ",")
        } label: {
            Label(saved ? "Remove from Favourites" : "Add to Favourites", systemImage: saved ? "star.slash" : "star")
        }
    }

    @ViewBuilder private func shortcuts(_ selection: Shortcut) -> some View {
        let list = ids(selection == .recent ? recent : favourites).filter { id in
            if id.hasPrefix("grade:") { return !forEraser && PencilGrade(rawValue: String(id.dropFirst(6))) != nil }
            return BrushType(rawValue: id) != nil && (forEraser || id != BrushType.pencil.id)
        }
        if list.isEmpty {
            Text(selection == .recent ? "Choose a brush to see it here." : "Hold a brush and choose Add to Favourites.")
                .font(.body).foregroundStyle(Theme.mutedInk).padding(8)
        }
        ForEach(list, id: \.self) { id in
            if let brush = BrushType(rawValue: id) { brushRow(brush) }
            else if let grade = PencilGrade(rawValue: String(id.dropFirst(6))) { pencilRow(grade) }
        }
    }

    /// The library is choosing the eraser's brush.
    private var forEraser: Bool { vm.toolMode == .erase }

    var body: some View {
        VStack(spacing: 0) {
            if forEraser {
                eraserBar
                Text("100% clears completely. Lower opacity to erase with the selected brush texture.")
                    .font(.caption).foregroundStyle(Theme.mutedInk)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12).padding(.vertical, 4)
            } else { settingsBar }
            Divider()
            if forEraser { eraserRow(editable: false); eraserRow(editable: true); Divider() }
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.mutedInk)
                TextField("Search brushes and sets", text: $query)
                    .autocorrectionDisabled()
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .accessibilityLabel("Clear search")
                }
            }
            .padding(10).background(Theme.surface, in: RoundedRectangle(cornerRadius: 10))
            .padding(.horizontal, 8).padding(.top, 6)
            if query.isEmpty {
                collections
            } else {
                searchResults
            }
        }
        .fullScreenCover(item: $settingsFor) { brush in
            BrushSettingsView(vm: vm, brush: brush)
        }
    }

    private var searchResults: some View {
        let grades = PencilGrade.allCases.filter { !forEraser && "Pencil \($0.title)".localizedStandardContains(query) }
        let results = BrushType.search(query).filter { forEraser || $0 != .pencil }
        return ScrollView {
            LazyVStack(spacing: 6) {
                if results.isEmpty && grades.isEmpty { Text("No matching brushes").foregroundStyle(Theme.mutedInk) }
                ForEach(results) { brush in brushRow(brush) }
                ForEach(grades) { grade in pencilRow(grade) }
            }.padding(8)
        }
        .scrollDismissesKeyboard(.immediately)
        .id(query)
    }

    @ViewBuilder private var collections: some View {
        Picker("Brush collection", selection: $studio) {
            Text("Studio").tag(true)
            Text("Classic").tag(false)
        }
        .pickerStyle(.segmented)
        .onChange(of: studio) { _, _ in shortcut = nil }
        .padding(.horizontal, 8).padding(.vertical, 6)
        library
    }

    /// Current brush + its Brush Settings entry point.
    private var settingsBar: some View {
        HStack(spacing: 8) {
            Image(systemName: vm.brush.systemImage).foregroundStyle(Theme.emberInk)
            Text(vm.pencilGrade.map { "Pencil \($0.title)" } ?? vm.brush.title)
                .font(.body.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1)
            if BrushSettingsStore.isCustomised(vm.brush) {
                Text("Custom").font(.caption.weight(.semibold)).foregroundStyle(Theme.secondary)
            }
            Spacer()
            Button { settingsFor = vm.brush } label: {
                Label("Brush Settings", systemImage: "slider.horizontal.3")
                    .font(.body.weight(.medium))
            }
            .accessibilityLabel("Brush Settings")
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(Theme.surface)
    }

    /// Eraser mode: the eraser's brush + its Brush Settings.
    private var eraserBar: some View {
        HStack(spacing: 8) {
            Image(systemName: vm.eraserBrush?.systemImage ?? "eraser").foregroundStyle(Theme.emberInk)
            Text(vm.eraserBrush.map { vm.cleanErase ? "Clean erase" : "Erase with \($0.title)" } ?? (vm.editableEraser ? "Editable Ink Only" : "Standard Eraser"))
                .font(.body.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1)
            Spacer()
            if let b = vm.eraserBrush {
                Button { settingsFor = b } label: {
                    Label("Brush Settings", systemImage: "slider.horizontal.3")
                        .font(.body.weight(.medium))
                }
                .accessibilityLabel("Eraser Brush Settings")
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(Theme.surface)
    }

    private func eraserRow(editable: Bool) -> some View {
        let selected = vm.eraserBrush == nil && vm.editableEraser == editable
        let title = editable ? "Editable Ink Only" : "Standard Eraser"
        return Button { vm.selectEraserBrush(nil, editable: editable); onPick() } label: {
            HStack(spacing: 10) {
                Image(systemName: "eraser").font(.title3)
                    .foregroundStyle(selected ? Theme.onEmber : Theme.emberInk)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.body.weight(.semibold))
                        .foregroundStyle(selected ? Theme.onEmber : Theme.ink)
                    Text(editable ? "Keeps strokes editable. Leaves image pixels intact."
                                  : "Clears ink and pixels. Flattens the active layer.")
                        .font(.caption)
                        .foregroundStyle(selected ? Theme.onEmber.opacity(0.85) : Theme.mutedInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if selected { Image(systemName: "checkmark").font(.caption).foregroundStyle(Theme.onEmber) }
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(selected ? Theme.primary : Theme.surface,
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .padding(8)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func categoryRow(_ title: String, icon: String, selected: Bool,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon).font(onTablet ? .body : .caption).frame(width: onTablet ? 22 : 16)
                Text(title).font(onTablet ? .body : .caption).fontWeight(selected ? .semibold : .regular)
                    .lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 0)
            }
            .foregroundStyle(selected ? Theme.onEmber : Theme.ink)
            .padding(.horizontal, 8).frame(minHeight: 44)
            .background(selected ? Theme.primary : .clear, in: RoundedRectangle(cornerRadius: 9))
        }
        .accessibilityLabel("\(title) brushes")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var library: some View {
        HStack(spacing: 0) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    categoryRow("Favourites", icon: "star.fill", selected: shortcut == .favourites) { shortcut = .favourites }
                    categoryRow("Recent", icon: "clock", selected: shortcut == .recent) { shortcut = .recent }
                    Divider()
                    if !studio {
                        categoryRow("Grunge", icon: "tornado", selected: false) {
                            studioSet = .grungeSet
                            studio = true
                        }
                    }
                    if studio {
                        ForEach(StudioBrushSet.all) { group in
                            categoryRow(group.title, icon: group.brushes.first?.systemImage ?? "paintbrush",
                                        selected: shortcut == nil && studioSet.id == group.id) { shortcut = nil; studioSet = group }
                        }
                    } else {
                        ForEach(BrushType.Category.allCases) { cat in
                            categoryRow(cat.rawValue, icon: icon(for: cat), selected: shortcut == nil && category == cat) {
                                shortcut = nil
                                category = cat
                            }
                        }
                    }
                }
                .padding(6)
            }
            .id(studio)
            .frame(width: onTablet ? 172 : 124)
            .background(Theme.surface.opacity(0.6))

            Divider()

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    // The eraser takes the plain pencil brush (grades set a colour).
                    if let shortcut {
                        shortcuts(shortcut)
                    } else {
                        let brushes = studio ? studioSet.brushes : BrushType.brushes(in: category)
                        ForEach(brushes.filter { forEraser || $0 != .pencil }) { brush in
                            brushRow(brush)
                        }
                    }
                    if shortcut == nil && !studio && category == .sketching && !forEraser {
                        Text("PENCILS").font(.caption.weight(.semibold)).foregroundStyle(Theme.mutedInk)
                            .padding(.top, 8)
                        ForEach(PencilGrade.allCases) { grade in pencilRow(grade) }
                    }
                }
                .padding(8)
            }
            .id(shortcut?.rawValue ?? (studio ? studioSet.id : category.rawValue))
        }
        .onChange(of: forEraser ? vm.eraserBrush?.id : vm.brush.id, initial: true) { _, _ in
            guard shortcut == nil else { return }
            let active = forEraser ? vm.eraserBrush : vm.brush
            if let active, let group = StudioBrushSet.all.first(where: { $0.brushes.contains(active) }) {
                studioSet = group
                studio = true
            } else {
                studio = false
                category = active?.category ?? .airbrushing
            }
        }
    }

    private func icon(for c: BrushType.Category) -> String {
        BrushType.brushes(in: c).first?.systemImage ?? "paintbrush"
    }

    @ViewBuilder
    private func brushRow(_ brush: BrushType) -> some View {
        let selected = isSelectedBrush(brush)
        Button {
            remember(brush.id)
            if forEraser { vm.selectEraserBrush(brush) } else { vm.selectBrush(brush) }
            onPick()
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    if ids(favourites).contains(brush.id) { Image(systemName: "star.fill").font(.caption).foregroundStyle(selected ? Theme.onEmber : Theme.emberInk) }
                    Text(brush.title)
                        .font(.body.weight(.medium))
                        .foregroundStyle(selected ? Theme.onEmber : Theme.ink)
                    Spacer()
                    if selected { Image(systemName: "checkmark").font(.caption).foregroundStyle(Theme.onEmber) }
                }
                BrushStrokePreview(brush: brush, color: selected ? Theme.onEmber : Theme.ink, settings: BrushSettingsStore.isCustomised(brush) ? BrushSettingsStore.settings(for: brush) : nil)
                    .frame(height: 38).frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(selected ? Theme.primary : Theme.surface,
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .accessibilityLabel(brush.title)
        .contextMenu {
            favouriteButton(brush.id)
            Button { settingsFor = brush } label: { Label("Brush Settings…", systemImage: "slider.horizontal.3") }
        }
    }

    private func pencilRow(_ grade: PencilGrade) -> some View {
        Button {
            remember("grade:" + grade.rawValue)
            vm.selectPencilGrade(grade)
            onPick()
        } label: {
            HStack(spacing: 10) {
                Text("Pencil \(grade.title)")
                    .font(.body.weight(.medium))
                    .foregroundStyle(vm.pencilGrade == grade ? Theme.onEmber : Theme.ink)
                    .frame(width: 92, alignment: .leading)
                PencilStrokePreview(grade: grade)
                    .frame(height: 30).frame(maxWidth: .infinity)
                if vm.pencilGrade == grade { Image(systemName: "checkmark").foregroundStyle(Theme.onEmber) }
            }
            .padding(.horizontal, 10).padding(.vertical, 10)
            .background(vm.pencilGrade == grade ? Theme.primary : Theme.surface,
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .contextMenu { favouriteButton("grade:" + grade.rawValue) }
    }

    private func isSelectedBrush(_ brush: BrushType) -> Bool {
        forEraser ? vm.eraserBrush == brush : (vm.brush == brush && vm.pencilGrade == nil)
    }
}

/// Preview of a graphite pencil grade: drawn with the real pencil ink at the
/// grade's actual width and darkness, on a paper chip so the dark grades stay
/// readable in Dark Mode.
struct PencilStrokePreview: View {
    let grade: PencilGrade
    var body: some View {
        GeometryReader { geo in
            Image(uiImage: BrushPreviewRenderer.image(for: .pencil, color: UIColor(grade.color),
                                                      size: CGSize(width: max(geo.size.width, 40),
                                                                   height: max(geo.size.height, 20)),
                                                      pointWidth: grade.pointWidth))
                .resizable()
                .frame(width: geo.size.width, height: geo.size.height)
        }
        .background(Color(white: 0.97), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

/// A sample stroke drawn with the REAL brush engine (ink + effects, or
/// particles), so every brush in the library is recognisable at a glance.
struct BrushStrokePreview: View {
    let brush: BrushType
    var color: Color
    var settings: BrushSettings? = nil
    var diameter: CGFloat? = nil

    var body: some View {
        GeometryReader { geo in
            Image(uiImage: BrushPreviewRenderer.image(for: brush, color: UIColor(color),
                                                      size: CGSize(width: max(geo.size.width, 40),
                                                                   height: max(geo.size.height, 20)),
                                                      settings: settings,
                                                      pointWidth: diameter.map { 32 * $0 / (32 + $0) }))
                .resizable()
                .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}

/// Renders + caches brush previews.
enum BrushPreviewRenderer {
    private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 96
        cache.totalCostLimit = 16 * 1024 * 1024
        return cache
    }()
    /// Debug: stroke count + bounds of the last render.
    static var lastStats: (Int, CGRect) = (0, .zero)

    static func image(for brush: BrushType, color: UIColor, size: CGSize,
                      settings: BrushSettings? = nil, pointWidth: CGFloat? = nil,
                      path: [CGPoint]? = nil, solid: Bool = false) -> UIImage {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        var key = "\(brush.rawValue)|\(Int(r * 255)),\(Int(g * 255)),\(Int(b * 255))|\(Int(size.width))x\(Int(size.height))"
        // Only static library thumbnails are cached. Slider changes otherwise
        // keep an image for every intermediate size and opacity.
        key += "|a\(a)"
        if let pointWidth { key += "|w\(pointWidth)" }
        let cacheable = settings == nil && path == nil && !solid
        if cacheable, let img = cache.object(forKey: key as NSString) { return img }

        // Squiggle across the cell (in preview points), drawn like a hand:
        // firm and slow on the downstroke, light and quick on the upstroke,
        // so each brush's pressure / speed dynamics show in its preview.
        let w = size.width, h = size.height
        let n = 60
        let pts: [CGPoint] = path ?? (0...n).map { i in
            let t = CGFloat(i) / CGFloat(n)
            return CGPoint(x: 8 + t * (w - 16), y: h / 2 + sin(t * .pi * 2) * h * 0.24)
        }
        var strokes: [PKStroke]
        if solid, !pts.isEmpty {
            strokes = [StampEngine.solid(points: pts, color: color.withAlphaComponent(1), width: pointWidth ?? 12)]
        } else if let style = settings.flatMap({ brush.stampStyle($0) }) ?? brush.stamp {
            let width = max(min(brush.defaultWidth * 0.55, h * 0.4), 2.5)
            var particles: [StampParticle] = []
            var prev: CGPoint?
            for p in pts {
                let new = StampEngine.scatter(style, from: prev, to: p, brushSize: pointWidth ?? max(width * 1.4, 16),
                                              color: color.multiplyingAlpha(brush.inkOpacity(settings)), emitted: particles.count)
                // Like the live brush: only advance once a burst was emitted.
                if !new.isEmpty || prev == nil { prev = p }
                particles += new
            }
            strokes = StampEngine.strokes(for: particles)
        } else {
            let effective = settings ?? BrushSettings.defaults(for: brush)
            let ink = brush.tool(color: color, width: 20, settings: effective).ink
            // Preview width follows the brush's own size range, so a hairline
            // pen previews thin and a bold one thick.
            let native = brush.nativeSizeRange
            let typical = native.lowerBound + 0.32 * (native.upperBound - native.lowerBound)
            let width = pointWidth ?? max(min(typical * 1.1, h * 0.42), 1.8)
            var time = 0.0
            let points = pts.enumerated().map { i, p -> PKStrokePoint in
                let phase = path == nil ? cos(CGFloat(i) / CGFloat(n) * .pi * 2) : 0.5          // +1 down … −1 up
                let pressure = 0.3 + 0.7 * (0.5 + 0.5 * phase)
                let speed = 200 + 1500 * (0.5 - 0.5 * phase)
                if i > 0 {
                    time += Double(hypot(p.x - pts[i - 1].x, p.y - pts[i - 1].y)) / Double(speed) * 4
                }
                return PKStrokePoint(location: p, timeOffset: time,
                                     size: CGSize(width: width, height: width),
                                     opacity: 1, force: pressure * 2, azimuth: .pi / 4, altitude: .pi / 3,
                                     secondaryScale: 1 / max(width, 0.1))
            }
            let stroke = PKStroke(ink: ink, path: PKStrokePath(controlPoints: points, creationDate: Date()))
            strokes = BrushStudioEngine.paint(stroke, brush: brush, settings: effective, absolute: false)
        }
        lastStats = (strokes.count, PKDrawing(strokes: strokes).bounds)
        let img = LayerCompositor.renderDrawing(PKDrawing(strokes: strokes),
                                                rect: CGRect(origin: .zero, size: size),
                                                scale: UIScreen.main.scale)
        if cacheable, let cg = img.cgImage {
            cache.setObject(img, forKey: key as NSString, cost: cg.bytesPerRow * cg.height)
        }
        return img
    }
}

@MainActor
private extension DeletionPrompt {
    static func clearLayer(_ layer: Layer, in vm: EditorViewModel) -> DeletionPrompt {
        DeletionPrompt("Clear layer “\(layer.name)”?", message: "This removes the artwork and keeps the layer.", button: "Clear") {
            if let index = vm.document.layers.firstIndex(where: { $0.id == layer.id }) {
                vm.clearLayer(index)
            }
        }
    }

    static func deleteRows(_ rows: [LayerTreeRow], in vm: EditorViewModel) -> DeletionPrompt? {
        guard let first = rows.first else { return nil }
        let page = vm.document.pages[vm.currentPage]
        var ids = Set<UUID>()
        for row in rows {
            switch row {
            case .layer(_, let id, _): ids.insert(id)
            case .group(let group, _, _):
                for index in page.layerIndices(inGroup: group.id) { ids.insert(page.layers[index].id) }
            }
        }
        guard !ids.isEmpty, ids.count < page.layers.count else { return nil }
        let title: String
        switch first {
        case .group(let group, _, _) where rows.count == 1:
            title = "Delete group “\(group.name)” and all its contents?"
        case .layer(_, let id, _) where rows.count == 1:
            guard let layer = page.layers.first(where: { $0.id == id }) else { return nil }
            title = "Delete layer “\(layer.name)”?"
        default:
            title = "Delete \(ids.count) layers?"
        }
        let message = ids.count == 1 ? "This will remove the artwork on this layer."
                                     : "This will remove the artwork on \(ids.count) layers."
        return DeletionPrompt(title, message: message) {
            guard vm.document.pages[vm.currentPage].id == page.id else { return }
            for row in rows {
                switch row {
                case .layer(_, let id, _):
                    if let i = vm.document.layers.firstIndex(where: { $0.id == id }) { vm.deleteLayer(at: i) }
                case .group(let group, _, _): vm.deleteGroup(group.id)
                }
            }
        }
    }
}

struct LayersPanel: View {
    @State private var deletion: DeletionPrompt?
    @ObservedObject var vm: EditorViewModel
    /// Set in the iPad side panel, which has a dialog header instead of a navigation bar.
    var onClose: (() -> Void)?
    private var embedded: Bool { onClose != nil }
    @State private var editMode = EditMode.inactive
    @Environment(\.dismiss) private var dismiss
    @State private var batchTransform = false
    @State private var layerQuery = ""
    @State private var showCoverage = false
    @State private var renamingGroup: UUID?
    @State private var newGroupName = ""
    /// Drag and drop (1.12): the row being dragged and where it would land.
    @State private var draggingRow: String?
    @State private var dropTarget: LayerDropTarget?
    @State private var rowHeights: [String: CGFloat] = [:]
    @State private var renamingIndex: Int?
    @State private var newLayerName = ""
    @State private var optionsFor: LayerOptionsTarget?
    @State private var editTextFor: LayerOptionsTarget?

    var body: some View {
        if let onClose {
            VStack(spacing: 0) {
                DialogHeader(title: "Layers", close: onClose) {
                    EditButton().foregroundStyle(Theme.emberInk).frame(minWidth: 44, minHeight: 44)
                    duplicateButton.font(.title3).frame(width: 40, height: 44)
                    addButton.font(.title3).frame(width: 40, height: 44)
                }
                .padding(.horizontal, DialogMetrics.inset).padding(.top, 10)
                layerList
                    .scrollContentBackground(.hidden)
                    .contentMargins(.horizontal, DialogMetrics.inset, for: .scrollContent)
                    .contentMargins(.top, 6, for: .scrollContent)
                    .listSectionSpacing(14)
            }
            .environment(\.editMode, $editMode)
        } else {
            NavigationStack {
                layerList
                    .navigationTitle("Layers")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) { EditButton() }
                        ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                        ToolbarItemGroup(placement: .topBarTrailing) { duplicateButton; addButton }
                    }
            }
        }
    }

    private var duplicateButton: some View {
        Button { vm.duplicateActiveLayer() } label: { Image(systemName: "plus.square.on.square") }
            .accessibilityLabel("Duplicate Layer")
            .disabled(!vm.canAddLayer)
    }

    private var addButton: some View {
        Button { layerQuery = ""; vm.addLayer() } label: { Image(systemName: "plus") }
            .accessibilityLabel("Add Layer")
            .disabled(!vm.canAddLayer)
    }

    private var layerList: some View {
            List {
                if vm.referenceLayerIndex != nil {
                    Section("Reference Overlay") {
                        VStack(alignment: .leading) {
                            Text("Tracing opacity: \(Int(vm.referenceOpacity * 100))%")
                                .font(.caption).foregroundStyle(Theme.mutedInk)
                            Slider(value: Binding(get: { vm.referenceOpacity },
                                                  set: { vm.updateReferenceOpacity($0) }), in: 0...1)
                        }
                    }
                }

                if vm.document.layers.count > 1 {
                    Button("Transform Multiple Layers…") { vm.commitPendingShape(); vm.commitSelection(); batchTransform = true }
                }
                Toggle("Isolate Selected Layer", isOn: $vm.isolateActiveLayer)
                Section {
                    HStack {
                        Button { showCoverage.toggle() } label: {
                            Image(systemName: "circle.lefthalf.filled")
                                .foregroundStyle(showCoverage ? Theme.emberInk : Theme.mutedInk)
                                .frame(width: 38, height: 44)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(showCoverage ? "Show layer artwork" : "Show layer masks")
                        layerSearch
                    }
                    let rows = vm.layerRows(matching: layerQuery)
                    if rows.isEmpty { Text("No matching layers").foregroundStyle(.secondary) }
                    ForEach(rows) { row in
                        if !layerQuery.isEmpty {
                            treeRow(row)
                        } else {
                            treeRow(row)
                                .background(GeometryReader { geo in
                                    Color.clear
                                        .onAppear { rowHeights[row.id] = geo.size.height }
                                        .onChange(of: geo.size.height) { _, h in rowHeights[row.id] = h }
                                })
                                .overlay { dropIndicator(row.id) }
                                .onDrag {
                                    draggingRow = row.id
                                    return NSItemProvider(object: row.id as NSString)
                                }
                                .onDrop(of: [.text], delegate: LayerRowDropDelegate(
                                    rowID: row.id, height: rowHeights[row.id] ?? 44, vm: vm,
                                    dragging: $draggingRow, target: $dropTarget))
                        }
                    }
                    .onDelete { offsets in
                        let doomed = offsets.compactMap { rows.indices.contains($0) ? rows[$0] : nil }
                        deletion = .deleteRows(doomed, in: vm)
                    }
                }
                Text("\(vm.document.layers.count) of \(vm.document.layerLimit) layers. "
                     + (vm.canAddLayer ? "Tap a layer to select it. Hold and drag a layer onto another to group them, onto a group to put it inside, or between rows to reorder; swipe left to delete."
                                       : "Layer limit reached: merge or delete a layer to add another."))
                    .accessibilityIdentifier("layerCount")
                    .font(.caption).foregroundStyle(Theme.mutedInk)
                    .listRowBackground(Color.clear)
            }
            .confirmDeletion($deletion)
            .sheet(isPresented: $batchTransform) { LayerBatchView(vm: vm) }
            .sheet(item: $optionsFor) { target in
                LayerOptionsSheet(vm: vm, index: target.index)
                    .presentationDetents([.large])
            }
            .sheet(item: $editTextFor) { target in
                TextLayerSheet(vm: vm, editingIndex: target.index)
            }
            .alert("Rename Group", isPresented: Binding(get: { renamingGroup != nil },
                                                        set: { if !$0 { renamingGroup = nil } })) {
                TextField("Group name", text: $newGroupName)
                Button("Save") {
                    if let id = renamingGroup { vm.renameGroup(id, to: newGroupName) }
                    renamingGroup = nil
                }
                Button("Cancel", role: .cancel) { renamingGroup = nil }
            }
            .alert("Rename Layer", isPresented: Binding(get: { renamingIndex != nil },
                                                        set: { if !$0 { renamingIndex = nil } })) {
                TextField("Layer name", text: $newLayerName)
                Button("Save") {
                    if let i = renamingIndex, !newLayerName.trimmingCharacters(in: .whitespaces).isEmpty {
                        vm.renameLayer(at: i, to: newLayerName)
                    }
                    renamingIndex = nil
                }
                Button("Cancel", role: .cancel) { renamingIndex = nil }
            }
    }
}

extension LayersPanel {
    private var layerSearch: some View {
        TextField("Search layers", text: $layerQuery)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .overlay(alignment: .trailing) {
                if !layerQuery.isEmpty {
                    Button { layerQuery = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.borderless).accessibilityLabel("Clear search")
                }
            }
    }

    @ViewBuilder
    func treeRow(_ row: LayerTreeRow) -> some View {
        switch row {
        case .group(let group, let depth, let count):
            LayerGroupRow(vm: vm, group: group, depth: depth, count: count, deletion: $deletion, onRename: {
                renamingGroup = group.id
                newGroupName = group.name
            })
        case .layer(let idx, _, let depth):
            if vm.document.layers.indices.contains(idx) {
                let layer = vm.document.layers[idx]
                LayerRow(vm: vm, index: idx, layer: layer, showCoverage: showCoverage, depth: depth, deletion: $deletion,
                         onRename: {
                             renamingIndex = idx
                             newLayerName = layer.name
                         },
                         onOptions: { optionsFor = LayerOptionsTarget(index: idx) },
                         onEditText: { editTextFor = LayerOptionsTarget(index: idx) },
                         onMoveText: {
                             vm.setActiveLayer(idx)
                             vm.movingTextLayerID = layer.id
                             if !embedded { dismiss() }
                         })
            }
        }
    }

    /// Where the dragged row would land: a line above / below, or a frame
    /// round the row it would be grouped with (or put inside).
    @ViewBuilder
    func dropIndicator(_ rowID: String) -> some View {
        if let t = dropTarget, t.row == rowID {
            switch t.zone {
            case .above:
                VStack { Rectangle().fill(Theme.primary).frame(height: 3); Spacer() }
                    .padding(.top, -6).allowsHitTesting(false)
            case .below:
                VStack { Spacer(); Rectangle().fill(Theme.primary).frame(height: 3) }
                    .padding(.bottom, -6).allowsHitTesting(false)
            case .onto:
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Theme.primary, lineWidth: 2)
                    .background(Theme.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                    .padding(-4).allowsHitTesting(false)
            }
        }
    }
}

struct LayerDropTarget: Equatable {
    var row: String
    var zone: LayerDropZone
}

/// Drop handling for one Layers panel row: the top 30% drops above it, the
/// bottom 30% below it, the middle onto it (group with a layer, or into a
/// group).
struct LayerRowDropDelegate: DropDelegate {
    let rowID: String
    let height: CGFloat
    let vm: EditorViewModel
    @Binding var dragging: String?
    @Binding var target: LayerDropTarget?

    private func zone(_ info: DropInfo) -> LayerDropZone {
        let y = info.location.y
        if y < height * 0.3 { return .above }
        if y > height * 0.7 { return .below }
        return .onto
    }

    func validateDrop(info: DropInfo) -> Bool { dragging != nil && dragging != rowID }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        guard dragging != nil, dragging != rowID else { return DropProposal(operation: .forbidden) }
        let t = LayerDropTarget(row: rowID, zone: zone(info))
        if target != t { target = t }
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) {
        if target?.row == rowID { target = nil }
    }

    func performDrop(info: DropInfo) -> Bool {
        defer { dragging = nil; target = nil }
        guard let dragged = dragging else { return false }
        return vm.dropLayerRow(dragged, on: rowID, zone: zone(info))
    }
}

/// A group (folder) row: tap to fold or unfold; the eye hides everything in it.
struct LayerGroupRow: View {
    @ObservedObject var vm: EditorViewModel
    let group: LayerGroup
    let depth: Int
    let count: Int
    @Binding var deletion: DeletionPrompt?
    var onRename: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button { vm.toggleGroupVisibility(group.id) } label: {
                Image(systemName: group.isVisible ? "eye" : "eye.slash")
                    .foregroundStyle(Theme.mutedInk)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(group.isVisible ? "Hide \(group.name)" : "Show \(group.name)")

            Image(systemName: group.isCollapsed ? "chevron.right" : "chevron.down")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.mutedInk)
                .frame(width: 14)
            Image(systemName: group.isCollapsed ? "folder.fill" : "folder")
                .foregroundStyle(Theme.emberInk)
                .frame(width: 44, height: 34)
                .opacity(group.isVisible ? 1 : 0.35)
            VStack(alignment: .leading, spacing: 2) {
                Text(group.name).fontWeight(.semibold).foregroundStyle(Theme.ink).lineLimit(1)
                Text("\(count) layer\(count == 1 ? "" : "s")"
                     + (group.opacity < 0.999 ? " · \(Int((group.opacity * 100).rounded()))%" : ""))
                    .font(.caption).foregroundStyle(Theme.secondary)
            }
            Spacer(minLength: 0)
            Menu {
                Button { vm.addLayer(inGroup: group.id) } label: {
                    Label("New Layer in Group", systemImage: "plus")
                }
                .disabled(!vm.canAddLayer)
                Button(action: onRename) { Label("Rename…", systemImage: "pencil") }
                Menu {
                    ForEach([1.0, 0.75, 0.5, 0.25], id: \.self) { value in
                        Button {
                            vm.setGroupOpacity(group.id, value, snapshotFirst: true)
                        } label: {
                            Label("\(Int(value * 100))%",
                                  systemImage: (group.opacity * 100).rounded() == value * 100 ? "checkmark" : "circle.lefthalf.filled")
                        }
                    }
                } label: {
                    Label("Opacity", systemImage: "circle.lefthalf.filled")
                }
                if group.parentID != nil {
                    Button { vm.moveGroupToTopLevel(group.id) } label: {
                        Label("Move Out of Group", systemImage: "arrow.up.left")
                    }
                }
                Button { vm.ungroup(group.id) } label: { Label("Ungroup", systemImage: "folder.badge.minus") }
                Button(role: .destructive) {
                    deletion = .deleteRows([.group(group, depth: depth, count: count)], in: vm)
                } label: {
                    Label("Delete Group", systemImage: "trash")
                }
                .disabled(count >= vm.document.layers.count)
            } label: {
                Image(systemName: "ellipsis.circle").foregroundStyle(Theme.mutedInk)
            }
            .accessibilityLabel("More for \(group.name)")
        }
        .padding(.leading, CGFloat(depth) * 18)
        .contentShape(Rectangle())
        .onTapGesture { withAnimation(.easeInOut(duration: 0.2)) { vm.toggleGroupCollapsed(group.id) } }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("layerGroup")
    }
}

struct LayerRow: View {
    @ObservedObject var vm: EditorViewModel
    let index: Int
    let layer: Layer
    var showCoverage: Bool
    private var preview: some View {
        let edits = layer.edits
        let hasMask = edits?.mask.isEmpty == false
        let width: CGFloat = hasMask && !showCoverage ? 36 : 58
        let size = vm.document.canvasSize
        let scale = min(width / size.width, 44 / size.height)
        return HStack(spacing: 3) {
            if !showCoverage || !hasMask {
                Image(uiImage: vm.layerThumbnail(index))
                    .renderingMode(showCoverage ? .template : .original)
                    .resizable().scaledToFit()
                    .foregroundStyle(.white)
                    .opacity(layer.opacity)
                    .frame(width: width, height: 44)
                    .background(showCoverage ? Color.black : Color(white: 0.43))
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    .accessibilityLabel(showCoverage ? "Coverage for \(layer.name)" : "Artwork for \(layer.name)")
            }
            if let edits, hasMask {
                Image(uiImage: edits.maskThumbnail(size: CGSize(width: size.width * scale, height: size.height * scale)))
                    .resizable().scaledToFit()
                    .frame(width: width, height: 44)
                    .background(Color.black)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    .overlay { if !edits.maskEnabled { Image(systemName: "slash.circle.fill").foregroundStyle(.red) } }
                    .accessibilityLabel("Layer mask")
                    .accessibilityValue(edits.maskEnabled ? "Enabled" : "Disabled")
            }
        }
        .opacity(layer.isVisible ? 1 : 0.45)
    }
    var depth: Int = 0
    @Binding var deletion: DeletionPrompt?
    var onRename: () -> Void
    var onOptions: () -> Void
    var onEditText: () -> Void = {}
    var onMoveText: () -> Void = {}

    var body: some View {
        HStack(spacing: 10) {
            Button {
                vm.document.layers[index].isVisible.toggle()
            } label: {
                Image(systemName: layer.isVisible ? "eye" : "eye.slash")
                    .foregroundStyle(Theme.mutedInk)
            }
            .buttonStyle(.plain)

            preview

            // Plain text (NOT a TextField): tapping a row must select the
            // layer, never focus a text editor / pop the keyboard. Renaming
            // lives behind the row menu.
            VStack(alignment: .leading, spacing: 2) {
                Text(layer.name)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    if layer.isReference {
                        Text("Reference").font(.caption).foregroundStyle(Theme.secondary)
                    }
                    if layer.isLocked {
                        Image(systemName: "lock.fill").font(.caption).foregroundStyle(Theme.secondary)
                    }
                    if let edits = layer.edits {
                        if edits.adjusted {
                            Image(systemName: "slider.horizontal.3").accessibilityLabel("Colour adjustment")
                                .opacity(edits.adjustmentEnabled ? 1 : 0.4)
                        }
                    }
                    if layer.isClipped == true {
                        Label("Clipped", systemImage: "arrow.turn.left.down")
                            .font(.caption).foregroundStyle(Theme.secondary)
                    }
                    if layer.isAlphaLocked == true {
                        Label("Alpha Lock", systemImage: "checkerboard.rectangle")
                            .font(.caption).foregroundStyle(Theme.secondary)
                    }
                    if layer.isFillReference == true {
                        Label("Fill Ref", systemImage: "scope")
                            .font(.caption).foregroundStyle(Theme.secondary)
                    }
                    if layer.text != nil {
                        Image(systemName: "textformat").font(.caption).foregroundStyle(Theme.secondary)
                    }
                }
            }
            Spacer(minLength: 0)

            // Blend-mode badge (tap for Layer Options), like Procreate's N.
            Button(action: onOptions) {
                Text(layer.blend.badge)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(layer.blend == .normal ? Theme.mutedInk : Theme.emberInk)
                    .frame(minWidth: 26, minHeight: 26)
                    .background(Theme.ink.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Layer options, blend \(layer.blend.title)")

            if index == vm.activeIndex {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.emberInk)
            }
            Menu {
                Button(action: onOptions) { Label("Layer Options…", systemImage: "slider.horizontal.3") }
                if index > 0 {
                    Button { vm.toggleClipping(index) } label: {
                        Label(layer.isClipped == true ? "Release Clipping Mask" : "Clipping Mask",
                              systemImage: "arrow.turn.left.down")
                    }
                    Button { vm.mergeDown(index) } label: {
                        Label("Merge Down", systemImage: "arrow.down.to.line.compact")
                    }
                }
                Button { vm.duplicateLayer(at: index) } label: {
                    Label("Duplicate", systemImage: "plus.square.on.square")
                }
                Button { vm.toggleAlphaLock(index) } label: {
                    Label(layer.isAlphaLocked == true ? "Disable Alpha Lock" : "Alpha Lock",
                          systemImage: "checkerboard.rectangle")
                }
                Button { vm.toggleFillReference(index) } label: {
                    Label(layer.isFillReference == true ? "Clear Fill Reference" : "Fill Reference",
                          systemImage: "scope")
                }
                if layer.text != nil {
                    Button(action: onEditText) { Label("Edit Text…", systemImage: "textformat") }
                    Button(action: onMoveText) { Label("Move Text", systemImage: "arrow.up.and.down.and.arrow.left.and.right") }
                }
                Button { deletion = .clearLayer(layer, in: vm) } label: { Label("Clear", systemImage: "eraser") }
                Button { vm.setActiveLayer(index) } label: { Label("Select", systemImage: "hand.tap") }
                Button(action: onRename) { Label("Rename…", systemImage: "pencil") }
                Menu("Arrange") {
                    Button("Bring to Front") { vm.moveLayer(from: IndexSet(integer: index), to: vm.document.layers.count) }
                        .disabled(index == vm.document.layers.count - 1)
                    Button("Bring Forward") { vm.moveLayer(from: IndexSet(integer: index), to: index + 2) }
                        .disabled(index == vm.document.layers.count - 1)
                    Button("Send Backward") { vm.moveLayer(from: IndexSet(integer: index), to: index - 1) }
                        .disabled(index == 0)
                    Button("Send to Back") { vm.moveLayer(from: IndexSet(integer: index), to: 0) }
                        .disabled(index == 0)
                }
                Menu {
                    Button { vm.newGroup(containingLayer: index) } label: {
                        Label("New Group", systemImage: "folder.badge.plus")
                    }
                    ForEach(vm.document.layerGroups.filter { $0.id != layer.groupID }) { g in
                        Button { vm.moveLayer(layer.id, toGroup: g.id) } label: {
                            Label(g.name, systemImage: "folder")
                        }
                    }
                    if layer.groupID != nil {
                        Button { vm.moveLayer(layer.id, toGroup: nil) } label: {
                            Label("Remove from Group", systemImage: "folder.badge.minus")
                        }
                    }
                } label: {
                    Label("Group", systemImage: "folder")
                }
                Button { vm.document.layers[index].isLocked.toggle() } label: {
                    Label(layer.isLocked ? "Unlock" : "Lock", systemImage: layer.isLocked ? "lock.open" : "lock")
                }
                Menu {
                    Button(action: onOptions) {
                        let percent = Int((layer.opacity * 100).rounded())
                        Label("Custom… (\(percent)%)", systemImage: [25, 50, 75, 100].contains(percent) ? "slider.horizontal.3" : "checkmark")
                    }
                    ForEach([1.0, 0.75, 0.5, 0.25], id: \.self) { value in
                        Button {
                            vm.setLayerOpacity(index, value, snapshotFirst: true)
                        } label: {
                            Label("\(Int(value * 100))%",
                                  systemImage: (layer.opacity * 100).rounded() == value * 100 ? "checkmark" : "circle.lefthalf.filled")
                        }
                    }
                } label: {
                    Label("Opacity", systemImage: "circle.lefthalf.filled")
                }
                Button(role: .destructive) { deletion = .deleteRows([.layer(index: index, id: layer.id, depth: depth)], in: vm) } label: {
                    Label("Delete Layer", systemImage: "trash")
                }
                .disabled(vm.document.layers.count <= 1)
            } label: {
                Image(systemName: "ellipsis.circle").foregroundStyle(Theme.mutedInk)
            }
            .accessibilityLabel("More for \(layer.name)")
        }
        .padding(.leading, CGFloat(depth) * 18)
        .contentShape(Rectangle())
        .onTapGesture { vm.setActiveLayer(index) }
        .listRowBackground(index == vm.activeIndex ? Theme.primary.opacity(0.22) : Theme.surface)
    }
}

struct LayerOptionsTarget: Identifiable {
    let index: Int
    var id: Int { index }
}

/// Procreate-style Layer Options: opacity slider + blend modes, plus
/// clipping mask, merge down and clear.
struct LayerOptionsSheet: View {
    @State private var deletion: DeletionPrompt?
    @ObservedObject var vm: EditorViewModel
    let index: Int
    @Environment(\.dismiss) private var dismiss
    @State private var opacity: Double = 1
    @State private var editingOpacity = false

    private var layer: Layer? {
        vm.document.layers.indices.contains(index) ? vm.document.layers[index] : nil
    }

    var body: some View {
        NavigationStack {
            List {
                if let layer {
                    Section("Opacity") {
                        HStack {
                            Slider(value: $opacity, in: 0...1) { editing in
                                // One undo step per drag.
                                if editing && !editingOpacity { vm.setLayerOpacity(index, opacity, snapshotFirst: true) }
                                editingOpacity = editing
                            }
                            .onChange(of: opacity) { _, v in vm.setLayerOpacity(index, v) }
                            ExactValue(title: "Opacity", value: Binding(get: { opacity * 100 }, set: {
                                vm.snapshot()
                                opacity = $0 / 100
                            }), range: 0...100, suffix: "%")
                                .font(.subheadline.monospacedDigit())
                                .frame(width: 44, alignment: .trailing)
                        }
                    }
                    Section("Editable effects") {
                        NavigationLink {
                            LayerEditsView(vm: vm, layer: layer)
                        } label: {
                            Label("Mask and colour adjustment", systemImage: "circle.lefthalf.filled")
                        }
                        .disabled(layer.isLocked || layer.isReference)
                    }
                    Section("Layer") {
                        Toggle("Alpha Lock", isOn: Binding(get: { layer.isAlphaLocked == true },
                                                           set: { _ in vm.toggleAlphaLock(index) }))
                        Toggle("Fill Reference", isOn: Binding(get: { layer.isFillReference == true },
                                                               set: { _ in vm.toggleFillReference(index) }))
                        Button { vm.duplicateLayer(at: index); dismiss() } label: {
                            Label("Duplicate Layer", systemImage: "plus.square.on.square")
                        }
                    }
                    Section("Blend Mode") {
                        ForEach(LayerBlendMode.allCases) { mode in
                            Button { vm.setBlendMode(index, mode) } label: {
                                HStack {
                                    Text(mode.title).foregroundStyle(Theme.ink)
                                    Spacer()
                                    Text(mode.badge).font(.caption.weight(.bold)).foregroundStyle(Theme.mutedInk)
                                    if layer.blend == mode {
                                        Image(systemName: "checkmark").foregroundStyle(Theme.emberInk)
                                    }
                                }
                            }
                        }
                    }
                    Section {
                        if index > 0 {
                            Toggle("Clipping Mask", isOn: Binding(get: { layer.isClipped == true },
                                                                  set: { _ in vm.toggleClipping(index) }))
                            Button { vm.mergeDown(index); dismiss() } label: {
                                Label("Merge Down", systemImage: "arrow.down.to.line.compact")
                            }
                        }
                        Button(role: .destructive) { deletion = .clearLayer(layer, in: vm) } label: {
                            Label("Clear Layer", systemImage: "eraser")
                        }
                    }
                }
            }
            .confirmDeletion($deletion)
            .navigationTitle(layer?.name ?? "Layer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onAppear { opacity = layer?.opacity ?? 1 }
        }
    }
}

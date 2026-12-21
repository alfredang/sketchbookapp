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
/// brush can erase), with the Standard vector eraser pinned on top.
struct BrushPickerContent: View {
    @ObservedObject var vm: EditorViewModel
    @State private var category: BrushType.Category = .sparkles
    @State private var studio = false
    @State private var studioSet = StudioBrushSet.all[0]
    @State private var settingsFor: BrushType?

    /// The library is choosing the eraser's brush.
    private var forEraser: Bool { vm.toolMode == .erase }

    var body: some View {
        VStack(spacing: 0) {
            if forEraser { eraserBar } else { settingsBar }
            Divider()
            if forEraser { standardEraserRow; Divider() }
            Picker("Brush collection", selection: $studio) {
                Text("Classic").tag(false)
                Text("Studio").tag(true)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 8).padding(.vertical, 6)
            library
        }
        .sheet(item: $settingsFor) { brush in
            BrushSettingsView(vm: vm, brush: brush)
                .presentationDetents([.large])
        }
    }

    /// Current brush + its Brush Settings entry point.
    private var settingsBar: some View {
        HStack(spacing: 8) {
            Image(systemName: vm.brush.systemImage).foregroundStyle(Theme.primary)
            Text(vm.pencilGrade.map { "Pencil \($0.title)" } ?? vm.brush.title)
                .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1)
            if BrushSettingsStore.isCustomised(vm.brush) {
                Text("Custom").font(.caption2.weight(.semibold)).foregroundStyle(Theme.secondary)
            }
            Spacer()
            Button { settingsFor = vm.brush } label: {
                Label("Brush Settings", systemImage: "slider.horizontal.3")
                    .font(.subheadline.weight(.medium))
            }
            .accessibilityLabel("Brush Settings")
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(Theme.surface)
    }

    /// Eraser mode: the eraser's brush + its Brush Settings.
    private var eraserBar: some View {
        HStack(spacing: 8) {
            Image(systemName: vm.eraserBrush?.systemImage ?? "eraser").foregroundStyle(Theme.primary)
            Text(vm.eraserBrush.map { "Erase with \($0.title)" } ?? "Standard Eraser")
                .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1)
            Spacer()
            if let b = vm.eraserBrush {
                Button { settingsFor = b } label: {
                    Label("Brush Settings", systemImage: "slider.horizontal.3")
                        .font(.subheadline.weight(.medium))
                }
                .accessibilityLabel("Eraser Brush Settings")
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(Theme.surface)
    }

    /// PencilKit's vector eraser: strokes stay editable, but it can't erase
    /// fills, photos or text, and has no texture.
    private var standardEraserRow: some View {
        let selected = vm.eraserBrush == nil
        return Button { vm.selectEraserBrush(nil) } label: {
            HStack(spacing: 10) {
                Image(systemName: "eraser").font(.title3)
                    .foregroundStyle(selected ? .white : Theme.primary)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Standard Eraser").font(.subheadline.weight(.semibold))
                        .foregroundStyle(selected ? .white : Theme.ink)
                    Text(selected
                         ? "Keeps strokes editable. Pick a brush below to erase with its texture, and to erase fills, photos and text."
                         : "Keeps strokes editable. Brush erasers flatten the layer.")
                        .font(.caption)
                        .foregroundStyle(selected ? .white.opacity(0.85) : Theme.mutedInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if selected { Image(systemName: "checkmark").font(.caption).foregroundStyle(.white) }
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(selected ? Theme.primary : Theme.surface,
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .padding(8)
        .accessibilityLabel("Standard Eraser")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func categoryRow(_ title: String, icon: String, selected: Bool,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon).font(.caption).frame(width: 16)
                Text(title).font(.caption.weight(selected ? .semibold : .regular)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .foregroundStyle(selected ? .white : Theme.ink)
            .padding(.horizontal, 8).padding(.vertical, 9)
            .background(selected ? Theme.primary : .clear, in: RoundedRectangle(cornerRadius: 9))
        }
        .accessibilityLabel("\(title) brushes")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var library: some View {
        HStack(spacing: 0) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    if studio {
                        ForEach(StudioBrushSet.all) { group in
                            categoryRow(group.title, icon: group.brushes.first?.systemImage ?? "paintbrush",
                                        selected: studioSet.id == group.id) { studioSet = group }
                        }
                    } else {
                        ForEach(BrushType.Category.allCases) { cat in
                            categoryRow(cat.rawValue, icon: icon(for: cat), selected: category == cat) {
                                category = cat
                            }
                        }
                    }
                }
                .padding(6)
            }
            .id(studio)
            .frame(width: 124)
            .background(Theme.surface.opacity(0.6))

            Divider()

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    // The eraser takes the plain pencil brush (grades set a colour).
                    let brushes = studio ? studioSet.brushes : BrushType.brushes(in: category)
                    ForEach(brushes.filter { forEraser || $0 != .pencil }) { brush in
                        brushRow(brush)
                    }
                    if !studio && category == .sketching && !forEraser {
                        Text("PENCILS").font(.caption.weight(.semibold)).foregroundStyle(Theme.mutedInk)
                            .padding(.top, 8)
                        ForEach(PencilGrade.allCases) { grade in pencilRow(grade) }
                    }
                }
                .padding(8)
            }
            .id(studio ? studioSet.id : category.rawValue)
        }
        .onChange(of: forEraser ? vm.eraserBrush?.id : vm.brush.id, initial: true) { _, _ in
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
            if forEraser { vm.selectEraserBrush(brush) } else { vm.selectBrush(brush) }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(brush.title)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(selected ? .white : Theme.ink)
                    Spacer()
                    if selected { Image(systemName: "checkmark").font(.caption).foregroundStyle(.white) }
                }
                BrushStrokePreview(brush: brush, color: selected ? .white : Theme.ink)
                    .frame(height: 38).frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(selected ? Theme.primary : Theme.surface,
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .accessibilityLabel(brush.title)
        .contextMenu {
            Button { settingsFor = brush } label: { Label("Brush Settings…", systemImage: "slider.horizontal.3") }
        }
    }

    private func pencilRow(_ grade: PencilGrade) -> some View {
        Button {
            vm.selectPencilGrade(grade)
        } label: {
            HStack(spacing: 10) {
                Text("Pencil \(grade.title)")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(vm.pencilGrade == grade ? .white : Theme.ink)
                    .frame(width: 84, alignment: .leading)
                PencilStrokePreview(grade: grade)
                    .frame(height: 30).frame(maxWidth: .infinity)
                if vm.pencilGrade == grade { Image(systemName: "checkmark").foregroundStyle(.white) }
            }
            .padding(.horizontal, 10).padding(.vertical, 10)
            .background(vm.pencilGrade == grade ? Theme.primary : Theme.surface,
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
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
    private static var cache: [String: UIImage] = [:]
    /// Debug: stroke count + bounds of the last render.
    static var lastStats: (Int, CGRect) = (0, .zero)

    static func image(for brush: BrushType, color: UIColor, size: CGSize,
                      settings: BrushSettings? = nil, pointWidth: CGFloat? = nil) -> UIImage {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        var key = "\(brush.rawValue)|\(Int(r * 255)),\(Int(g * 255)),\(Int(b * 255))|\(Int(size.width))x\(Int(size.height))"
        // Only static library thumbnails are cached. Slider changes otherwise
        // keep an image for every intermediate size and opacity.
        key += "|a\(a)"
        if let pointWidth { key += "|w\(pointWidth)" }
        if settings == nil, let img = cache[key] { return img }

        // Squiggle across the cell (in preview points), drawn like a hand:
        // firm and slow on the downstroke, light and quick on the upstroke,
        // so each brush's pressure / speed dynamics show in its preview.
        let w = size.width, h = size.height
        let n = 60
        let pts: [CGPoint] = (0...n).map { i in
            let t = CGFloat(i) / CGFloat(n)
            return CGPoint(x: 8 + t * (w - 16), y: h / 2 + sin(t * .pi * 2) * h * 0.24)
        }
        var strokes: [PKStroke]
        if let style = settings.flatMap({ brush.stampStyle($0) }) ?? brush.stamp {
            let width = max(min(brush.defaultWidth * 0.55, h * 0.4), 2.5)
            var particles: [StampParticle] = []
            var prev: CGPoint?
            for p in pts {
                let new = StampEngine.scatter(style, from: prev, to: p, brushSize: pointWidth ?? max(width * 1.4, 16),
                                              color: color.multiplyingAlpha(brush.inkOpacity(settings)))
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
                let phase = cos(CGFloat(i) / CGFloat(n) * .pi * 2)          // +1 down … −1 up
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
            var stroke = PKStroke(ink: ink, path: PKStrokePath(controlPoints: points, creationDate: Date()))
            stroke = BrushDynamicsEngine.apply(stroke, effective.dynamics(for: brush), taper: effective.taper)
            strokes = StrokeEffects.apply(brush.effects, to: [stroke])
        }
        lastStats = (strokes.count, PKDrawing(strokes: strokes).bounds)
        let img = LayerCompositor.renderDrawing(PKDrawing(strokes: strokes),
                                                rect: CGRect(origin: .zero, size: size),
                                                scale: UIScreen.main.scale)
        if settings == nil { cache[key] = img }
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

    static func deleteLayers(_ layers: [Layer], in vm: EditorViewModel) -> DeletionPrompt {
        let ids = Set(layers.map(\.id))
        let title = layers.count == 1 ? "Delete layer “\(layers[0].name)”?" : "Delete \(layers.count) layers?"
        return DeletionPrompt(title, message: "Artwork on the selected layers will be removed. Other layers will be kept.") {
            let indices = vm.document.layers.indices.filter { ids.contains(vm.document.layers[$0].id) }
            guard indices.count < vm.document.layers.count else { return }
            for index in indices.reversed() { vm.deleteLayer(at: index) }
        }
    }
}

struct LayersPanel: View {
    @State private var deletion: DeletionPrompt?
    @ObservedObject var vm: EditorViewModel
    /// When embedded in the iPad side panel we don't take the full title size.
    var embedded = false
    @Environment(\.dismiss) private var dismiss
    @State private var batchTransform = false
    @State private var groupingIndex: Int?
    @State private var newGroupName = ""
    @State private var renamingIndex: Int?
    @State private var newLayerName = ""
    @State private var optionsFor: LayerOptionsTarget?
    @State private var editTextFor: LayerOptionsTarget?

    var body: some View {
        NavigationStack {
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

                if !vm.groupNames.isEmpty {
                    Section("Groups") {
                        ForEach(vm.groupNames, id: \.self) { group in
                            HStack {
                                Image(systemName: "folder").foregroundStyle(Theme.primary)
                                Text(group).foregroundStyle(Theme.ink)
                                Spacer()
                                Button { vm.toggleGroupVisibility(group) } label: {
                                    Image(systemName: "eye").foregroundStyle(Theme.mutedInk)
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                }

                if vm.document.layers.count > 1 {
                    Button("Transform Multiple Layers…") { vm.commitPendingShape(); vm.commitSelection(); batchTransform = true }
                }
                Section("Layers") {
                    ForEach(Array(vm.document.layers.enumerated()), id: \.element.id) { idx, layer in
                        LayerRow(vm: vm, index: idx, layer: layer, deletion: $deletion,
                                 onGroup: {
                                     groupingIndex = idx
                                     newGroupName = layer.groupName ?? ""
                                 },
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
                            .deleteDisabled(vm.document.layers.count <= 1)
                    }
                    .onDelete { offsets in
                        guard !offsets.isEmpty, offsets.count < vm.document.layers.count else { return }
                        deletion = .deleteLayers(offsets.map { vm.document.layers[$0] }, in: vm)
                    }
                    .onMove { source, dest in vm.moveLayer(from: source, to: dest) }
                }
                Text("\(vm.document.layers.count) of \(vm.document.layerLimit) layers. "
                     + (vm.canAddLayer ? "Tap a layer to select it. Hold and drag to reorder; swipe left to delete."
                                       : "Layer limit reached: merge or delete a layer to add another."))
                    .accessibilityIdentifier("layerCount")
                    .font(.caption).foregroundStyle(Theme.mutedInk)
                    .listRowBackground(Color.clear)
            }
            .confirmDeletion($deletion)
            .navigationTitle("Layers")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { EditButton() }
                if !embedded {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { vm.duplicateActiveLayer() } label: { Image(systemName: "plus.square.on.square") }
                        .accessibilityLabel("Duplicate Layer")
                        .disabled(!vm.canAddLayer)
                    Button { vm.addLayer() } label: { Image(systemName: "plus") }
                        .accessibilityLabel("Add Layer")
                        .disabled(!vm.canAddLayer)
                }
            }
            .sheet(isPresented: $batchTransform) { LayerBatchView(vm: vm) }
            .sheet(item: $optionsFor) { target in
                LayerOptionsSheet(vm: vm, index: target.index)
                    .presentationDetents([.large])
            }
            .sheet(item: $editTextFor) { target in
                TextLayerSheet(vm: vm, editingIndex: target.index)
            }
            .alert("Group Name", isPresented: Binding(get: { groupingIndex != nil },
                                                      set: { if !$0 { groupingIndex = nil } })) {
                TextField("Group name (empty to ungroup)", text: $newGroupName)
                Button("Save") {
                    if let i = groupingIndex { vm.setGroup(at: i, to: newGroupName) }
                    groupingIndex = nil
                }
                Button("Cancel", role: .cancel) { groupingIndex = nil }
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
}

struct LayerRow: View {
    @ObservedObject var vm: EditorViewModel
    let index: Int
    let layer: Layer
    @Binding var deletion: DeletionPrompt?
    var onGroup: () -> Void
    var onRename: () -> Void
    var onOptions: () -> Void
    var onEditText: () -> Void = {}
    var onMoveText: () -> Void = {}

    var body: some View {
        let depth = vm.document.layers.depth(at: index)
        let next = vm.document.layers.subtree(at: index).upperBound
        let hasNext = next < vm.document.layers.count && vm.document.layers[next].parentID == layer.parentID
        let hasPrevious = vm.document.layers.prefix(index).contains { $0.parentID == layer.parentID }
        HStack(spacing: 10) {
            Button {
                vm.document.layers[index].isVisible.toggle()
            } label: {
                Image(systemName: layer.isVisible ? "eye" : "eye.slash")
                    .foregroundStyle(Theme.mutedInk)
            }
            .buttonStyle(.plain)

            if depth > 0 {
                Image(systemName: "arrow.turn.down.right")
                    .font(.caption).foregroundStyle(Theme.primary)
                    .padding(.leading, CGFloat(min(depth - 1, 3)) * 6)
                    .accessibilityLabel("Sublayer, level \(depth)")
            }
            // Procreate-style content preview.
            Image(uiImage: vm.layerThumbnail(index))
                .resizable()
                .scaledToFit()
                .frame(width: depth > 0 ? 30 : 44, height: 34)
                .background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .stroke(Theme.ink.opacity(0.15), lineWidth: 0.5))
                .opacity(layer.isVisible ? 1 : 0.35)

            // Plain text (NOT a TextField): tapping a row must select the
            // layer, never focus a text editor / pop the keyboard. Renaming
            // lives behind the row menu.
            VStack(alignment: .leading, spacing: 2) {
                Text(layer.name)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    if let g = layer.groupName {
                        Label(g, systemImage: "folder").font(.caption2).foregroundStyle(Theme.secondary)
                    }
                    if layer.isReference {
                        Text("Reference").font(.caption2).foregroundStyle(Theme.secondary)
                    }
                    if layer.isLocked {
                        Image(systemName: "lock.fill").font(.caption2).foregroundStyle(Theme.secondary)
                    }
                    if layer.isClipped == true {
                        Label("Clipped", systemImage: "arrow.turn.left.down")
                            .font(.caption2).foregroundStyle(Theme.secondary)
                    }
                    if layer.isAlphaLocked == true {
                        Label("Alpha Lock", systemImage: "checkerboard.rectangle")
                            .font(.caption2).foregroundStyle(Theme.secondary)
                    }
                    if layer.isFillReference == true {
                        Label("Fill Ref", systemImage: "scope")
                            .font(.caption2).foregroundStyle(Theme.secondary)
                    }
                    if layer.text != nil {
                        Image(systemName: "textformat").font(.caption2).foregroundStyle(Theme.secondary)
                    }
                }
            }
            Spacer(minLength: 0)

            // Blend-mode badge (tap for Layer Options), like Procreate's N.
            Button(action: onOptions) {
                Text(layer.blend.badge)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(layer.blend == .normal ? Theme.mutedInk : Theme.primary)
                    .frame(minWidth: 26, minHeight: 26)
                    .background(Theme.ink.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Layer options, blend \(layer.blend.title)")

            if index == vm.activeIndex {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.primary)
            }
            Menu {
                Button(action: onOptions) { Label("Layer Options…", systemImage: "slider.horizontal.3") }
                if !layer.isReference {
                    Button { vm.addSublayer(to: index) } label: {
                        Label("Add Sublayer", systemImage: "plus.square.on.square")
                    }
                    .disabled(!vm.canAddLayer)
                }
                if layer.parentID != nil {
                    Button { vm.detachSublayer(at: index) } label: {
                        Label("Move to Top Level", systemImage: "arrow.turn.up.left")
                    }
                }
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
                        .disabled(!hasNext)
                    Button("Bring Forward") { vm.moveLayer(from: IndexSet(integer: index), to: next + 1) }
                        .disabled(!hasNext)
                    Button("Send Backward") { vm.moveLayer(from: IndexSet(integer: index), to: index - 1) }
                        .disabled(!hasPrevious)
                    Button("Send to Back") { vm.moveLayer(from: IndexSet(integer: index), to: 0) }
                        .disabled(!hasPrevious)
                }
                Button(action: onGroup) { Label("Move to Group…", systemImage: "folder.badge.plus") }
                if layer.groupName != nil {
                    Button { vm.setGroup(at: index, to: nil) } label: { Label("Ungroup", systemImage: "folder.badge.minus") }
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
                Button(role: .destructive) { deletion = .deleteLayers([layer], in: vm) } label: {
                    Label("Delete Layer", systemImage: "trash")
                }
                .disabled(vm.document.layers.count <= 1)
            } label: {
                Image(systemName: "ellipsis.circle").foregroundStyle(Theme.mutedInk)
            }
            .accessibilityLabel("More for \(layer.name)")
        }
        .contentShape(Rectangle())
        .onTapGesture { vm.setActiveLayer(index) }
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
                                        Image(systemName: "checkmark").foregroundStyle(Theme.primary)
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

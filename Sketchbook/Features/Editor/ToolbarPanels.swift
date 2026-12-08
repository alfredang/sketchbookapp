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
                .navigationTitle("Brushes")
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
struct BrushPickerContent: View {
    @ObservedObject var vm: EditorViewModel
    @State private var category: BrushType.Category = .sparkles

    var body: some View {
        HStack(spacing: 0) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(BrushType.Category.allCases) { cat in
                        Button { category = cat } label: {
                            HStack(spacing: 8) {
                                Image(systemName: icon(for: cat))
                                    .font(.caption).frame(width: 16)
                                Text(cat.rawValue)
                                    .font(.caption.weight(category == cat ? .semibold : .regular))
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .foregroundStyle(category == cat ? .white : Theme.ink)
                            .padding(.horizontal, 8).padding(.vertical, 9)
                            .background(category == cat ? Theme.primary : .clear,
                                        in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        }
                        .accessibilityLabel("\(cat.rawValue) brushes")
                    }
                }
                .padding(6)
            }
            .frame(width: 124)
            .background(Theme.surface.opacity(0.6))

            Divider()

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(BrushType.brushes(in: category).filter { $0 != .pencil }) { brush in
                        brushRow(brush)
                    }
                    if category == .sketching {
                        Text("PENCILS").font(.caption.weight(.semibold)).foregroundStyle(Theme.mutedInk)
                            .padding(.top, 8)
                        ForEach(PencilGrade.allCases) { grade in pencilRow(grade) }
                    }
                }
                .padding(8)
            }
        }
        .onAppear {
            if vm.pencilGrade != nil { category = .sketching } else { category = vm.brush.category }
        }
    }

    private func icon(for c: BrushType.Category) -> String {
        BrushType.brushes(in: c).first?.systemImage ?? "paintbrush"
    }

    @ViewBuilder
    private func brushRow(_ brush: BrushType) -> some View {
        let selected = isSelectedBrush(brush)
        Button {
            vm.selectBrush(brush)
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
        vm.brush == brush && vm.pencilGrade == nil
    }
}

/// Preview squiggle for a graphite pencil grade (darkness + width).
struct PencilStrokePreview: View {
    let grade: PencilGrade
    var body: some View {
        Canvas { ctx, size in
            let midY = size.height / 2
            var p = Path()
            p.move(to: CGPoint(x: 6, y: midY))
            p.addCurve(to: CGPoint(x: size.width - 6, y: midY),
                       control1: CGPoint(x: size.width * 0.33, y: midY - size.height * 0.42),
                       control2: CGPoint(x: size.width * 0.66, y: midY + size.height * 0.42))
            ctx.stroke(p, with: .color(grade.color.opacity(0.8)),
                       style: StrokeStyle(lineWidth: grade.width, lineCap: .round, lineJoin: .round))
        }
    }
}

/// A sample stroke drawn with the REAL brush engine (ink + effects, or
/// particles), so every brush in the library is recognisable at a glance.
struct BrushStrokePreview: View {
    let brush: BrushType
    var color: Color

    var body: some View {
        GeometryReader { geo in
            Image(uiImage: BrushPreviewRenderer.image(for: brush, color: UIColor(color),
                                                      size: CGSize(width: max(geo.size.width, 40),
                                                                   height: max(geo.size.height, 20))))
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

    static func image(for brush: BrushType, color: UIColor, size: CGSize) -> UIImage {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        let key = "\(brush.rawValue)|\(Int(r * 255)),\(Int(g * 255)),\(Int(b * 255))|\(Int(size.width))x\(Int(size.height))"
        if let img = cache[key] { return img }

        // Squiggle across the cell (in preview points).
        let w = size.width, h = size.height
        let pts: [CGPoint] = (0...40).map { i in
            let t = CGFloat(i) / 40
            return CGPoint(x: 8 + t * (w - 16), y: h / 2 + sin(t * .pi * 2) * h * 0.24)
        }
        let width = max(min(brush.defaultWidth * 0.55, h * 0.4), 2.5)
        var strokes: [PKStroke]
        if let style = brush.stamp {
            var particles: [StampParticle] = []
            var prev: CGPoint?
            for p in pts {
                let new = StampEngine.scatter(style, from: prev, to: p, brushSize: max(width * 1.4, 16),
                                              color: color)
                // Like the live brush: only advance once a burst was emitted.
                if !new.isEmpty || prev == nil { prev = p }
                particles += new
            }
            strokes = StampEngine.strokes(for: particles)
        } else {
            let ink = brush.tool(color: color, width: 20).ink
            let points = pts.enumerated().map { i, p -> PKStrokePoint in
                let taper = min(1, CGFloat(min(i, 40 - i)) / 6 + 0.35)
                return PKStrokePoint(location: p, timeOffset: Double(i) / 60,
                                     size: CGSize(width: width * taper, height: width * taper),
                                     opacity: 1, force: 1, azimuth: .pi / 4, altitude: .pi / 3)
            }
            let stroke = PKStroke(ink: ink, path: PKStrokePath(controlPoints: points, creationDate: Date()))
            strokes = StrokeEffects.apply(brush.effects, to: [stroke])
        }
        lastStats = (strokes.count, PKDrawing(strokes: strokes).bounds)
        let img = LayerCompositor.renderDrawing(PKDrawing(strokes: strokes),
                                                rect: CGRect(origin: .zero, size: size),
                                                scale: UIScreen.main.scale)
        cache[key] = img
        return img
    }
}

struct LayersPanel: View {
    @ObservedObject var vm: EditorViewModel
    /// When embedded in the iPad side panel we don't take the full title size.
    var embedded = false
    @Environment(\.dismiss) private var dismiss
    @State private var groupingIndex: Int?
    @State private var newGroupName = ""
    @State private var renamingIndex: Int?
    @State private var newLayerName = ""
    @State private var optionsFor: LayerOptionsTarget?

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

                Section("Layers") {
                    ForEach(Array(vm.document.layers.enumerated()), id: \.element.id) { idx, layer in
                        LayerRow(vm: vm, index: idx, layer: layer,
                                 onGroup: {
                                     groupingIndex = idx
                                     newGroupName = layer.groupName ?? ""
                                 },
                                 onRename: {
                                     renamingIndex = idx
                                     newLayerName = layer.name
                                 },
                                 onOptions: { optionsFor = LayerOptionsTarget(index: idx) })
                    }
                    .onDelete { offsets in offsets.forEach { vm.deleteLayer(at: $0) } }
                    .onMove { source, dest in vm.moveLayer(from: source, to: dest) }
                }
                Text("Tap a layer to select it. Hold and drag to reorder; swipe left to delete.")
                    .font(.caption).foregroundStyle(Theme.mutedInk)
                    .listRowBackground(Color.clear)
            }
            .navigationTitle("Layers")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { EditButton() }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { vm.duplicateActiveLayer() } label: { Image(systemName: "plus.square.on.square") }
                    Button { vm.addLayer() } label: { Image(systemName: "plus") }
                }
            }
            .sheet(item: $optionsFor) { target in
                LayerOptionsSheet(vm: vm, index: target.index)
                    .presentationDetents([.medium, .large])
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
    var onGroup: () -> Void
    var onRename: () -> Void
    var onOptions: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button {
                vm.document.layers[index].isVisible.toggle()
            } label: {
                Image(systemName: layer.isVisible ? "eye" : "eye.slash")
                    .foregroundStyle(Theme.mutedInk)
            }
            .buttonStyle(.plain)

            // Procreate-style content preview.
            Image(uiImage: vm.layerThumbnail(index))
                .resizable()
                .scaledToFit()
                .frame(width: 44, height: 34)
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
                if index > 0 {
                    Button { vm.toggleClipping(index) } label: {
                        Label(layer.isClipped == true ? "Release Clipping Mask" : "Clipping Mask",
                              systemImage: "arrow.turn.left.down")
                    }
                    Button { vm.mergeDown(index) } label: {
                        Label("Merge Down", systemImage: "arrow.down.to.line.compact")
                    }
                }
                Button { vm.clearLayer(index) } label: { Label("Clear", systemImage: "eraser") }
                Button { vm.setActiveLayer(index) } label: { Label("Select", systemImage: "hand.tap") }
                Button(action: onRename) { Label("Rename…", systemImage: "pencil") }
                Button(action: onGroup) { Label("Move to Group…", systemImage: "folder.badge.plus") }
                if layer.groupName != nil {
                    Button { vm.setGroup(at: index, to: nil) } label: { Label("Ungroup", systemImage: "folder.badge.minus") }
                }
                Button { vm.document.layers[index].isLocked.toggle() } label: {
                    Label(layer.isLocked ? "Unlock" : "Lock", systemImage: layer.isLocked ? "lock.open" : "lock")
                }
                Menu {
                    ForEach([1.0, 0.75, 0.5, 0.25], id: \.self) { value in
                        Button {
                            vm.document.layers[index].opacity = value
                        } label: {
                            Label("\(Int(value * 100))%",
                                  systemImage: abs(layer.opacity - value) < 0.01 ? "checkmark" : "circle.lefthalf.filled")
                        }
                    }
                } label: {
                    Label("Opacity", systemImage: "circle.lefthalf.filled")
                }
                Button(role: .destructive) { vm.deleteLayer(at: index) } label: {
                    Label("Delete Layer", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis.circle").foregroundStyle(Theme.mutedInk)
            }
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
                            Text(opacity >= 0.995 ? "Max" : "\(Int(opacity * 100))%")
                                .font(.subheadline.monospacedDigit())
                                .frame(width: 44, alignment: .trailing)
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
                        Button(role: .destructive) { vm.clearLayer(index) } label: {
                            Label("Clear Layer", systemImage: "eraser")
                        }
                    }
                }
            }
            .navigationTitle(layer?.name ?? "Layer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onAppear { opacity = layer?.opacity ?? 1 }
        }
    }
}

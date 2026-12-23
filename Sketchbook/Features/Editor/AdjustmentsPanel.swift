import SwiftUI
import UIKit

/// Procreate-style Adjustments: pick an adjustment, tune its sliders against a
/// live preview of the active layer, then Apply (a single undoable step).
struct AdjustmentsPanel: View {
    @ObservedObject var vm: EditorViewModel
    @Environment(\.dismiss) private var dismiss
    let isPopover: Bool
    @State private var path: [SketchAdjustment] = []

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 4) {
                HStack {
                    Text("Adjustments").font(.title2.bold())
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark.circle.fill").font(.title2)
                            .foregroundStyle(Theme.mutedInk).frame(width: 44, height: 44)
                    }.accessibilityLabel("Close Adjustments")
                }
                .padding(.leading, 14)
                ScrollView {
                    VStack(spacing: 10) {
                        group([.hsb, .colorBalance, .curves, .gradientMap])
                        group(SketchAdjustment.blur)
                        group([.noise, .sharpen, .bloom, .glitch, .halftone, .chromaticAberration])
                        group([.liquify, .clone])
                        group([.opacity, .gradientFill])
                    }.padding(.bottom, 12)
                }
                .accessibilityIdentifier("adjustmentList")
            }
            .font(.body)
            .foregroundStyle(Theme.ink)
            .buttonStyle(.plain)
            .padding(.horizontal, 10).padding(.top, 10)
            .background(Theme.background.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: SketchAdjustment.self) { adjustment in
                AdjustmentDetail(vm: vm, adjustment: adjustment) { dismiss() }
                    .toolbar(.visible, for: .navigationBar)
            }
        }
        .frame(width: isPopover ? 352 : nil, height: isPopover ? 744 : nil)
    }

    private func group(_ items: [SketchAdjustment]) -> some View {
        ActionGroup {
            ForEach(items) { item in
                if item != items.first { Divider() }
                Button { path.append(item) } label: {
                    Text(item.title)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .accessibilityHint(item.subtitle)
            }
        }
    }
}

/// Controls page for one adjustment with a live preview of the layer.
struct AdjustmentDetail: View {
    @State private var deletion: DeletionPrompt?
    @ObservedObject var vm: EditorViewModel
    let adjustment: SketchAdjustment
    var onApplied: () -> Void

    @ObservedObject private var library = GradientLibrary.shared
    @AppStorage("blurUsesPercent") private var blurUsesPercent = false
    @State private var params: [String: Double] = [:]
    @State private var baseImage: UIImage?
    @State private var previewImage: UIImage?
    @State private var showOriginal = false
    @State private var editing: SketchGradient?
    /// Debounce so a fast slider drag doesn't queue dozens of CI renders.
    @State private var previewTask: Task<Void, Never>?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                preview
                Text(adjustment.subtitle).font(.subheadline).foregroundStyle(Theme.mutedInk)
                if adjustment.usesGradient { gradientLibrary }
                controls
                HStack(spacing: 10) {
                    Button {
                        params = adjustment.defaultParams
                        refreshPreview()
                    } label: {
                        Text("Reset")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .foregroundStyle(Theme.ink)
                    }
                    Button {
                        vm.applyAdjustment(adjustment, params: params,
                                           gradient: adjustment.usesGradient ? library.selected : nil)
                        onApplied()
                    } label: {
                        Text("Apply")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Theme.primary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .foregroundStyle(Theme.onEmber)
                    }
                    .accessibilityIdentifier("applyAdjustment")
                }
                Text("Applies to the current layer. Use Undo to revert.")
                    .font(.caption).foregroundStyle(Theme.mutedInk)
            }
            .padding(16)
        }
        .background(Theme.background)
        .confirmDeletion($deletion)
        .navigationTitle(adjustment.title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            params = adjustment.defaultParams
            baseImage = vm.adjustmentPreviewBase()
            refreshPreview()
        }
        .onChange(of: library.selectedID) { _, _ in refreshPreview() }
        .onChange(of: library.custom) { _, _ in refreshPreview() }
        .sheet(item: $editing) { g in
            GradientEditor(gradient: g) { saved in library.save(saved) }
        }
    }

    private var preview: some View {
        ZStack(alignment: .topTrailing) {
            CheckerboardBackground()
            if let img = showOriginal ? baseImage : (previewImage ?? baseImage) {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFit()
            } else {
                ProgressView()
            }
            // Press and hold to compare with the original (Procreate: Preview).
            Text(showOriginal ? "Original" : "Hold to compare")
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(.ultraThinMaterial, in: Capsule())
                .padding(8)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 220)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .stroke(Theme.ink.opacity(0.1), lineWidth: 1))
        .onLongPressGesture(minimumDuration: 0.15, perform: {}, onPressingChanged: { showOriginal = $0 })
        .accessibilityLabel("Adjustment preview")
    }

    /// Procreate's Gradient Library: swipe through presets; tap to apply,
    /// + to make your own; touch and hold your own to edit or delete.
    private var gradientLibrary: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Gradient Library").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                Spacer()
                Text(library.selected.name).font(.subheadline).foregroundStyle(Theme.mutedInk)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    Button {
                        editing = SketchGradient(name: "My Gradient", stops: library.selected.stops, isCustom: true)
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: "plus")
                                .font(.headline)
                                .frame(width: 64, height: 40)
                                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .stroke(Theme.ink.opacity(0.2), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                            Text("New").font(.caption2).foregroundStyle(Theme.mutedInk)
                        }
                    }
                    .accessibilityLabel("New gradient")
                    ForEach(library.all) { g in
                        let selected = g.id == library.selected.id
                        VStack(spacing: 4) {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(g.linear)
                                .frame(width: 64, height: 40)
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .stroke(selected ? Theme.primary : Theme.ink.opacity(0.12),
                                            lineWidth: selected ? 3 : 1))
                            Text(g.name).font(.caption2).lineLimit(1)
                                .foregroundStyle(selected ? Theme.emberInk : Theme.mutedInk)
                                .frame(width: 64)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { library.selectedID = g.id; Haptics.select() }
                        .contextMenu {
                            Button { editing = g.isCustom ? g : SketchGradient(name: g.name + " Copy", stops: g.stops, isCustom: true) } label: {
                                Label(g.isCustom ? "Edit" : "Duplicate & Edit", systemImage: "slider.horizontal.3")
                            }
                            if g.isCustom {
                                Button(role: .destructive) {
                                    deletion = DeletionPrompt("Delete gradient “\(g.name)”?") { library.delete(g) }
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                        .accessibilityElement()
                        .accessibilityLabel("Gradient \(g.name)")
                        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
                        .accessibilityAction { library.selectedID = g.id }
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var controls: some View {
        VStack(spacing: 14) {
            ForEach(adjustment.parameters.filter { adjustment.isVisible($0, params) }) { param in
                if adjustment == .gaussianBlur && param.key == "radius" {
                    blurControl(param)
                } else if let options = param.options {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(param.label).font(.subheadline).foregroundStyle(Theme.ink)
                        Picker(param.label, selection: modeBinding(param)) {
                            ForEach(options.indices, id: \.self) { i in Text(options[i]).tag(i) }
                        }
                        .pickerStyle(.segmented)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(param.label).font(.subheadline).foregroundStyle(Theme.ink)
                            Spacer()
                            Text(valueLabel(param))
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(Theme.mutedInk)
                        }
                        Slider(value: binding(param), in: param.range)
                            .accessibilityLabel(param.label)
                    }
                }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func blurControl(_ param: AdjustmentParam) -> some View {
        let radius = binding(param)
        let limit = AdjustmentEngine.blurLimit(for: vm.document.canvasSize)
        let percent = Binding<Double>(get: { radius.wrappedValue * 100 / limit },
                                      set: { radius.wrappedValue = $0 * limit / 100 })
        return VStack(alignment: .leading, spacing: 6) {
            Picker("Blur units", selection: $blurUsesPercent) {
                Text("Pixels").tag(false)
                Text("Percent").tag(true)
            }
            .pickerStyle(.segmented)
            HStack {
                Text("Radius")
                Spacer()
                Text(String(format: "%.1f px · %.1f%%", radius.wrappedValue, percent.wrappedValue))
                    .monospacedDigit()
            }
            .font(.subheadline)
            if blurUsesPercent {
                Slider(value: percent, in: 0...100).accessibilityLabel("Blur percentage")
                Text("100% is \(Int(limit.rounded())) px on this canvas.").font(.caption).foregroundStyle(Theme.mutedInk)
            } else {
                Slider(value: radius, in: 0...limit).accessibilityLabel("Radius")
            }
        }
    }

    private func valueLabel(_ param: AdjustmentParam) -> String {
        let v = params[param.key] ?? param.initial
        let text = param.range.upperBound - param.range.lowerBound <= 4
            ? String(format: "%.2f", v)
            : String(Int(v.rounded()))
        return text + param.unit
    }

    private func binding(_ param: AdjustmentParam) -> Binding<Double> {
        Binding(get: { params[param.key] ?? param.initial },
                set: { params[param.key] = $0; refreshPreview() })
    }

    private func modeBinding(_ param: AdjustmentParam) -> Binding<Int> {
        Binding(get: { Int((params[param.key] ?? param.initial).rounded()) },
                set: { params[param.key] = Double($0); refreshPreview() })
    }

    private func refreshPreview() {
        guard let base = baseImage else { return }
        let adj = adjustment
        let p = params
        let effects = vm.activeEffects
        let gradient = adj.usesGradient ? library.selected : nil
        // Pixel values are in canvas pixels; the preview is smaller.
        let scale = base.size.width * base.scale / max(vm.document.canvasSize.width, 1)
        previewTask?.cancel()
        previewTask = Task {
            let img = await Task.detached(priority: .userInitiated) {
                let adjusted = AdjustmentEngine.apply(adj, to: base, params: p, gradient: gradient, pixelScale: scale)
                return effects.reduce(adjusted) { FilterEngine.apply($1, to: $0) }
            }.value
            if !Task.isCancelled { previewImage = img }
        }
    }
}

/// Make or edit a gradient (Procreate: 2–12 colour points). Tap the bar to
/// add a point, drag a point to move it, tap a point to recolour it.
struct GradientEditor: View {
    @State private var deletion: DeletionPrompt?
    @State var gradient: SketchGradient
    var onSave: (SketchGradient) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var selected = 0

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("Gradient name", text: $gradient.name)
                }
                Section {
                    GeometryReader { geo in
                        let w = geo.size.width
                        ZStack(alignment: .topLeading) {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(gradient.linear)
                                .frame(height: 44)
                                .contentShape(Rectangle())
                                .onTapGesture { p in addStop(at: Double(p.x / max(w, 1))) }
                            ForEach(gradient.stops.indices, id: \.self) { i in
                                let s = gradient.stops[i]
                                Circle()
                                    .fill(Color(uiColor: s.color))
                                    .frame(width: 26, height: 26)
                                    .overlay(Circle().stroke(.white, lineWidth: 3))
                                    .overlay(Circle().stroke(i == selected ? Theme.primary : .black.opacity(0.3),
                                                             lineWidth: i == selected ? 2.5 : 1).padding(-2))
                                    .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                                    .position(x: CGFloat(s.location) * w, y: 66)
                                    .gesture(DragGesture(minimumDistance: 0)
                                        .onChanged { g in
                                            selected = i
                                            gradient.stops[i].location = Double(min(max(g.location.x / max(w, 1), 0), 1))
                                        })
                                    .accessibilityLabel("Colour point \(i + 1)")
                            }
                        }
                    }
                    .frame(height: 84)
                    .padding(.horizontal, 13)
                } header: {
                    Text("Colours")
                } footer: {
                    Text("Left = shadows, right = highlights. Tap the bar to add a colour point (up to \(SketchGradient.maxStops)); drag a point to move it.")
                }
                if gradient.stops.indices.contains(selected) {
                    Section("Selected Point") {
                        ColorPicker("Edit Colour", selection: Binding(
                            get: { Color(uiColor: gradient.stops[selected].color) },
                            set: { gradient.stops[selected].hex = UIColor($0).hexString }), supportsOpacity: false)
                        Button(role: .destructive) {
                            deletion = DeletionPrompt("Delete colour point?", message: "This will change the gradient preview.") {
                                gradient.stops.remove(at: selected)
                                selected = max(0, selected - 1)
                            }
                        } label: {
                            Label("Delete Point", systemImage: "trash")
                        }
                        .disabled(gradient.stops.count <= 2)
                    }
                }
            }
            .confirmDeletion($deletion)
            .navigationTitle(gradient.isCustom ? "Edit Gradient" : "New Gradient")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { onSave(gradient); dismiss() }
                        .disabled(gradient.name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func addStop(at t: Double) {
        guard gradient.stops.count < SketchGradient.maxStops else { return }
        gradient.stops.append(.init(location: t, hex: gradient.color(at: t).hexString))
        selected = gradient.stops.count - 1
        Haptics.select()
    }
}

/// Light checkerboard so transparent layer areas read as transparent.
struct CheckerboardBackground: View {
    var body: some View {
        Canvas { ctx, size in
            let cell: CGFloat = 10
            var y: CGFloat = 0
            var row = 0
            while y < size.height {
                var x: CGFloat = 0
                var col = 0
                while x < size.width {
                    if (row + col).isMultiple(of: 2) {
                        ctx.fill(Path(CGRect(x: x, y: y, width: cell, height: cell)),
                                 with: .color(Color.gray.opacity(0.15)))
                    }
                    x += cell; col += 1
                }
                y += cell; row += 1
            }
        }
        .background(Theme.surface)
    }
}

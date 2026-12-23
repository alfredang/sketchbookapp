import SwiftUI

struct NewSketchSheet: View {
    @State private var deletion: DeletionPrompt?
    var onCreate: (SketchDocument) -> Void
    @Environment(\.dismiss) private var dismiss

    @AppStorage(SettingsKey.defaultTemplate) private var defaultTemplate = TemplateKind.blank.rawValue
    @AppStorage(SettingsKey.defaultLandscape) private var defaultLandscape = true
    @State private var title = "Untitled"
    @State private var template: TemplateKind = .blank
    @State private var landscape = true
    @State private var category: CanvasCategory = .popular
    @State private var spec: CanvasSpec = UIDevice.current.userInterfaceIdiom == .pad ? CanvasPresets.workspace : CanvasPresets.standard
    @State private var mySizes: [CanvasSpec] = CustomCanvasStore.load()
    @State private var profile: RGBProfile = .sRGB
    @State private var paper: PaperColor = .white
    @State private var showCustom = false

    private let columns = [GridItem(.adaptive(minimum: 110), spacing: 14)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    TextField("Title", text: $title).textFieldStyle(.roundedBorder)

                    HStack {
                        Text("CANVAS").font(.caption.weight(.semibold)).foregroundStyle(Theme.mutedInk)
                        Spacer()
                        Picker("Orientation", selection: $landscape) {
                            Image(systemName: "rectangle.portrait").tag(false)
                                .accessibilityLabel("Portrait")
                            Image(systemName: "rectangle").tag(true)
                                .accessibilityLabel("Landscape")
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 110)
                        .accessibilityIdentifier("canvasOrientation")
                    }
                    RGBProfilePicker(profile: $profile)
                    categoryBar
                    canvasList

                    Text("PAPER").font(.caption.weight(.semibold)).foregroundStyle(Theme.mutedInk)
                    HStack(spacing: 14) {
                        ForEach(PaperColor.allCases) { c in
                            PaperChip(paper: c, isSelected: paper == c)
                                .onTapGesture { paper = c }
                        }
                    }

                    Text("TEMPLATE").font(.caption.weight(.semibold)).foregroundStyle(Theme.mutedInk)
                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(TemplateKind.allCases) { kind in
                            TemplateChip(kind: kind, isSelected: template == kind)
                                .onTapGesture { template = kind }
                                .accessibilityElement(children: .combine)
                                .accessibilityAddTraits(template == kind ? [.isButton, .isSelected] : .isButton)
                                .accessibilityIdentifier("template-\(kind.rawValue)")
                        }
                    }
                }
                .padding(20)
            }
            .background(Theme.background.ignoresSafeArea())
            .confirmDeletion($deletion)
            .navigationTitle("New Sketch")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(isPresented: $showCustom) {
                CustomCanvasView { custom, save in
                    if save {
                        CustomCanvasStore.add(custom)
                        mySizes = CustomCanvasStore.load()
                    }
                    create(size: custom.pixelSize, spec: custom)
                }
            }
            .onAppear {
                template = TemplateKind(rawValue: defaultTemplate) ?? .blank
                landscape = defaultLandscape
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") { create(size: spec.size(landscape: landscape), spec: spec) }
                        .disabled(spec.problem != nil)
                }
            }
        }
    }

    private func create(size: CGSize, spec: CanvasSpec) {
        var doc = SketchDocument(title: title.isEmpty ? "Untitled" : title,
                                 template: template, size: size,
                                 backgroundHex: paper.hex,
                                 dpi: spec.dpi, maxLayers: spec.maxLayers)
        doc.colourProfile = profile
        onCreate(doc)
    }

    private var categoryBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(CanvasCategory.allCases) { c in
                    Button { category = c } label: {
                        Text(c.title)
                            .font(.subheadline.weight(.medium))
                            .padding(.horizontal, 14).padding(.vertical, 7)
                            .foregroundStyle(category == c ? Theme.onEmber : Theme.ink)
                            .background(category == c ? Theme.primary : Theme.surface, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("canvasCategory-\(c.rawValue)")
                    .accessibilityAddTraits(category == c ? .isSelected : [])
                }
            }
        }
    }

    private var listed: [CanvasSpec] {
        if category == .popular && UIDevice.current.userInterfaceIdiom == .pad {
            return [CanvasPresets.workspace] + category.presets
        }
        return category == .mine ? mySizes : category.presets
    }

    private var canvasList: some View {
        VStack(spacing: 0) {
            Button { showCustom = true } label: {
                HStack(spacing: 12) {
                    Image(systemName: "plus.rectangle.on.rectangle")
                        .font(.title3).foregroundStyle(Theme.emberInk).frame(width: 44)
                    Text("Custom Size…").foregroundStyle(Theme.emberInk)
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(Theme.mutedInk)
                }
                .padding(.vertical, 10).padding(.horizontal, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("customCanvas")
            if category == .mine && mySizes.isEmpty {
                Divider()
                Text("Sizes you make with Custom Size are kept here.")
                    .font(.footnote).foregroundStyle(Theme.mutedInk)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            ForEach(listed) { item in
                Divider().padding(.leading, 68)
                CanvasSpecRow(spec: item, landscape: landscape, isSelected: spec == item)
                    .onTapGesture { if item.problem == nil { spec = item } }
                    .contextMenu {
                        if category == .mine {
                            Button(role: .destructive) {
                                deletion = DeletionPrompt("Delete canvas preset “\(item.name)”?", message: "Existing sketches will stay unchanged.") {
                                    CustomCanvasStore.remove(id: item.id)
                                    mySizes = CustomCanvasStore.load()
                                    if spec == item { spec = CanvasPresets.standard }
                                }
                            } label: { Label("Delete", systemImage: "trash") }
                        }
                    }
            }
        }
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// One canvas size: a proportional preview, its name and dimensions.
struct CanvasSpecRow: View {
    let spec: CanvasSpec
    let landscape: Bool
    let isSelected: Bool

    var body: some View {
        let size = spec.size(landscape: landscape)
        let m = max(size.width, size.height, 1)
        let problem = spec.problem
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(isSelected ? Theme.primary.opacity(0.25) : Color.white)
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(isSelected ? Theme.primary : Theme.mutedInk.opacity(0.5),
                                                                   lineWidth: 1.5))
                .frame(width: 30 * size.width / m, height: 30 * size.height / m)
                .frame(width: 44, height: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(spec.name).foregroundStyle(Theme.ink)
                Text(problem ?? (spec.unit == .px
                                 ? String(format: "%.1f MP", spec.megapixels)
                                 : "\(spec.pixelText(landscape: landscape)) at \(Int(spec.dpi)) DPI"))
                    .font(.caption).foregroundStyle(problem == nil ? Theme.mutedInk : Color.red)
            }
            Spacer(minLength: 8)
            Text(spec.dimensionText(landscape: landscape))
                .font(.subheadline.monospacedDigit()).foregroundStyle(Theme.mutedInk)
            Image(systemName: "checkmark")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.emberInk)
                .opacity(isSelected ? 1 : 0)
        }
        .padding(.vertical, 8).padding(.horizontal, 12)
        .contentShape(Rectangle())
        .opacity(problem == nil ? 1 : 0.5)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("canvas-\(spec.id)")
    }
}

/// Make a canvas of any size, like Procreate's custom canvas: width and
/// height (px, in, cm or mm), DPI and the maximum number of layers.
struct CustomCanvasView: View {
    /// The size, and whether to keep it in My Sizes.
    var onCreate: (CanvasSpec, Bool) -> Void

    @State private var name = "My Canvas"
    @State private var width = 3000.0
    @State private var height = 2000.0
    @State private var unit: CanvasUnit = .px
    @State private var dpi = 300.0
    /// The chosen layer cap; nil = the most this device holds at the size.
    @State private var layers: Int?
    @State private var save = true
    @FocusState private var editing: String?
    @State private var drafts: [String: String] = [:]

    private var spec: CanvasSpec {
        var s = CanvasSpec(id: "custom-\(UUID().uuidString)", name: name.trimmingCharacters(in: .whitespaces).isEmpty
                           ? "My Canvas" : name, width: width, height: height, unit: unit,
                           dpi: min(max(dpi, CanvasLimits.minDPI), CanvasLimits.maxDPI))
        if let layers, layers < CanvasLimits.maxLayers(for: s.pixelSize) { s.maxLayers = max(layers, 1) }
        return s
    }

    var body: some View {
        let s = spec
        let problem = s.problem
        let deviceMax = CanvasLimits.maxLayers(for: s.pixelSize)
        Form {
            Section {
                TextField("Name", text: $name)
                    .accessibilityIdentifier("customName")
            }
            Section {
                Picker("Units", selection: $unit) {
                    ForEach(CanvasUnit.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .onChange(of: unit) { old, new in convert(from: old, to: new) }
                number("Width", unit: unit.title, value: $width, id: "customWidth")
                number("Height", unit: unit.title, value: $height, id: "customHeight")
                Button {
                    editing = nil
                    drafts.removeAll()
                    (width, height) = (height, width)
                } label: {
                    Label("Swap Width and Height", systemImage: "arrow.left.arrow.right")
                }
            } header: {
                Text("Dimensions")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(Int(s.pixelSize.width)) × \(Int(s.pixelSize.height)) px · "
                         + "\(s.printText(landscape: s.pixelSize.width > s.pixelSize.height)) at \(Int(s.dpi)) DPI · "
                         + String(format: "%.1f MP", s.megapixels))
                        .font(.footnote.weight(.semibold).monospacedDigit())
                        .foregroundStyle(Theme.ink)
                        .accessibilityIdentifier("customSummary")
                    if let problem {
                        Text(problem).foregroundStyle(.red).accessibilityIdentifier("customProblem")
                    }
                    Text("Up to \(Int(CanvasLimits.maxSide)) px a side and \(CanvasLimits.maxMegapixelsText) on this device.")
                }
            }
            Section {
                number("DPI", unit: nil, value: $dpi, id: "customDPI")
                LabeledContent("Maximum Layers") {
                    HStack(spacing: 10) {
                        TextField("Layers", value: layerBinding(deviceMax), format: .number)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .frame(minWidth: 44)
                            .focused($editing, equals: "customMaxLayers")
                            .accessibilityIdentifier("customMaxLayers")
                        Stepper("Maximum Layers", value: layerBinding(deviceMax), in: 1...deviceMax)
                            .labelsHidden()
                            .accessibilityIdentifier("customMaxLayersStepper")
                    }
                }
            } header: {
                Text("Resolution and Layers")
            } footer: {
                Text("DPI sets the print size: 300 DPI is print quality, and for in, cm and mm it also works out the "
                     + "pixels. This device holds up to \(deviceMax) layers at this size; a bigger canvas holds fewer.")
            }
            Section {
                Toggle("Keep in My Sizes", isOn: $save)
            }
        }
        // Clamp only when editing ends: clamping per keystroke rewrites the
        // number mid-typing ("30" → 72 while typing 150).
        .onChange(of: editing) { _, now in
            drafts = drafts.filter { $0.key == now }
            if now != "customDPI" { dpi = min(max(dpi, CanvasLimits.minDPI), CanvasLimits.maxDPI) }
        }
        // Tapping a number selects it, so typing replaces it (as in Procreate).
        .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { note in
            guard let field = note.object as? UITextField, field.keyboardType != .default else { return }
            if field.isFirstResponder { field.selectAll(nil) }
        }
        .navigationTitle("Custom Size")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Create") { onCreate(s, save) }
                    .disabled(problem != nil || drafts.values.contains { parsedDimension($0) == nil })
                    .accessibilityIdentifier("customCreate")
            }
            // The number pads have no return key.
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { editing = nil }
                    .accessibilityIdentifier("customKeyboardDone")
            }
        }
    }

    /// The layer cap as shown: the chosen number, or the device maximum.
    /// Choosing the maximum (or more) goes back to "as many as fit".
    private func layerBinding(_ deviceMax: Int) -> Binding<Int> {
        Binding(get: { min(layers ?? deviceMax, deviceMax) },
                set: { v in layers = v >= deviceMax ? nil : max(v, 1) })
    }

    private func parsedDimension(_ input: String) -> Double? {
        let normalized = input.replacingOccurrences(of: Locale.current.decimalSeparator ?? ".", with: ".")
        guard let n = Double(normalized), n.isFinite, n >= 0, n <= 1_000_000 else { return nil }
        return n
    }

    private func number(_ title: String, unit: String?, value: Binding<Double>, id: String) -> some View {
        LabeledContent(title) {
            HStack(spacing: 4) {
                TextField(title, text: Binding(get: {
                    drafts[id] ?? value.wrappedValue.formatted(.number.grouping(.never).precision(.fractionLength(0...2)))
                }, set: { input in
                    // Preserve partial input (including an empty string or trailing
                    // decimal) while the live canvas summary updates.
                    drafts[id] = input
                    if let n = parsedDimension(input) { value.wrappedValue = n }
                }))
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .focused($editing, equals: id)
                    .accessibilityIdentifier(id)
                if let unit { Text(unit).foregroundStyle(Theme.mutedInk) }
            }
        }
    }

    /// Keep the same physical size when the units change.
    private func convert(from old: CanvasUnit, to new: CanvasUnit) {
        editing = nil
        drafts.removeAll()
        func px(_ v: Double) -> Double { old.pixels(v, dpi: dpi) }
        func back(_ p: Double) -> Double {
            let one = new.pixels(1, dpi: dpi)
            let v = p / one
            return new == .px ? v.rounded() : (v * 100).rounded() / 100
        }
        width = back(px(width))
        height = back(px(height))
    }
}

/// A paper-colour swatch chip.
struct PaperChip: View {
    let paper: PaperColor
    let isSelected: Bool

    var body: some View {
        VStack(spacing: 6) {
            Circle()
                .fill(Color(hex: paper.hex))
                .frame(width: 40, height: 40)
                .overlay(Circle().stroke(Theme.mutedInk.opacity(0.3), lineWidth: 1))
                .overlay(
                    Circle().stroke(Theme.primary, lineWidth: isSelected ? 3 : 0).padding(-3)
                )
            Text(paper.title).font(.caption2).foregroundStyle(Theme.ink)
        }
    }
}

struct TemplateChip: View {
    let kind: TemplateKind
    let isSelected: Bool

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: kind.systemImage)
                .font(.title2)
                .foregroundStyle(isSelected ? Theme.onEmber : Theme.emberInk)
                .frame(width: 56, height: 56)
                .background(isSelected ? Theme.primary : Theme.surface,
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            Text(kind.title).font(.caption).foregroundStyle(Theme.ink)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(isSelected ? Theme.primary : Color.black.opacity(0.06), lineWidth: 2)
                .frame(width: 56, height: 56)
                .offset(y: -16)
        )
    }
}

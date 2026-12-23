import SwiftUI

struct BrushSettingsView: View {
    @ObservedObject var vm: EditorViewModel
    let brush: BrushType
    @Environment(\.dismiss) private var dismiss
    @State private var settings = BrushSettings()
    @State private var section = Topic.path

    private enum Topic: String, CaseIterable, Identifiable {
        case path = "Stroke path", stability = "Stabilisation", taper = "Taper", shape = "Shape"
        case grain = "Grain", render = "Rendering", wet = "Wet Mix", colour = "Colour dynamics"
        case dynamics = "Dynamics", pencil = "Apple Pencil", properties = "Properties"
        case materials = "Materials", preview = "Preview", about = "About this brush"
        var id: Self { self }
        var icon: String {
            switch self {
            case .path: return "scribble"
            case .stability: return "waveform.path"
            case .taper: return "paintbrush.pointed"
            case .shape: return "circle.dotted"
            case .grain: return "square.grid.3x3.fill"
            case .render: return "square.stack.3d.up"
            case .wet: return "drop"
            case .colour: return "paintpalette"
            case .dynamics: return "speedometer"
            case .pencil: return "pencil.tip"
            case .properties: return "slider.horizontal.3"
            case .materials: return "cube"
            case .preview: return "eye"
            case .about: return "info.circle"
            }
        }
    }

    private var solid: Bool { vm.toolMode == .draw && settings.solidColourEnabled }
    private var diameter: CGFloat { vm.previewDiameter(for: brush, settings: settings) }
    private var topics: [Topic] {
        if solid { return [.render, .properties, .preview, .about] }
        if brush.isStamp { return [.path, .shape, .render, .colour, .dynamics, .properties, .preview, .about] }
        return Topic.allCases
    }

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                if geo.size.width >= 820 {
                    HStack(spacing: 0) {
                        ScrollView {
                            VStack(spacing: 3) {
                                ForEach(topics) { topic in
                                    Button { section = topic } label: {
                                        HStack {
                                            Image(systemName: topic.icon).frame(width: 24)
                                            Text(topic.rawValue).font(.subheadline)
                                            Spacer()
                                        }
                                        .padding(.horizontal, 12).frame(minHeight: 44)
                                        .foregroundStyle(section == topic ? Color.white : Color.primary)
                                        .background(section == topic ? Color.accentColor : .clear,
                                                    in: RoundedRectangle(cornerRadius: 12))
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityAddTraits(section == topic ? .isSelected : [])
                                }
                            }.padding(10)
                        }.frame(width: 208)
                        Divider()
                        controls.frame(width: min(396, geo.size.width * 0.34))
                        Divider()
                        pad.padding(16)
                    }
                } else {
                    VStack(spacing: 0) {
                        Picker("Brush property", selection: $section) {
                            ForEach(topics) { Text($0.rawValue).tag($0) }
                        }.pickerStyle(.menu)
                        if geo.size.height < 460 {
                            HStack { controls; pad.padding(8) }
                        } else {
                            pad.frame(height: min(290, geo.size.height * 0.38)).padding(.horizontal)
                            controls
                        }
                    }
                }
            }
            .navigationTitle("Brush Studio · " + brush.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { vm.updateBrushSettings(settings, for: brush); dismiss() }
                }
            }
            .onAppear { settings = BrushSettingsStore.settings(for: brush) }
            .onChange(of: topics, initial: true) { _, available in
                if !available.contains(section) { section = .render }
            }
        }
    }

    private var pad: some View {
        BrushTestPad(brush: brush, settings: settings, solid: solid, color: vm.activeInkColor,
                     diameter: diameter, nominalSize: vm.activeBrushSize)
    }

    private var controls: some View {
        Form {
            Section(section.rawValue) {
                switch section {
                case .path:
                    if brush.isStamp {
                        sliderRow("Spacing", value: $settings.spacing, range: 0.3...3)
                    } else { control("Spacing", .spacing) }
                    control("Spacing Jitter", .spacingJitter)
                    control("Jitter Lateral", .lateral)
                    control("Jitter Linear", .linear)
                    control("Fall off", .falloff)
                case .stability:
                    sliderRow("StreamLine", value: $settings.smoothing)
                    control("Stabilisation", .stabilization)
                    control("Motion filtering", .motion)
                    if settings[.motion] > 0 { control("Expression", .expression) }
                case .taper:
                    sliderRow("Taper", value: $settings.taper)
                    control("Start length", .start)
                    control("End length", .end)
                    if settings[.start] + settings[.end] > 0 { control("Taper opacity", .taperOpacity) }
                case .shape:
                    control("Rotation", .angle)
                    if brush.isStamp {
                        sliderRow("Scatter", value: $settings.scatter, range: 0...3)
                    } else {
                        control("Roundness", .roundness)
                        Picker("Second tip", selection: $settings.secondTip) {
                            Text("Off").tag(BrushSettings.Tip?.none)
                            ForEach(BrushSettings.Tip.allCases, id: \.self) { tip in
                                Text(tip.rawValue.capitalized).tag(Optional(tip))
                            }
                        }
                        if settings.secondTip != nil {
                            sliderRow("Tip width", value: optional(\.tipWidth, 0.5), range: 0.1...1.5)
                            sliderRow("Tip offset", value: optional(\.tipOffset, 0.5), range: -1...1)
                        }
                    }
                case .grain:
                    Picker("Grain", selection: $settings.grain) {
                        Text("Off").tag(BrushSettings.Grain?.none)
                        ForEach(BrushSettings.Grain.allCases, id: \.self) { item in
                            Text(item.rawValue.capitalized).tag(Optional(item))
                        }
                    }.pickerStyle(.segmented)
                    if settings.grain != nil { sliderRow("Grain amount", value: optional(\.grainAmount, 0.5)) }
                case .render:
                    if case let .naturalCloud(density, softness)? = brush.effects.first {
                        sliderRow("Density", value: optional(\.cloudDensity, CGFloat(density)))
                        sliderRow("Softness", value: optional(\.cloudSoftness, CGFloat(softness)))
                    }
                    if vm.toolMode == .draw { Toggle("Solid Colour", isOn: $settings.solidColourEnabled) }
                    if !solid {
                        sliderRow("Opacity", value: $settings.opacity, range: 0.05...1)
                        control("Flow", .flow)
                        if brush.opacity < 1 {
                            Toggle("Full ink opacity", isOn: Binding(get: { settings.useFullInkOpacity == true },
                                set: { settings.useFullInkOpacity = $0 ? true : nil }))
                        }
                    }
                case .wet:
                    control("Dilution", .dilution)
                    control("Charge", .charge)
                    control("Attack", .attack)
                    Text("Simulates a wash with transparency, paint depletion and pressure. Use Smudge to mix paint on the page.").font(.caption)
                case .colour:
                    control("Hue jitter", .hue)
                    control("Saturation jitter", .saturation)
                    control("Brightness jitter", .brightness)
                case .dynamics:
                    if brush.isStamp { sliderRow("Size jitter", value: $settings.jitter) }
                    else {
                        sliderRow("Speed → Size", value: optional(\.speedSize, brush.dynamics.speedSize), range: -1...1)
                        control("Speed → Opacity", .speedOpacity)
                        control("Size jitter", .sizeJitter)
                        control("Opacity jitter", .opacityJitter)
                    }
                case .pencil:
                    sliderRow("Pressure → Size", value: optional(\.pressureSize, brush.dynamics.pressureSize))
                    sliderRow("Pressure → Opacity", value: optional(\.pressureOpacity, brush.dynamics.pressureOpacity))
                    control("Pressure smoothing", .pressureSmoothing)
                    control("Tilt → Size", .tilt)
                    control("Tilt → Opacity", .tiltOpacity)
                case .properties:
                    sliderRow("Minimum size", value: $settings.sizeMin)
                    sliderRow("Maximum size", value: $settings.sizeMax)
                case .materials:
                    control("Metallic", .metallic)
                    control("Roughness", .roughness)
                    Text("Simulates a highlight on flat artwork. Roughness softens the metallic highlight.").font(.caption)
                case .preview:
                    control("Drawing pad scale", .previewSize)
                    BrushStrokePreview(brush: brush, color: .primary, settings: settings, diameter: diameter)
                        .frame(height: 70)
                case .about:
                    LabeledContent("Brush", value: brush.title)
                    LabeledContent("Set", value: StudioBrushSet.all.first { $0.brushes.contains(brush) }?.title ?? brush.category.rawValue)
                    LabeledContent("Type", value: brush.isStamp ? "Particle" : "Ink")
                }
            }
            if section == .about { BrushPresets(brush: brush, settings: $settings) }
            if section == .properties || section == .about {
                Button("Reset Brush", role: .destructive) { settings = .defaults(for: brush) }
                    .accessibilityLabel("Reset brush settings")
            }
        }.id(section)
    }

    private func control(_ title: String, _ key: StudioControl) -> some View {
        sliderRow(title, value: Binding(get: { settings[key] }, set: { settings[key] = $0 }))
    }
    private func optional(_ key: WritableKeyPath<BrushSettings, Double?>, _ fallback: CGFloat) -> Binding<Double> {
        Binding(get: { settings[keyPath: key] ?? Double(fallback) }, set: { settings[keyPath: key] = $0 })
    }
    private func sliderRow(_ title: String, value: Binding<Double>,
                           range: ClosedRange<Double> = 0...1) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.subheadline)
                Spacer()
                Text(value.wrappedValue, format: .percent.precision(.fractionLength(0)))
                    .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
            }
            Slider(value: value, in: range).accessibilityLabel(title)
        }.padding(.vertical, 3)
    }
}

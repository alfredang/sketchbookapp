import SwiftUI

/// Brush Settings (after Procreate's Brush Studio): size range, opacity,
/// StreamLine, taper, Apple Pencil pressure, speed dynamics, and particle
/// spacing / scatter / jitter. Saved per brush id; Reset restores the
/// brush's built-in defaults.
struct BrushSettingsView: View {
    @ObservedObject var vm: EditorViewModel
    let brush: BrushType
    @Environment(\.dismiss) private var dismiss
    @State private var settings = BrushSettings()

    /// Effect brushes on pen / marker ink, whose strokes the app draws
    /// itself; plain brushes and textured inks draw directly with PencilKit.
    private var appDrawn: Bool { !brush.isStamp && !brush.drawsDirect && !brush.keepsNativePoints }
    private var solid: Bool { vm.toolMode == .draw && settings.solidColourEnabled }

    private var diameter: CGFloat { vm.previewDiameter(for: brush, settings: settings) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Group {
                        if solid {
                            Capsule().fill(Color(uiColor: vm.inkColor))
                                .frame(height: 32 * diameter / (32 + diameter))
                        } else {
                            BrushStrokePreview(brush: brush, color: Theme.ink.opacity(Double(vm.activeInkColor.cgColor.alpha)),
                                               settings: settings, diameter: diameter)
                        }
                    }
                        .frame(height: 56)
                        .accessibilityLabel("Brush preview")
                    Text("Scaled preview · Approx. \(Int(diameter.rounded())) \(brush.isStamp && !solid ? "pt" : "px") at current size")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if vm.toolMode == .draw {
                    Section {
                        Toggle("Solid Colour", isOn: $settings.solidColourEnabled)
                    } footer: {
                        Text("Paint over existing colours with an opaque round stroke. Apple Pencil pressure still sets the width, and the stroke never changes when you lift. Turn off to restore this brush’s texture and opacity.")
                    }
                }
                Section("Try brush") {
                    BrushTestPad(brush: brush, settings: settings, solid: solid,
                                 color: vm.activeInkColor, diameter: diameter)
                }
                Section("Size") {
                    sliderRow("Minimum size", value: $settings.sizeMin, range: 0...1)
                    sliderRow("Maximum size", value: $settings.sizeMax, range: 0...1)
                }
                if !solid {
                    strokeControls
                }
                BrushPresets(brush: brush, settings: $settings)
                Section {
                    Button(role: .destructive) {
                        vm.resetBrushSettings(for: brush)
                        settings = BrushSettingsStore.settings(for: brush)
                    } label: {
                        Label("Reset Brush", systemImage: "arrow.counterclockwise")
                    }
                    .accessibilityLabel("Reset brush settings")
                } footer: {
                    Text("Settings apply to this brush only and are kept on this device.")
                }
            }
            .navigationTitle(brush.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onAppear { settings = BrushSettingsStore.settings(for: brush) }
            .onChange(of: settings) { _, new in vm.updateBrushSettings(new, for: brush) }
        }
    }

    @ViewBuilder
    private var strokeControls: some View {
        if case let .naturalCloud(density, softness)? = brush.effects.first {
            Section("Cloud texture") {
                sliderRow("Density", value: optional(\.cloudDensity, CGFloat(density)), range: 0...1)
                sliderRow("Softness", value: optional(\.cloudSoftness, CGFloat(softness)), range: 0...1)
            }
        }
        Section("Stroke") {
            if brush.opacity < 1 {
                Toggle("Full ink opacity", isOn: Binding(
                    get: { settings.useFullInkOpacity == true },
                    set: { settings.useFullInkOpacity = $0 ? true : nil }))
                Text("Bypass the preset’s \(Int((brush.opacity * 100).rounded()))% opacity. Texture, pressure and the opacity sliders still affect the stroke.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            sliderRow("Opacity", value: $settings.opacity, range: 0.05...1)
            if appDrawn {
                sliderRow("Stroke Smoothing", value: $settings.smoothing, range: 0...1)
                sliderRow("Taper", value: $settings.taper, range: 0...1)
            }
        }
        if !brush.isStamp {
            Section("Grain and dual brush") {
                Picker("Grain", selection: $settings.grain) {
                    Text("Off").tag(BrushSettings.Grain?.none)
                    ForEach(BrushSettings.Grain.allCases, id: \.self) { grain in
                        Text(grain.rawValue.capitalized).tag(Optional(grain))
                    }
                }
                if settings.grain != nil {
                    sliderRow("Grain amount", value: optional(\.grainAmount, 0.5), range: 0...1)
                }
                Picker("Second tip", selection: $settings.secondTip) {
                    Text("Off").tag(BrushSettings.Tip?.none)
                    ForEach(BrushSettings.Tip.allCases, id: \.self) { tip in
                        Text(tip == .watercolor ? "Watercolour" : tip.rawValue.capitalized).tag(Optional(tip))
                    }
                }
                if settings.secondTip != nil {
                    sliderRow("Tip width", value: optional(\.tipWidth, 0.5), range: 0.1...1.5)
                    sliderRow("Tip offset", value: optional(\.tipOffset, 0.5), range: -1...1)
                }
            }
        }
        if !brush.isStamp && !appDrawn && !settings.hasTexture {
            Section {} footer: {
                Text("This brush draws directly with Apple Pencil: pressing harder makes it bigger and darker, tilting shades with the side of a pencil, and every stroke stays exactly as you draw it.")
            }
        } else if appDrawn {
            Section {
                sliderRow("Pressure → Size", value: optional(\.pressureSize, brush.dynamics.pressureSize),
                          range: 0...1)
                sliderRow("Pressure → Opacity", value: optional(\.pressureOpacity, brush.dynamics.pressureOpacity),
                          range: 0...1)
            } header: { Text("Apple Pencil") } footer: {
                Text("How much lighter pressure thins the line or makes it fainter.")
            }
            Section {
                sliderRow("Speed → Size", value: optional(\.speedSize, brush.dynamics.speedSize),
                          range: -1...1)
            } header: { Text("Dynamics") } footer: {
                Text("Positive: faster strokes draw thinner. Negative: slower strokes draw thinner.")
            }
        }
        if brush.isStamp {
            Section("Particles") {
                sliderRow("Spacing", value: $settings.spacing, range: 0.3...3, percentOf: 1)
                sliderRow("Scatter", value: $settings.scatter, range: 0...3, percentOf: 1)
                sliderRow("Size Jitter", value: $settings.jitter, range: 0...1)
            }
        }
    }

    /// Binding to an optional dynamics override, showing the brush's
    /// built-in value while it is unset.
    private func optional(_ key: WritableKeyPath<BrushSettings, Double?>,
                          _ fallback: CGFloat) -> Binding<Double> {
        Binding(get: { settings[keyPath: key] ?? Double(fallback) },
                set: { settings[keyPath: key] = $0 })
    }

    private func sliderRow(_ title: String, value: Binding<Double>, range: ClosedRange<Double>,
                           percentOf base: Double = 1) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.subheadline)
                Spacer()
                Text("\(Int((value.wrappedValue / base * 100).rounded()))%")
                    .font(.subheadline.monospacedDigit()).foregroundStyle(Theme.mutedInk)
            }
            Slider(value: value, in: range)
                .accessibilityLabel(title)
        }
    }
}

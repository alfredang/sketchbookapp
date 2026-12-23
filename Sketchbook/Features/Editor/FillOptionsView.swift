import SwiftUI

/// The Fill tool's dialog: Solid / Linear / Radial, the colours, and for
/// gradients a preview plus the Gradient Library.
struct FillOptionsView: View {
    @ObservedObject var vm: EditorViewModel
    @ObservedObject private var library = GradientLibrary.shared

    private let swatches = ["#111418", "#FFFFFF", "#E53935", "#FB8C00",
                            "#FDD835", "#43A047", "#1E88E5", "#8E24AA"]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Fill style", selection: $vm.fillStyle) {
                ForEach(FillStyle.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)

            if vm.fillStyle == .solid {
                ColorPicker("Fill Color", selection: $vm.color, supportsOpacity: true)
                    .font(.subheadline.weight(.semibold))
                swatchRow(selected: vm.color) { vm.color = $0 }
                HStack {
                    Text("Threshold")
                    Spacer()
                    Text(vm.fillThreshold, format: .percent.precision(.fractionLength(0)))
                        .monospacedDigit()
                    Button("Reset") { vm.fillThreshold = 0.12 }
                }
                Slider(value: $vm.fillThreshold, in: 0...1, step: 0.01)
                    .accessibilityLabel("Fill threshold")
                Toggle("Continue after ColourDrop", isOn: $vm.continueFilling)
                hint("Hold a colour drop still on the canvas, then drag left or right to adjust the threshold. Release to fill. Continue lets you tap more areas.")
            } else {
                preview
                if vm.fillGradientID == nil {
                    HStack(spacing: 10) {
                        ColorPicker("From", selection: $vm.color, supportsOpacity: true)
                        Button { vm.swapFillColors() } label: {
                            Image(systemName: "arrow.left.arrow.right")
                                .frame(width: 36, height: 36)
                        }
                        .accessibilityLabel("Swap colours")
                        ColorPicker("To", selection: $vm.fillEndColor, supportsOpacity: true)
                    }
                    .font(.subheadline.weight(.semibold))
                    swatchRow(selected: vm.fillEndColor) { vm.fillEndColor = $0 }
                }
                libraryRow
                hint(vm.fillStyle == .linear
                     ? "Tap an area to fill it top to bottom, or drag across it to aim the gradient."
                     : "Tap an area to fill it from its centre, or drag from the centre outwards.")
            }
        }
        .padding(14).frame(width: 320)
        .presentationCompactAdaptation(.popover)
    }

    private var preview: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(vm.fillStyle == .radial
                  ? AnyShapeStyle(RadialGradient(gradient: vm.fillGradientPreview, center: .center,
                                                 startRadius: 0, endRadius: 150))
                  : AnyShapeStyle(LinearGradient(gradient: vm.fillGradientPreview,
                                                 startPoint: .leading, endPoint: .trailing)))
            .frame(height: 44)
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Theme.mutedInk.opacity(0.3), lineWidth: 1))
            .accessibilityHidden(true)
    }

    private func swatchRow(selected: Color, _ pick: @escaping (Color) -> Void) -> some View {
        HStack(spacing: 8) {
            ForEach(swatches, id: \.self) { hex in
                let c = Color(hex: hex)
                Circle().fill(c)
                    .frame(width: 26, height: 26)
                    .overlay(Circle().stroke(Theme.mutedInk.opacity(0.3), lineWidth: 1))
                    .swatchTap(hex) { pick(c) }
                    .colourHighlight(UIColor(selected).hexString == hex, shape: Circle())
            }
        }
    }

    /// "My colours" (the two colour wells) followed by the Gradient Library.
    private var libraryRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(title: "My colours", selected: vm.fillGradientID == nil,
                     fill: LinearGradient(colors: [vm.color, vm.fillEndColor],
                                          startPoint: .leading, endPoint: .trailing)) {
                    vm.fillGradientID = nil
                }
                ForEach(library.all) { g in
                    chip(title: g.name, selected: vm.fillGradientID == g.id, fill: g.linear) {
                        vm.fillGradientID = g.id
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func chip(title: String, selected: Bool, fill: LinearGradient,
                      action: @escaping () -> Void) -> some View {
        VStack(spacing: 3) {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(fill)
                .frame(width: 58, height: 34)
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(selected ? Theme.primary : Theme.mutedInk.opacity(0.3),
                            lineWidth: selected ? 3 : 1))
            Text(title).font(.caption2).lineLimit(1)
                .foregroundStyle(selected ? Theme.emberInk : Theme.mutedInk)
        }
        .frame(width: 64)
        .swatchTap("Gradient \(title)", action: action)
    }

    private func hint(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(Theme.mutedInk)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The line shown while a gradient fill is being aimed: start dot → end dot.
struct FillDragGuide: View {
    var drag: (CGPoint, CGPoint)?
    var colors: Gradient

    var body: some View {
        if let (a, b) = drag {
            ZStack {
                Path { p in p.move(to: a); p.addLine(to: b) }
                    .stroke(.white, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                Path { p in p.move(to: a); p.addLine(to: b) }
                    .stroke(.black.opacity(0.75), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                dot(colors.stops.first?.color ?? .black).position(a)
                dot(colors.stops.last?.color ?? .white).position(b)
            }
            .allowsHitTesting(false)
        }
    }

    private func dot(_ c: Color) -> some View {
        Circle().fill(c).frame(width: 22, height: 22)
            .overlay(Circle().stroke(.white, lineWidth: 3))
            .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
    }
}

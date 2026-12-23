import SwiftUI

/// Sheet wrapper used on iPhone (compact width). Reusable content lives in
/// `ShapesPickerContent` so the iPad side panel can embed it too.
struct ShapesPanel: View {
    @ObservedObject var vm: EditorViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ShapesPickerContent(vm: vm)
                .background(Theme.background.ignoresSafeArea())
                .navigationTitle("Shapes")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                }
        }
    }
}

/// Vector-shape picker: choose a shape, set the outline width + colour, and an
/// optional solid fill colour. Selecting a shape switches the editor into shape
/// mode; the user then drags it out on the canvas and adjusts the handles.
struct ShapesPickerContent: View {
    @ObservedObject var vm: EditorViewModel

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 3)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("SHAPE").font(.caption.weight(.semibold)).foregroundStyle(Theme.mutedInk)
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(ShapeKind.allCases) { kind in
                        shapeCell(kind)
                    }
                }

                Text("OUTLINE").font(.caption.weight(.semibold)).foregroundStyle(Theme.mutedInk)
                VStack(spacing: 12) {
                    HStack {
                        ColorPicker("Stroke color", selection: $vm.color, supportsOpacity: true)
                    }
                    HStack(spacing: 12) {
                        Text("Stroke Width").font(.subheadline).foregroundStyle(Theme.ink)
                        Slider(value: $vm.shapeStrokeWidth, in: 1...40)
                        Text("\(Int(vm.shapeStrokeWidth)) pt").font(.subheadline.monospacedDigit())
                            .foregroundStyle(Theme.ink).frame(width: 46, alignment: .trailing)
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 12)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                Text("FILL").font(.caption.weight(.semibold)).foregroundStyle(Theme.mutedInk)
                VStack(spacing: 12) {
                    Toggle(isOn: $vm.shapeFillEnabled) {
                        Text("Fill shape").font(.subheadline).foregroundStyle(Theme.ink)
                    }
                    .tint(Theme.primary)
                    if vm.shapeFillEnabled {
                        Picker("Fill style", selection: $vm.shapeFillStyle) {
                            ForEach(FillStyle.allCases) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .accessibilityIdentifier("shapeFillStyle")
                        if vm.shapeFillStyle == .solid {
                            ColorPicker("Fill color", selection: $vm.shapeFillColor, supportsOpacity: true)
                        } else {
                            if vm.fillGradientID == nil {
                                ColorPicker("From", selection: $vm.shapeFillColor, supportsOpacity: true)
                                ColorPicker("To", selection: $vm.fillEndColor, supportsOpacity: true)
                            }
                            Menu {
                                Button("My colours") { vm.fillGradientID = nil }
                                ForEach(GradientLibrary.shared.all) { g in
                                    Button(g.name) { vm.fillGradientID = g.id }
                                }
                            } label: {
                                HStack {
                                    Text("Gradient").font(.subheadline).foregroundStyle(Theme.ink)
                                    Spacer()
                                    Text(GradientLibrary.shared.all.first { $0.id == vm.fillGradientID }?.name ?? "My colours")
                                        .font(.subheadline).foregroundStyle(Theme.emberInk)
                                }
                            }
                            RoundedRectangle(cornerRadius: 6)
                                .fill(LinearGradient(gradient: vm.shapeGradientPreview,
                                                     startPoint: .leading, endPoint: .trailing))
                                .frame(height: 22)
                                .accessibilityHidden(true)
                            Text("Taps inside a shape with the Fill tool's Linear or Radial style also fill it with a gradient.")
                                .font(.caption).foregroundStyle(Theme.mutedInk)
                        }
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 12)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .opacity(vm.shapeKind.canFill ? 1 : 0.4)
                .disabled(!vm.shapeKind.canFill)

                Text("Drag on the canvas to place the shape, then rotate, resize or flip with the handles.")
                    .font(.caption).foregroundStyle(Theme.mutedInk)
            }
            .padding(16)
        }
        .background(Theme.background)
    }

    private func shapeCell(_ kind: ShapeKind) -> some View {
        let selected = vm.toolMode == .shape && vm.shapeKind == kind
        return Button {
            vm.selectShape(kind)
        } label: {
            VStack(spacing: 8) {
                Image(systemName: kind.systemImage)
                    .font(.system(size: 30, weight: .regular))
                    .foregroundStyle(selected ? .white : Theme.emberInk)
                Text(kind.title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(selected ? .white : Theme.ink)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 18)
            .background(selected ? Theme.primary : Theme.surface,
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .accessibilityLabel(kind.title)
    }
}

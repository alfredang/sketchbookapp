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
/// optional solid or gradient fill. Selecting a shape switches the editor into shape
/// mode; the user then drags it out on the canvas and adjusts the handles.
struct ShapesPickerContent: View {
    @ObservedObject var vm: EditorViewModel
    @ObservedObject private var gradients = GradientLibrary.shared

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
                        Picker("Shape fill style", selection: $vm.shapeFillStyle) {
                            ForEach(FillStyle.allCases) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        if vm.shapeFillStyle == .solid {
                            ColorPicker("Fill color", selection: $vm.shapeFillColor, supportsOpacity: true)
                        } else {
                            gradientControls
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

    @ViewBuilder
    private var gradientControls: some View {
        Picker("Gradient", selection: $vm.shapeGradientID) {
            Text("My colours").tag(nil as UUID?)
            ForEach(gradients.all) { gradient in
                Text(gradient.name).tag(Optional(gradient.id))
            }
        }
        .pickerStyle(.menu)
        if vm.shapeGradientID == nil {
            HStack {
                ColorPicker("From", selection: $vm.shapeFillColor, supportsOpacity: true)
                ColorPicker("To", selection: $vm.shapeEndColor, supportsOpacity: true)
            }
        }
        if vm.shapeFillStyle == .linear {
            Picker("Direction", selection: $vm.shapeGradientHorizontal) {
                Text("Vertical").tag(false)
                Text("Horizontal").tag(true)
            }
            .pickerStyle(.segmented)
        }
        Toggle("Reverse gradient", isOn: $vm.shapeGradientReversed)
        GeometryReader { geo in
            RoundedRectangle(cornerRadius: 8)
                .fill(vm.currentShapeStyle.previewFill(size: geo.size))
        }
        .frame(height: 48)
        Text("The gradient becomes part of the layer image. Use a new layer to keep overlapping strokes editable.")
            .font(.caption).foregroundStyle(Theme.mutedInk)
    }

    private func shapeCell(_ kind: ShapeKind) -> some View {
        let selected = vm.toolMode == .shape && vm.shapeKind == kind
        return Button {
            vm.selectShape(kind)
        } label: {
            VStack(spacing: 8) {
                Image(systemName: kind.systemImage)
                    .font(.system(size: 30, weight: .regular))
                    .foregroundStyle(selected ? .white : Theme.primary)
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

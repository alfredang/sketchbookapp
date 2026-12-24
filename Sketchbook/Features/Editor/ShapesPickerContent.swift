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

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 3)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                DialogSection("Shape")
                ActionGroup(inset: 6) {
                    LazyVGrid(columns: columns, spacing: 4) {
                        ForEach(ShapeKind.allCases) { kind in shapeCell(kind) }
                    }
                    .padding(.vertical, 6)
                }

                DialogSection("Outline")
                ActionGroup {
                    ColorPicker("Stroke Colour", selection: $vm.color, supportsOpacity: true).frame(minHeight: 48)
                    Divider()
                    DialogSlider(title: "Stroke Width", valueText: "\(Int(vm.shapeStrokeWidth)) pt",
                                 value: Binding(get: { Double(vm.shapeStrokeWidth) }, set: { vm.shapeStrokeWidth = CGFloat($0) }),
                                 range: 1...40)
                }

                DialogSection("Fill")
                ActionGroup {
                    Toggle("Fill Shape", isOn: $vm.shapeFillEnabled).frame(minHeight: 48)
                    if vm.shapeFillEnabled { fillOptions }
                }
                .opacity(vm.shapeKind.canFill ? 1 : 0.4)
                .disabled(!vm.shapeKind.canFill)
                if vm.shapeFillEnabled && vm.shapeFillStyle != .solid {
                    DialogHint("Taps inside a shape with the Fill tool's Linear or Radial style also fill it with a gradient.")
                }

                DialogHint("Drag on the canvas to place the shape, then rotate, resize or flip with the handles.")
            }
            .padding(.horizontal, DialogMetrics.inset).padding(.top, 6).padding(.bottom, 14)
        }
        .dialogText()
        .background(Theme.background)
    }

    @ViewBuilder private var fillOptions: some View {
        Divider()
        Picker("Fill style", selection: $vm.shapeFillStyle) {
            ForEach(FillStyle.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("shapeFillStyle")
        .padding(.vertical, 12)
        Divider()
        if vm.shapeFillStyle == .solid {
            ColorPicker("Fill Colour", selection: $vm.shapeFillColor, supportsOpacity: true).frame(minHeight: 48)
        } else {
            if vm.fillGradientID == nil {
                ColorPicker("From", selection: $vm.shapeFillColor, supportsOpacity: true).frame(minHeight: 48)
                Divider()
                ColorPicker("To", selection: $vm.fillEndColor, supportsOpacity: true).frame(minHeight: 48)
                Divider()
            }
            Menu {
                Button("My colours") { vm.fillGradientID = nil }
                ForEach(GradientLibrary.shared.all) { g in
                    Button(g.name) { vm.fillGradientID = g.id }
                }
            } label: {
                HStack {
                    Text("Gradient").foregroundStyle(Theme.ink)
                    Spacer()
                    Text(GradientLibrary.shared.all.first { $0.id == vm.fillGradientID }?.name ?? "My colours")
                        .foregroundStyle(Theme.emberInk)
                }
                .frame(minHeight: 48).contentShape(Rectangle())
            }
            RoundedRectangle(cornerRadius: 6)
                .fill(LinearGradient(gradient: vm.shapeGradientPreview,
                                     startPoint: .leading, endPoint: .trailing))
                .frame(height: 22)
                .padding(.bottom, 14)
                .accessibilityHidden(true)
        }
    }

    private func shapeCell(_ kind: ShapeKind) -> some View {
        let selected = vm.toolMode == .shape && vm.shapeKind == kind
        return Button { vm.selectShape(kind) } label: {
            DialogTile(title: kind.title, symbol: kind.systemImage, selected: selected, height: 72)
        }
        .accessibilityLabel(kind.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

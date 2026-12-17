import SwiftUI

/// Add Text / Edit Text: the text, font, size, weight and colour of a text
/// layer. The layer is rendered as an image layer; its source is kept so it
/// stays editable (and movable via the text move overlay).
struct TextLayerSheet: View {
    @ObservedObject var vm: EditorViewModel
    /// Index of the text layer being edited; nil = add a new one.
    let editingIndex: Int?
    /// Called after Add/Save with the layer index (to start moving it).
    var onDone: (Int?) -> Void = { _ in }
    @Environment(\.dismiss) private var dismiss

    @State private var text = ""
    @State private var fontName = "System"
    @State private var size: Double = 120
    @State private var bold = false
    @State private var color: Color = .black

    var body: some View {
        NavigationStack {
            Form {
                Section("Text") {
                    TextField("Type your text", text: $text, axis: .vertical)
                        .lineLimit(1...6)
                        .font(.title3)
                        .accessibilityIdentifier("textLayerField")
                }
                Section("Style") {
                    Picker("Font", selection: $fontName) {
                        ForEach(TextRenderer.fonts, id: \.name) { f in Text(f.title).tag(f.name) }
                    }
                    .accessibilityLabel("Font")
                    VStack(alignment: .leading) {
                        HStack {
                            Text("Size")
                            Spacer()
                            Text("\(Int(size)) pt").monospacedDigit().foregroundStyle(Theme.mutedInk)
                        }
                        Slider(value: $size, in: 24...400).accessibilityLabel("Text size")
                    }
                    Toggle("Bold", isOn: $bold)
                    ColorPicker("Colour", selection: $color, supportsOpacity: false)
                        .accessibilityLabel("Text colour")
                }
                Section("Preview") {
                    Text(text.isEmpty ? "Aa" : text)
                        .font(previewFont)
                        .foregroundStyle(color)
                        .frame(maxWidth: .infinity, minHeight: 60)
                        .background(Color(hex: vm.document.backgroundHex))
                }
            }
            .navigationTitle(editingIndex == nil ? "Add Text" : "Edit Text")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(editingIndex == nil ? "Add" : "Save") { commit() }
                        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityLabel(editingIndex == nil ? "Add text layer" : "Save text")
                }
            }
            .onAppear(perform: load)
        }
    }

    private var previewFont: Font {
        var info = makeInfo(center: .zero)
        info.size = min(size, 48)
        return Font(TextRenderer.font(info))
    }

    private func load() {
        if let i = editingIndex, vm.document.layers.indices.contains(i), let info = vm.document.layers[i].text {
            text = info.string
            fontName = info.fontName
            size = info.size
            bold = info.bold
            color = Color(hex: info.colorHex)
        } else {
            color = vm.color
            size = Double(min(vm.document.canvasSize.width, vm.document.canvasSize.height) / 10)
        }
    }

    private func makeInfo(center: CGPoint) -> TextLayerInfo {
        TextLayerInfo(string: text, fontName: fontName, size: size, colorHex: UIColor(color).hexString,
                      bold: bold, centerX: center.x, centerY: center.y)
    }

    private func commit() {
        if let i = editingIndex, vm.document.layers.indices.contains(i) {
            let center = vm.document.layers[i].text?.center
                ?? CGPoint(x: vm.document.canvasSize.width / 2, y: vm.document.canvasSize.height / 2)
            var updated = makeInfo(center: center)
            updated.rotation = vm.document.layers[i].text?.rotation
            vm.updateTextLayer(at: i, updated)
            dismiss()
            onDone(i)
        } else {
            let c = CGPoint(x: vm.document.canvasSize.width / 2, y: vm.document.canvasSize.height / 2)
            vm.addTextLayer(makeInfo(center: c))
            dismiss()
            onDone(vm.activeIndex)
        }
    }
}

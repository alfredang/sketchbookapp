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
    @State private var letterSpacing = 0.0
    @State private var lineSpacing = 0.0
    @State private var curve = 0.0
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
                Section("Layout") {
                    layoutSlider("Letter spacing", $letterSpacing, -10...60, "pt")
                    layoutSlider("Line spacing", $lineSpacing, 0...120, "pt")
                    if text.contains(where: \.isNewline) {
                        Text("Curved text is available for single-line titles.").font(.caption)
                    } else {
                        layoutSlider("Curve", $curve, -180...180, "°")
                    }
                    Button("Reset layout") { letterSpacing = 0; lineSpacing = 0; curve = 0 }
                }
                Section("Preview") {
                    Image(uiImage: previewImage)
                        .resizable().scaledToFit()
                        .frame(maxWidth: .infinity, minHeight: 80, maxHeight: 180)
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

    private func layoutSlider(_ name: String, _ value: Binding<Double>,
                              _ range: ClosedRange<Double>, _ unit: String) -> some View {
        VStack {
            HStack {
                Text(name)
                Spacer()
                Text("\(Int(value.wrappedValue)) \(unit)").monospacedDigit()
            }
            Slider(value: value, in: range, step: 1).accessibilityLabel(name)
        }
    }

    private var previewImage: UIImage {
        let canvasWidth = max(1, Double(vm.document.canvasSize.width))
        let factor = min(56 / max(size, 1), 800 / canvasWidth)
        let width = CGFloat(max(1, canvasWidth * factor))
        var info = makeInfo(center: CGPoint(x: width / 2, y: 160))
        if info.string.isEmpty { info.string = "Aa" }
        info.size *= factor
        info.letterSpacing = letterSpacing * factor
        info.lineSpacing = lineSpacing * factor
        return TextRenderer.render(info, canvasSize: CGSize(width: width, height: 320))
    }

    private func load() {
        if let i = editingIndex, vm.document.layers.indices.contains(i), let info = vm.document.layers[i].text {
            text = info.string
            fontName = info.fontName
            size = info.size
            bold = info.bold
            letterSpacing = info.letterSpacing ?? 0
            lineSpacing = info.lineSpacing ?? 0
            curve = info.curveDegrees ?? 0
            color = Color(hex: info.colorHex)
        } else {
            color = vm.color
            size = Double(min(vm.document.canvasSize.width, vm.document.canvasSize.height) / 10)
        }
    }

    private func makeInfo(center: CGPoint) -> TextLayerInfo {
        TextLayerInfo(string: text, fontName: fontName, size: size, colorHex: UIColor(color).hexString,
                      bold: bold, centerX: center.x, centerY: center.y,
                      letterSpacing: letterSpacing, lineSpacing: lineSpacing,
                      curveDegrees: text.contains(where: \.isNewline) ? 0 : curve)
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

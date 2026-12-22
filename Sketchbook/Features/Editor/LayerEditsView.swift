import SwiftUI

struct LayerEditsView: View {
    @ObservedObject var vm: EditorViewModel
    let layer: Layer
    @Environment(\.dismiss) private var dismiss
    @State private var draft = LayerEdits()
    @State private var source: UIImage?
    @State private var preview: UIImage?
    @State private var reveal = false
    @State private var diameter = 0.12
    @State private var points: [CGPoint] = []
    @State private var confirmRemoval = false

    var body: some View {
        VStack {
            if let image = preview {
                Image(uiImage: image)
                    .resizable().scaledToFit()
                    .background(CheckerboardBackground())
                    .overlay { drawingOverlay }
                    .frame(maxHeight: 310)
                    .padding(.horizontal)
            }
            Form {
                Section("Layer mask") {
                    Toggle("Enable mask", isOn: $draft.maskEnabled)
                    Picker("Mask brush", selection: $reveal) {
                        Text("Hide").tag(false)
                        Text("Reveal").tag(true)
                    }
                    .pickerStyle(.segmented)
                    Slider(value: $diameter, in: 0.01...0.6)
                        .accessibilityLabel("Mask brush size")
                    Text("Draw on the preview to hide or reveal this layer. Lift to see the result.")
                        .font(.caption)
                    HStack {
                        Button("Undo stroke") { _ = draft.mask.popLast() }
                        Spacer()
                        Button("Remove mask", role: .destructive) { confirmRemoval = true }
                    }
                    .buttonStyle(.borderless)
                    .disabled(draft.mask.isEmpty)
                }
                Section("Colour adjustment") {
                    Toggle("Enable adjustment", isOn: $draft.adjustmentEnabled)
                    adjustment("Hue", $draft.hue, -180...180)
                    adjustment("Saturation", $draft.saturation, 0...2)
                    adjustment("Brightness", $draft.brightness, -0.5...0.5)
                    Button("Reset colours") {
                        draft.hue = 0
                        draft.saturation = 1
                        draft.brightness = 0
                    }
                }
            }
        }
        .navigationTitle(layer.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Apply") {
                    vm.saveLayerEdits(draft, id: layer.id)
                    dismiss()
                }.disabled(source == nil)
            }
        }
        .confirmationDialog("Remove the whole mask?", isPresented: $confirmRemoval, titleVisibility: .visible) {
            Button("Remove mask", role: .destructive) { draft.mask.removeAll() }
        }
        .onAppear {
            guard source == nil else { return }
            var original = layer
            original.edits = nil
            let size = vm.document.canvasSize
            let ratio = min(1, 640 / max(1, max(size.width, size.height)))
            let image = original.applyingEffects(to: LayerCompositor.renderLayer(original, size: size, scale: ratio))
            draft = layer.edits ?? LayerEdits()
            source = image
            preview = draft.rendered(image)
        }
        .task(id: draft) {
            guard let source else { return }
            do { try await Task.sleep(for: .milliseconds(45)) } catch { return }
            preview = draft.rendered(source)
        }
    }

    private var drawingOverlay: some View {
        GeometryReader { geo in
            let size = geo.size
            let width = CGFloat(diameter) * min(size.width, size.height)
            Path { path in path.addLines(points) }
                .stroke(reveal ? Color.green : Color.red,
                        style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
                .opacity(0.48)
                .frame(width: size.width, height: size.height)
                .clipped()
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        let p = drag.location
                        if let last = points.last, hypot(p.x - last.x, p.y - last.y) < 1 { return }
                        points.append(p)
                    }
                    .onEnded { drag in
                        defer { points.removeAll() }
                        guard size.width > 0, size.height > 0 else { return }
                        if points.isEmpty { points.append(drag.location) }
                        let normalized = points.map { CGPoint(x: $0.x / size.width, y: $0.y / size.height) }
                        draft.mask.append(MaskStroke(reveal: reveal, diameter: diameter, points: normalized))
                    })
                .allowsHitTesting(draft.maskEnabled)
        }
    }

    private func adjustment(_ name: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        VStack {
            HStack {
                Text(name)
                Spacer()
                Text(value.wrappedValue, format: .number.precision(.fractionLength(2)))
                    .monospacedDigit()
            }
            Slider(value: value, in: range)
                .accessibilityLabel(name)
        }
        .disabled(!draft.adjustmentEnabled)
    }
}

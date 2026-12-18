import SwiftUI
import PencilKit

struct LayerBatchView: View {
    @ObservedObject var vm: EditorViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var ids = Set<UUID>()
    @State private var x = 0.0
    @State private var y = 0.0
    @State private var scale = 100.0
    @State private var degrees = 0.0
    @State private var previews: [UUID: UIImage] = [:]

    private var size: CGSize { vm.document.canvasSize }
    private var selected: [Layer] { vm.document.layers.filter { ids.contains($0.id) } }
    private func control(_ label: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        HStack {
            Text(label).frame(width: 70, alignment: .leading)
            Slider(value: value, in: range, step: 1)
            Text("\(Int(value.wrappedValue))").monospacedDigit().frame(width: 44)
        }
    }

    var body: some View {
        NavigationStack {
            VStack {
                GeometryReader { geo in
                    let fit = min(geo.size.width / size.width, geo.size.height / size.height)
                    ZStack {
                        Color(hex: vm.document.backgroundHex)
                        ForEach(vm.document.layers.renderedLayers) { layer in
                            if let image = previews[layer.id], layer.isVisible {
                                let moving = ids.contains(layer.id)
                                Image(uiImage: image).resizable()
                                    .scaleEffect(moving ? scale / 100 : 1)
                                    .rotationEffect(.degrees(moving ? degrees : 0))
                                    .offset(x: moving ? x * fit : 0, y: moving ? y * fit : 0)
                                    .opacity(layer.opacity)
                            }
                        }
                    }
                    .frame(width: fit * size.width, height: fit * size.height)
                    .clipped()
                    .position(x: geo.size.width / 2, y: geo.size.height / 2)
                }.frame(height: 156)
                List {
                    Section("Layers") {
                        ForEach(vm.document.layers) { l in
                            Button {
                                if !ids.insert(l.id).inserted { ids.remove(l.id) }
                            } label: {
                                Label(l.name, systemImage: ids.contains(l.id) ? "checkmark.circle.fill" : "circle")
                            }.disabled(l.isReference || l.isLocked)
                        }
                    }
                    Section {
                        control("X (px)", $x, -size.width...size.width)
                        control("Y (px)", $y, -size.height...size.height)
                        control("Size %", $scale, 10...300)
                        control("Angle °", $degrees, -180...180)
                    } footer: {
                        Text("Position preview. Rotation and scaling use the canvas centre. Bitmap content outside the canvas is cropped on Apply.")
                    }
                }
            }
            .navigationTitle("Transform Layers")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") { apply(); dismiss() }
                        .disabled(selected.isEmpty || (x == 0 && y == 0 && scale == 100 && degrees == 0))
                }
            }
            .onAppear {
                let ratio = min(1, 500 / max(size.width, size.height))
                for l in vm.document.layers.renderedLayers where l.isVisible {
                    previews[l.id] = l.applyingEffects(to: LayerCompositor.renderLayer(l, size: size, scale: ratio))
                }
            }
        }
    }

    private func apply() {
        let k = CGFloat(scale / 100), angle = CGFloat(degrees * .pi / 180)
        let cx = size.width / 2, cy = size.height / 2
        let t = CGAffineTransform(translationX: cx + x, y: cy + y)
            .rotated(by: angle).scaledBy(x: k, y: k).translatedBy(x: -cx, y: -cy)
        var layers = vm.document.layers
        for i in layers.indices where ids.contains(layers[i].id) {
            var l = layers[i]
            guard !l.isReference, !l.isLocked else { continue }
            l.drawing = PKDrawing(strokes: l.drawing.strokes.map { ShapeFactory.applying(t, to: $0) })
            if let image = l.image {
                let format = UIGraphicsImageRendererFormat.default()
                format.scale = 1
                let output = UIGraphicsImageRenderer(size: size, format: format).image { context in
                    context.cgContext.concatenate(t)
                    image.draw(in: CGRect(origin: .zero, size: size))
                }
                guard let png = output.pngData() else { vm.showToast("Unable to transform image"); return }
                l.imageData = png
                l.imageModifiedAt = Date()
            }
            if var info = l.text {
                let p = CGPoint(x: info.centerX, y: info.centerY).applying(t)
                info.centerX = p.x
                info.centerY = p.y
                info.size *= Double(k)
                info.rotation = (info.rotation ?? 0) + Double(angle)
                l.text = info
            }
            l.placedShapes = l.placedShapes?.map { shape in
                var copy = shape
                let p = shape.center.applying(t)
                let w = shape.rect.width * k, h = shape.rect.height * k
                copy.rect = CGRect(x: p.x - w / 2, y: p.y - h / 2, width: w, height: h)
                copy.rotation += angle
                copy.strokeWidth *= k
                return copy
            }
            layers[i] = l
        }
        vm.snapshot()
        vm.document.layers = layers
        vm.invalidateLayerImage(nil)
        vm.layerThumbCache.removeAll()
    }
}

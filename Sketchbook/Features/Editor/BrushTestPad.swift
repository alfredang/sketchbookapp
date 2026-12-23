import SwiftUI
import PencilKit

/// Independent PencilKit canvas. No preview strokes enter the document.
struct BrushTestPad: View {
    let brush: BrushType
    let settings: BrushSettings
    let solid: Bool
    let color: UIColor
    let diameter: CGFloat
    let nominalSize: CGFloat

    @State private var drawing = PKDrawing()
    @State private var history: [PKDrawing] = []
    @State private var dark = false
    @State private var last: CGPoint?
    @State private var particles: [StampParticle] = []

    private var scale: CGFloat { 0.25 + 1.5 * settings[.previewSize] }
    private var ink: UIColor {
        dark && color.hsba.2 < 0.25 ? UIColor.white.withAlphaComponent(color.cgColor.alpha) : color
    }

    private func save(_ next: PKDrawing) {
        guard !next.hasSameContent(as: drawing) else { return }
        history = Array(history.suffix(11)) + [drawing]
        drawing = next
    }

    var body: some View {
        VStack {
            HStack {
                Text("Drawing Pad").font(.headline)
                Spacer()
                Button { dark.toggle() } label: { Image(systemName: dark ? "sun.max" : "moon") }
                    .accessibilityLabel("Switch paper")
                Button { if let previous = history.popLast() { drawing = previous } } label: {
                    Image(systemName: "arrow.uturn.backward")
                }.disabled(history.isEmpty).accessibilityLabel("Undo pad stroke")
                Button("Clear") { save(PKDrawing()) }.disabled(drawing.strokes.isEmpty)
            }.buttonStyle(.borderless).padding(.vertical, 6)
            GeometryReader { geo in
                let stamp = brush.isStamp && !solid
                let tool = solid ? PKInkingTool(.pen, color: ink.withAlphaComponent(1), width: (diameter + 4) / 2)
                    : brush.tool(color: ink, width: nominalSize, settings: settings)
                let base = LiveStrokeBuilder.baseWidth(ink: tool.inkType, toolWidth: tool.width)
                let factor = solid ? 1 : max(1, diameter / max(0.1, base))
                let zoom = scale * (stamp ? 1 : 0.5)
                let size = CGSize(width: geo.size.width / zoom, height: geo.size.height / zoom)
                ZStack {
                    dark ? Color.black : Color.white
                    CanvasView(drawing: Binding(get: { drawing }, set: save), canvasID: "studioDrawingPad", tool: tool,
                        isRulerActive: false, pencilOnly: false, symmetry: .off, canvasSize: size,
                        isLocked: stamp, livePipeline: stamp ? nil : BrushStudioEngine.pipeline(
                            brush: brush, settings: settings, tool: tool, factor: factor,
                            solid: solid, erasing: false, snap: false))
                    if stamp, let style = brush.stampStyle(settings) {
                        Canvas { context, _ in
                            context.scaleBy(x: zoom, y: zoom)
                            for p in particles {
                                if let image = p.preview { context.draw(Image(uiImage: image), in: p.previewRect) }
                            }
                        }
                        .contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                            guard particles.count < StampEngine.maxParticlesPerStroke else { return }
                            let p = CGPoint(x: value.location.x / zoom, y: value.location.y / zoom)
                            let burst = StampEngine.scatter(style, from: last, to: p, brushSize: diameter,
                                                            color: ink.multiplyingAlpha(brush.inkOpacity(settings)), emitted: particles.count)
                            if !burst.isEmpty {
                                last = p
                                particles += StampEngine.prepared(burst, pixelScale: zoom * UIScreen.main.scale)
                            }
                        }.onEnded { _ in
                            save(PKDrawing(strokes: drawing.strokes + particles.flatMap(\.strokes)))
                            particles = []
                            last = nil
                        })
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(.gray.opacity(0.4)).allowsHitTesting(false))
                .accessibilityLabel("Brush test pad")
            }
        }
    }
}

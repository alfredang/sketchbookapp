import SwiftUI
import UIKit

/// Keep the pad independent of the document, undo stack and time-lapse.
struct BrushTestPad: View {
    let brush: BrushType
    let settings: BrushSettings
    let solid: Bool
    let color: UIColor
    let diameter: CGFloat

    @State private var points: [CGPoint] = []
    @State private var sample: UIImage?
    @State private var dark = false

    // Fit very broad brushes into the pad without clipping the entire stroke.
    private var width: CGFloat { min(max(diameter, 1), 72) }

    var body: some View {
        VStack(alignment: .leading) {
            GeometryReader { geo in
                ZStack {
                    dark ? Color.black : Color.white
                    if let sample { Image(uiImage: sample).resizable() }
                    Path { path in path.addLines(points) }
                        .stroke(Color(uiColor: color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
                }
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(.gray.opacity(0.6)))
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let p = value.location
                        if let last = points.last, hypot(p.x - last.x, p.y - last.y) < 2 { return }
                        if points.count >= 512 {
                            points = stride(from: 0, to: points.count, by: 2).map { points[$0] }
                        }
                        points.append(p)
                    }
                    .onEnded { value in
                        if points.isEmpty { points.append(value.startLocation) }
                        finish(at: value.location, in: geo.size)
                    })
                .accessibilityLabel("Brush test pad")
            }
            .frame(height: 156)
            HStack {
                Button(dark ? "Light paper" : "Dark paper") { dark.toggle() }
                Spacer()
                Button("Clear pad") { sample = nil; points.removeAll() }
                    .disabled(sample == nil && points.isEmpty)
            }
            .buttonStyle(.borderless)
            Text("Lift to see the scaled brush texture at simulated pressure. These strokes stay on the pad.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func finish(at end: CGPoint, in size: CGSize) {
        defer { points.removeAll(keepingCapacity: true) }
        guard size.width > 0, size.height > 0 else { return }
        if points.count == 1 && points.first == end {
            points.append(CGPoint(x: end.x + 0.25, y: end.y))
        } else if points.last != end { points.append(end) }
        let stroke = BrushPreviewRenderer.image(for: brush, color: color, size: size,
            settings: settings, pointWidth: width, path: points, solid: solid)
        let rect = CGRect(origin: .zero, size: size)
        sample = UIGraphicsImageRenderer(size: size).image { _ in
            sample?.draw(in: rect)
            stroke.draw(in: rect)
        }
    }
}

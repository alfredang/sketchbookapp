import SwiftUI

/// Keep unfinished numeric input separate from a binding that can change on every redraw.
struct ExactValue: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let suffix: String
    @State private var open = false
    @State private var draft = ""

    var body: some View {
        Button("\(Int(value.rounded()))\(suffix)") {
            draft = String(Int(value.rounded()))
            open = true
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("Enter \(title)")
        .alert(title, isPresented: $open) {
            TextField(title, text: $draft).keyboardType(.numberPad)
            Button("Set") {
                if let n = Double(draft), range.contains(n) { value = n }
            }.disabled(!range.contains(Double(draft) ?? -1))
            Button("Cancel", role: .cancel) {}
        } message: { Text("Enter \(Int(range.lowerBound)) to \(Int(range.upperBound))\(suffix)") }
    }
}

struct FloatingReference: View {
    let photo: UIImage
    let close: () -> Void
    @State private var origin = CGPoint(x: 12, y: 12)
    @GestureState private var drag = CGSize.zero
    @State private var large = false

    var body: some View {
        GeometryReader { geo in
            let w = min(geo.size.width, large ? 360 : 210)
            let h = min(geo.size.height, large ? 340 : 200)
            let x = max(0, min(origin.x + drag.width, geo.size.width - w))
            let y = max(0, min(origin.y + drag.height, geo.size.height - h))
            VStack(spacing: 0) {
                HStack {
                    Button { large.toggle() } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                    }.accessibilityLabel("Resize reference")
                    Spacer()
                    Text("Reference").font(.caption)
                    Spacer()
                    Button(action: close) { Image(systemName: "xmark.circle.fill") }
                        .accessibilityLabel("Close reference")
                }.padding(8)
                Image(uiImage: photo).resizable().scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(width: w, height: h)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .shadow(radius: 4)
            .gesture(DragGesture().updating($drag) { g, state, _ in state = g.translation }
                .onEnded { g in
                    origin = CGPoint(x: max(0, min(origin.x + g.translation.width, geo.size.width - w)),
                                     y: max(0, min(origin.y + g.translation.height, geo.size.height - h)))
                })
            .offset(x: x, y: y)
        }
    }
}

struct GuideLayout {
    var horizon: CGFloat = 0.45
    var single: CGFloat = 0.5
    var left: CGFloat = 0.05
    var right: CGFloat = 0.95
    var third = CGPoint(x: 0.5, y: 1.15)
}

struct GuideControls: View {
    let guide: PerspectiveGuide
    @Binding var layout: GuideLayout
    let size: CGSize
    let zoom: CGFloat
    let offset: CGPoint
    let done: () -> Void

    private func handle(_ name: String, _ x: CGFloat, _ y: CGFloat,
                        update: @escaping (CGPoint) -> Void) -> some View {
        Text(name).font(.caption.bold()).foregroundStyle(.white)
            .padding(8).background(Theme.primary, in: Capsule())
            .position(x: min(size.width - 24, max(24, x * size.width * zoom - offset.x)),
                      y: min(size.height - 20, max(20, y * size.height * zoom - offset.y)))
            .gesture(DragGesture(coordinateSpace: .named("guidePlane")).onChanged { g in
                update(CGPoint(x: (g.location.x + offset.x) / max(1, size.width * zoom),
                               y: (g.location.y + offset.y) / max(1, size.height * zoom)))
            })
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            if guide == .onePoint {
                handle("VP", layout.single, layout.horizon) {
                    layout.single = max(0, min(1, $0.x))
                    layout.horizon = max(0.01, min(0.99, $0.y))
                }
            } else {
                handle("VP1", layout.left, layout.horizon) {
                    layout.left = min(layout.right - 0.05, max(-1, $0.x))
                }
                handle("VP2", layout.right, layout.horizon) {
                    layout.right = max(layout.left + 0.05, min(2, $0.x))
                }
                handle("Horizon", (layout.left + layout.right) / 2, layout.horizon) {
                    layout.horizon = max(0.01, min(0.99, $0.y))
                }
                if guide == .threePoint {
                    handle("VP3", layout.third.x, layout.third.y) { layout.third = $0 }
                }
            }
            Button("Done", action: done).buttonStyle(.borderedProminent).padding(6)
        }
        .frame(width: size.width, height: size.height)
        .coordinateSpace(name: "guidePlane")
    }
}

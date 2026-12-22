import SwiftUI

struct MeshWarpSheet: View {
    let image: UIImage
    let apply: (WarpGrid) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var grid = WarpGrid()
    @State private var result: UIImage?

    var body: some View {
        NavigationStack {
            VStack {
                Text("Drag a point to reshape the selection.").font(.subheadline)
                GeometryReader { geo in
                    let ratio = min(geo.size.width / image.size.width, geo.size.height / image.size.height)
                    let size = CGSize(width: image.size.width * ratio, height: image.size.height * ratio)
                    editor(size)
                        .frame(width: size.width, height: size.height)
                        .position(x: geo.size.width / 2, y: geo.size.height / 2)
                }
                .padding(26)
                Button("Reset") { grid = WarpGrid(); result = nil }
            }
            .padding()
            .navigationTitle("Mesh Warp")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") { apply(grid); dismiss() }.disabled(grid == WarpGrid())
                }
            }
        }
    }

    private func editor(_ size: CGSize) -> some View {
        let points = grid.nodes.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }
        return ZStack(alignment: .topLeading) {
            CheckerboardBackground()
            Image(uiImage: result ?? image).resizable()
            Path { path in
                for i in 0..<3 {
                    path.addLines([points[i], points[i + 3], points[i + 6]])
                    path.addLines([points[i * 3], points[i * 3 + 1], points[i * 3 + 2]])
                }
            }.stroke(Theme.primary, lineWidth: 1.5)
            ForEach(points.indices, id: \.self) { i in
                Circle().fill(Theme.primary).overlay(Circle().stroke(.white, lineWidth: 2))
                    .frame(width: 18, height: 18)
                    .frame(width: 42, height: 42).contentShape(Rectangle())
                    .position(points[i])
                    .accessibilityLabel("Warp point \(i + 1)")
                    .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("warpGrid"))
                        .onChanged { drag in
                            guard size.width > 0, size.height > 0 else { return }
                            grid.move(i, to: CGPoint(x: drag.location.x / size.width, y: drag.location.y / size.height))
                        })
            }
        }
        .coordinateSpace(name: "warpGrid")
        .onChange(of: grid) { _, value in
            let ratio = min(1, 800 / max(image.size.width, image.size.height))
            let target = CGSize(width: max(1, image.size.width * ratio), height: max(1, image.size.height * ratio))
            result = value == WarpGrid() ? nil : value.render(image, size: target, bounds: CGRect(origin: .zero, size: target))
        }
    }
}

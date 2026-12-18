import PencilKit
import SwiftUI

/// Plays back how a page was drawn. PencilKit keeps every stroke in drawing
/// order with its creation time, so the timeline is rebuilt from the page
/// itself: strokes across all layers ordered by `PKStrokePath.creationDate`,
/// raster contents (fills, imported images, text) at `imageModifiedAt`.
@MainActor
final class ReplayPlayer: ObservableObject {
    struct Event {
        var layer: Int
        /// Stroke index within the layer, or nil for the layer's raster image.
        var stroke: Int?
        var date: Date
    }

    private let layers: [Layer]
    private let strokes: [[PKStroke]]
    private let images: [UIImage?]
    let events: [Event]
    private let canvasSize: CGSize
    private let scale: CGFloat
    private let background: UIImage

    /// Fractional position in the event list (0 … events.count).
    @Published var progress: Double = 0 { didSet { render() } }
    @Published var isPlaying = false
    @Published var speed: Double = 1
    @Published private(set) var frame = UIImage()

    private var timer: Timer?
    private var lastTick = Date()
    /// Per-layer cache of the completed strokes image.
    private var cache: [Int: (count: Int, image: UIImage)] = [:]

    init(page: Page, canvasSize: CGSize, backgroundHex: String, template: TemplateKind) {
        let visible = page.layers.renderedLayers.filter { $0.isVisible && !$0.isReference }
        layers = visible
        strokes = visible.map { $0.drawing.strokes }
        images = visible.map { $0.image }
        self.canvasSize = canvasSize
        scale = min(1, 1400 / max(canvasSize.width, canvasSize.height, 1))
        var evs: [Event] = []
        let distantPast = Date(timeIntervalSince1970: 0)
        for (li, layer) in visible.enumerated() {
            if layer.imageData != nil {
                evs.append(Event(layer: li, stroke: nil, date: layer.imageModifiedAt ?? distantPast))
            }
            // Monotonic within a layer so its strokes keep their stacking order.
            var last = distantPast
            for (si, s) in strokes[li].enumerated() {
                last = max(last, s.path.creationDate)
                evs.append(Event(layer: li, stroke: si, date: last))
            }
        }
        events = evs.enumerated().sorted { a, b in
            a.element.date == b.element.date ? a.offset < b.offset : a.element.date < b.element.date
        }.map(\.element)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let size = CGSize(width: canvasSize.width * scale, height: canvasSize.height * scale)
        background = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let rect = CGRect(origin: .zero, size: size)
            UIColor(hex: backgroundHex).setFill()
            ctx.fill(rect)
            TemplateRenderer.render(template, size: canvasSize, backgroundColor: .clear).draw(in: rect)
        }
        render()
    }

    /// Events per second at 1×: long drawings play in ~12 s, short ones slower.
    private var baseRate: Double { max(3, Double(events.count) / 12) }

    var revealedCount: Int { min(Int(progress), events.count) }

    func togglePlay() {
        if progress >= Double(events.count) { progress = 0 }
        isPlaying ? pause() : play()
    }

    func play() {
        guard !events.isEmpty else { return }
        isPlaying = true
        lastTick = Date()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    func pause() {
        isPlaying = false
        timer?.invalidate()
        timer = nil
    }

    func restart() {
        progress = 0
        play()
    }

    private func tick() {
        let now = Date()
        let dt = now.timeIntervalSince(lastTick)
        lastTick = now
        let next = progress + dt * baseRate * speed
        if next >= Double(events.count) {
            progress = Double(events.count)
            pause()
        } else {
            progress = next
        }
    }

    // MARK: - Rendering

    private func render() {
        let n = revealedCount
        let fraction = progress - Double(n)
        var revealed = Array(repeating: 0, count: layers.count)
        var imageShown = Array(repeating: false, count: layers.count)
        for e in events.prefix(n) {
            if e.stroke != nil { revealed[e.layer] += 1 } else { imageShown[e.layer] = true }
        }
        // The stroke being drawn right now, partially revealed.
        var partial: (layer: Int, stroke: PKStroke)?
        if n < events.count, let si = events[n].stroke, fraction > 0 {
            let s = strokes[events[n].layer][si]
            let pts = Array(s.path)
            let k = max(2, Int(Double(pts.count) * fraction))
            if pts.count >= 2 {
                let path = PKStrokePath(controlPoints: Array(pts.prefix(min(k, pts.count))),
                                        creationDate: s.path.creationDate)
                partial = (events[n].layer, PKStroke(ink: s.ink, path: path, transform: s.transform, mask: s.mask))
            }
        }

        let size = CGSize(width: canvasSize.width * scale, height: canvasSize.height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let rect = CGRect(origin: .zero, size: size)
        var layerImages: [UIImage?] = []
        for li in layers.indices {
            let ink = strokesImage(layer: li, count: revealed[li])
            let p = partial?.layer == li ? partial?.stroke : nil
            if !imageShown[li] && ink == nil && p == nil { layerImages.append(nil); continue }
            layerImages.append(UIGraphicsImageRenderer(size: size, format: format).image { _ in
                if imageShown[li] { images[li]?.draw(in: rect) }
                ink?.draw(in: rect)
                if let p {
                    LayerCompositor.renderDrawing(PKDrawing(strokes: [p]),
                                                  rect: CGRect(origin: .zero, size: canvasSize),
                                                  scale: scale).draw(in: rect)
                }
            })
        }
        frame = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            background.draw(in: rect)
            for (li, img) in layerImages.enumerated() {
                img?.draw(in: rect, blendMode: layers[li].blend.cgBlendMode, alpha: layers[li].opacity)
            }
        }
    }

    /// The first `count` strokes of a layer, rendered incrementally.
    private func strokesImage(layer li: Int, count: Int) -> UIImage? {
        guard count > 0 else { cache[li] = nil; return nil }
        if let c = cache[li], c.count == count { return c.image }
        let canvasRect = CGRect(origin: .zero, size: canvasSize)
        let size = CGSize(width: canvasSize.width * scale, height: canvasSize.height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let image: UIImage
        if let c = cache[li], c.count < count {
            let added = PKDrawing(strokes: Array(strokes[li][c.count..<count]))
            let addedImage = LayerCompositor.renderDrawing(added, rect: canvasRect, scale: scale)
            image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
                c.image.draw(in: CGRect(origin: .zero, size: size))
                addedImage.draw(in: CGRect(origin: .zero, size: size))
            }
        } else {
            image = LayerCompositor.renderDrawing(PKDrawing(strokes: Array(strokes[li].prefix(count))),
                                                  rect: canvasRect, scale: scale)
        }
        cache[li] = (count, image)
        return image
    }
}

/// Full-screen Replay with play/pause, scrubbing and speed.
struct ReplayView: View {
    @StateObject private var player: ReplayPlayer
    @Environment(\.dismiss) private var dismiss
    private let speeds: [Double] = [0.5, 1, 2, 4]

    init(page: Page, canvasSize: CGSize, backgroundHex: String, template: TemplateKind) {
        _player = StateObject(wrappedValue: ReplayPlayer(page: page, canvasSize: canvasSize,
                                                         backgroundHex: backgroundHex, template: template))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Image(uiImage: player.frame)
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .shadow(color: .black.opacity(0.15), radius: 10, y: 4)
                    .padding(.horizontal)
                    .accessibilityLabel("Replay canvas")
                    .accessibilityIdentifier("replayCanvas")

                if player.events.isEmpty {
                    Text("Nothing to replay on this page yet.").foregroundStyle(Theme.mutedInk)
                }

                VStack(spacing: 10) {
                    Slider(value: Binding(get: { player.progress },
                                          set: { player.pause(); player.progress = $0 }),
                           in: 0...Double(max(player.events.count, 1)))
                        .accessibilityLabel("Replay progress")
                    HStack(spacing: 22) {
                        Button { player.restart() } label: {
                            Image(systemName: "backward.end.fill").font(.title3)
                        }
                        .accessibilityLabel("Restart replay")
                        Button { player.togglePlay() } label: {
                            Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                                .font(.system(size: 44))
                        }
                        .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
                        .accessibilityIdentifier("replayPlayPause")
                        Menu {
                            ForEach(speeds, id: \.self) { s in
                                Button { player.speed = s } label: {
                                    Label(speedTitle(s), systemImage: player.speed == s ? "checkmark" : "speedometer")
                                }
                            }
                        } label: {
                            Text(speedTitle(player.speed))
                                .font(.headline.monospacedDigit())
                                .frame(minWidth: 52, minHeight: 44)
                        }
                        .accessibilityLabel("Replay speed, \(speedTitle(player.speed))")
                    }
                    .tint(Theme.primary)
                    Text("Stroke \(min(player.revealedCount, player.events.count)) of \(player.events.count)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Theme.mutedInk)
                        .accessibilityIdentifier("replayStatus")
                }
                .padding(.horizontal, 24)
                Spacer(minLength: 0)
            }
            .padding(.top, 12)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Replay")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { player.pause(); dismiss() }
                }
            }
            .onAppear { player.play() }
            .onDisappear { player.pause() }
        }
    }

    private func speedTitle(_ s: Double) -> String {
        s == 0.5 ? "0.5×" : "\(Int(s))×"
    }
}

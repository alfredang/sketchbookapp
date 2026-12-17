import PhotosUI
import SwiftUI

/// Each stage can be a sketchbook page or a saved image from another sketch.
struct ContactSheetBuilder: View {
    let document: SketchDocument
    @Environment(\.dismiss) private var dismiss
    @State private var pages: [Int]
    @State private var picks = [PhotosPickerItem?](repeating: nil, count: 3)
    @State private var photos = [UIImage?](repeating: nil, count: 3)
    @State private var result: URL?
    @State private var error = false
    private let titles = ["Draft", "Annotations", "Final"]

    init(document: SketchDocument) {
        self.document = document
        let last = max(0, document.pages.count - 1)
        _pages = State(initialValue: [0, min(1, last), last])
    }

    private var ready: Bool {
        let remaining = (0..<3).filter { photos[$0] == nil }
        return remaining.allSatisfy { picks[$0] == nil }
            && Set(remaining.map { pages[$0] }).count == remaining.count
    }

    var body: some View {
        NavigationStack {
            Form {
                ForEach(0..<3, id: \.self) { i in
                    Section(titles[i]) {
                        if let photo = photos[i] {
                            Image(uiImage: photo).resizable().scaledToFit().frame(height: 70)
                            Button("Use sketchbook page") { picks[i] = nil; photos[i] = nil }
                        } else {
                            Picker("Page", selection: $pages[i]) {
                                ForEach(document.pages.indices, id: \.self) { n in
                                    Text("Page \(n + 1)").tag(n)
                                }
                            }
                        }
                        PhotosPicker(selection: $picks[i], matching: .images) {
                            Label("Choose Photo", systemImage: "photo")
                        }
                        .task(id: picks[i]) {
                            guard let item = picks[i] else { return }
                            photos[i] = nil
                            let data = try? await item.loadTransferable(type: Data.self)
                            guard !Task.isCancelled, picks[i] == item else { return }
                            guard let data, let image = UIImage(data: data) else {
                                picks[i] = nil
                                error = true
                                return
                            }
                            photos[i] = image
                        }
                    }
                }
                if !ready {
                    Text("Choose a different page or saved photo for each stage.")
                        .foregroundStyle(.secondary)
                }
                Button("Share Contact Sheet (PNG)") { export() }.disabled(!ready)
            }
            .navigationTitle("Contact Sheet")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Close") { dismiss() } }
            .sheet(isPresented: Binding(get: { result != nil }, set: { if !$0 { result = nil } })) {
                if let url = result { ActivityShareSheet(items: [url]) { result = nil } }
            }
            .alert("Unable to load or save the image", isPresented: $error) {
                Button("OK", role: .cancel) {}
            }
        }
    }

    private func export() {
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        let paper = CGSize(width: 3000, height: 1500)
        let png = UIGraphicsImageRenderer(size: paper, format: format).pngData { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: paper))
            for i in 0..<3 {
                autoreleasepool {
                    var page = document
                    page.currentPageIndex = pages[i]
                    let ratio = min(1, 920 / page.canvasSize.width, 1320 / page.canvasSize.height)
                    let image = photos[i] ?? LayerCompositor.composite(page, scale: ratio)
                    let fit = min(920 / image.size.width, 1320 / image.size.height)
                    let w = image.size.width * fit, h = image.size.height * fit
                    let x = CGFloat(i) * 1000 + 500
                    image.draw(in: CGRect(x: x - w / 2, y: 700 - h / 2, width: w, height: h))
                    let title = NSAttributedString(string: titles[i], attributes: [
                        .font: UIFont.systemFont(ofSize: 46, weight: .semibold), .foregroundColor: UIColor.black
                    ])
                    title.draw(at: CGPoint(x: x - title.size().width / 2, y: 1395))
                }
            }
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Contact-Sheet-\(UUID()).png")
        do { try png.write(to: url, options: .atomic); result = url }
        catch { self.error = true }
    }
}

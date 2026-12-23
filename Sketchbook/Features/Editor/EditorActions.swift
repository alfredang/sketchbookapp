import SwiftUI
import PencilKit
import AVFoundation

enum ActionSection: String, CaseIterable {
    case add = "Add", canvas = "Canvas", share = "Share", video = "Video", prefs = "Prefs", help = "Help"

    var symbol: String {
        switch self {
        case .add: "plus.square.on.square"
        case .canvas: "rectangle.on.rectangle"
        case .share: "square.and.arrow.up"
        case .video: "play.fill"
        case .prefs: "switch.2"
        case .help: "questionmark.circle.fill"
        }
    }
}

struct ActionsPalette<Rows: View>: View {
    @State private var section = ActionSection.add
    @Environment(\.dismiss) private var dismiss
    let isPopover: Bool
    @ViewBuilder let rows: (ActionSection) -> Rows

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Text("Actions").font(.title2.bold())
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark.circle.fill").font(.title2)
                        .foregroundStyle(Theme.mutedInk).frame(width: 44, height: 44)
                }.accessibilityLabel("Close Actions")
            }
            .padding(.horizontal, 12)
            HStack(spacing: 0) {
                ForEach(ActionSection.allCases, id: \.self) { item in
                    Button { section = item } label: {
                        VStack(spacing: 7) {
                            Image(systemName: item.symbol).font(.title3).frame(height: 22)
                            Text(item.rawValue).font(.caption.weight(.semibold))
                                .lineLimit(1).minimumScaleFactor(0.75)
                        }
                        .frame(maxWidth: .infinity, minHeight: 60)
                        .foregroundStyle(section == item ? Theme.onEmber : Theme.ink)
                        .background(section == item ? Theme.primary : .clear, in: RoundedRectangle(cornerRadius: 13))
                        .contentShape(Rectangle())
                    }
                    .accessibilityLabel(item.rawValue)
                    .accessibilityIdentifier("actions-" + item.rawValue)
                    .accessibilityAddTraits(section == item ? .isSelected : [])
                }
            }
            ScrollView {
                VStack(spacing: 14) { rows(section) }
                    .padding(.bottom, 12)
            }.id(section)
        }
        .buttonStyle(.plain)
        .font(.body)
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 12).padding(.top, 10)
        .frame(width: isPopover ? 402 : nil, height: isPopover ? 562 : nil)
        .background(Theme.background.ignoresSafeArea())
    }
}

struct ActionGroup<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        VStack(spacing: 0, content: content)
            .padding(.horizontal, 16)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16))
    }
}

struct ActionRow: View {
    let title: String
    let symbol: String
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled
    init(_ title: String, _ symbol: String, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.action = action
    }
    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol).frame(width: 22).foregroundStyle(Theme.mutedInk)
                Text(title).multilineTextAlignment(.leading)
                Spacer()
            }
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(title)
        .opacity(enabled ? 1 : 0.55)
    }
}

struct SketchCamera: UIViewControllerRepresentable {
    let finish: (UIImage?) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(finish) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let finish: (UIImage?) -> Void
        init(_ finish: @escaping (UIImage?) -> Void) { self.finish = finish }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { finish(nil) }
        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            finish(info[.originalImage] as? UIImage)
        }
    }

    static func requestAccess() async -> Bool {
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else { return false }
        return await AVCaptureDevice.requestAccess(for: .video)
    }
}

extension EditorViewModel {
    var canCopyArtwork: Bool {
        guard document.layers.indices.contains(activeIndex) else { return false }
        let layer = document.layers[activeIndex]
        return !layer.isReference && (layer.imageData != nil || !layer.drawing.strokes.isEmpty)
    }

    /// Keep a selection's transform and page coordinates without changing
    /// the original or touching the undo stack for a copy.
    func clipboardArtwork() -> UIImage? {
        guard canCopyArtwork else { return nil }
        var layer = document.layers[activeIndex]
        if let s = selection {
            guard layer.id == s.layerID else { return nil }
            let strokes = layer.drawing.strokes
            guard s.indices.allSatisfy({ strokes.indices.contains($0) }) else { return nil }
            layer.drawing = PKDrawing(strokes: s.indices.map {
                SelectionEngine.transformed(strokes[$0], by: s.homography)
            })
            if s.includesImage, let image = layer.image {
                guard let transformed = SelectionEngine.transformed(image: image, by: s.homography,
                    canvasSize: document.canvasSize).pngData() else { return nil }
                layer.imageData = transformed
            } else {
                layer.imageData = nil
            }
        }
        return LayerCompositor.renderLayer(layer, size: document.canvasSize)
    }

    func copyArtwork(cut: Bool) {
        guard !cut || !activeLayerLocked, let image = clipboardArtwork(), let data = image.pngData()
        else { showToast("Unable to copy artwork"); return }
        UIPasteboard.general.setData(data, forPasteboardType: "public.png")
        if cut {
            if selection != nil { deleteSelection() } else { clearLayer(activeIndex) }
        }
        showToast(cut ? "Cut to clipboard" : "Copied to clipboard")
    }
}

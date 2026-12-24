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
    let isPopover: Bool
    let close: () -> Void
    @ViewBuilder let rows: (ActionSection) -> Rows

    var body: some View {
        VStack(spacing: 10) {
            DialogHeader(title: "Actions", close: close)
            HStack(spacing: 0) {
                ForEach(ActionSection.allCases, id: \.self) { item in
                    Button { section = item } label: {
                        DialogTile(title: item.rawValue, symbol: item.symbol, selected: section == item)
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
        .dialogText()
        .padding(.horizontal, DialogMetrics.inset).padding(.top, 10)
        .frame(width: isPopover ? DialogMetrics.width : nil, height: isPopover ? 562 : nil)
        .background(Theme.background.ignoresSafeArea())
    }
}

struct ActionGroup<Content: View>: View {
    var inset: CGFloat = 16
    @ViewBuilder let content: () -> Content
    var body: some View {
        VStack(spacing: 0, content: content)
            .padding(.horizontal, inset)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16))
    }
}

struct ActionRow: View {
    let title: String
    let symbol: String
    let role: ButtonRole?
    let selected: Bool
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled
    init(_ title: String, _ symbol: String, role: ButtonRole? = nil, selected: Bool = false,
         action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.role = role
        self.selected = selected
        self.action = action
    }
    var body: some View {
        Button(role: role, action: action) {
            ActionRowLabel(title, symbol, destructive: role == .destructive, trailing: selected ? "checkmark" : nil)
        }
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .opacity(enabled ? 1 : 0.55)
    }
}

/// The row itself, also used as the label of menus inside a dialog.
struct ActionRowLabel: View {
    let title: String
    let symbol: String
    let destructive: Bool
    let trailing: String?
    init(_ title: String, _ symbol: String, destructive: Bool = false, trailing: String? = nil) {
        self.title = title
        self.symbol = symbol
        self.destructive = destructive
        self.trailing = trailing
    }
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).frame(width: 22).foregroundStyle(destructive ? .red : Theme.mutedInk)
            Text(title).multilineTextAlignment(.leading).foregroundStyle(destructive ? .red : Theme.ink)
            Spacer(minLength: 0)
            if let trailing {
                Image(systemName: trailing).font(.caption.weight(.semibold)).foregroundStyle(Theme.mutedInk)
            }
        }
        .font(.body)
        .frame(maxWidth: .infinity, minHeight: 48)
        .contentShape(Rectangle())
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

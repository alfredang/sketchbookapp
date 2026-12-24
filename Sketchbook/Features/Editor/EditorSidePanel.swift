import SwiftUI

/// Tabs available in the iPad right-side panel.
enum SidePanelTab: String, CaseIterable, Identifiable {
    case brush, shapes, color, layers
    var id: String { rawValue }
    var systemImage: String {
        switch self {
        case .brush: return "paintbrush.pointed.fill"
        case .shapes: return "square.on.circle"
        case .color: return "paintpalette.fill"
        case .layers: return "square.3.layers.3d"
        }
    }
    var title: String {
        switch self {
        case .brush: return "Brushes"
        case .shapes: return "Shapes"
        case .color: return "Colour"
        case .layers: return "Layers"
        }
    }
}

/// Overlaid on the canvas so switching tools preserves the viewport.
struct EditorSidePanel: View {
    @ObservedObject var vm: EditorViewModel
    let tab: SidePanelTab
    var onCollapse: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            // Layers puts its own buttons in the header.
            if tab != .layers {
                DialogHeader(title: tab.title, close: onCollapse)
                    .padding(.horizontal, DialogMetrics.inset).padding(.top, 10).padding(.bottom, 6)
            }
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .dialogText()
        .frame(width: tab == .brush ? DialogMetrics.libraryWidth : DialogMetrics.width)
        .frame(maxHeight: DialogMetrics.maxHeight)
        .dialogCard()
    }

    @ViewBuilder
    private var content: some View {
        switch tab {
        case .brush:
            BrushPickerContent(vm: vm, onPick: onCollapse).background(Theme.background)
        case .shapes:
            ShapesPickerContent(vm: vm)
        case .color:
            ColorPanel(vm: vm)
        case .layers:
            LayersPanel(vm: vm, onClose: onCollapse)
        }
    }
}

/// Color tab: live color well + opacity, plus a quick palette of swatches.
struct ColorPickerContent: View {
    @ObservedObject var vm: EditorViewModel

    private let swatches: [String] = [
        "#111418", "#5B5F66", "#9AA0A6", "#FFFFFF",
        "#E53935", "#FB8C00", "#FDD835", "#43A047",
        "#1E88E5", "#3949AB", "#8E24AA", "#D81B60",
        "#6D4C41", "#00897B", "#00ACC1", "#C0CA33",
    ]
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 4)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("COLOR").font(.caption.weight(.semibold)).foregroundStyle(Theme.mutedInk)
                ColorPicker("Selected color", selection: $vm.color, supportsOpacity: true)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                Text("PALETTE").font(.caption.weight(.semibold)).foregroundStyle(Theme.mutedInk)
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(swatches, id: \.self) { hex in
                        let color = Color(hex: hex)
                        Button { vm.color = color } label: {
                            Circle()
                                .fill(color)
                                .frame(height: 48)
                                .overlay(Circle().stroke(Theme.mutedInk.opacity(0.25), lineWidth: 1))
                        }
                        .accessibilityLabel("Swatch \(hex)")
                        .colourHighlight(UIColor(color).hexString == UIColor(vm.color).hexString, shape: Circle())
                    }
                }
            }
            .padding(16)
        }
        .background(Theme.background)
    }
}

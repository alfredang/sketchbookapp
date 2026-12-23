import SwiftUI

enum PaintingControl: String, CaseIterable, Identifiable {
    case brush, smudge, eraser, shapes, fill, fingerDrawing
    var id: String { rawValue }
    var title: String { self == .fingerDrawing ? "Finger Drawing" : rawValue.capitalized }

    static func ordered(_ saved: String) -> [Self] {
        var result = [Self]()
        let chosen = saved.split(separator: ",").compactMap { Self(rawValue: String($0)) }
        for control in chosen + allCases where !result.contains(control) { result.append(control) }
        return result
    }
}

extension PencilTapAction {
    static let defaultMenu = "undo,redo,eraser,eyedropper,layers,colours"

    static func menu(_ saved: String) -> [Self] {
        let slots = saved.components(separatedBy: ",")
        let fallback = defaultMenu.components(separatedBy: ",")
        return fallback.indices.map { i in
            if slots.indices.contains(i), let item = Self(rawValue: slots[i]), item != .quickMenu { return item }
            return Self(rawValue: fallback[i]) ?? .off
        }
    }

    var symbol: String {
        switch self {
        case .undo: return "arrow.uturn.backward"
        case .redo: return "arrow.uturn.forward"
        case .eraser: return "eraser"
        case .brush: return "paintbrush"
        case .smudge: return "hand.draw"
        case .fill: return "drop.fill"
        case .eyedropper: return "eyedropper"
        case .layers: return "square.3.layers.3d"
        case .colours: return "paintpalette"
        case .fullScreen: return "arrow.up.left.and.arrow.down.right"
        case .quickMenu: return "square.grid.2x2"
        case .off: return "minus"
        }
    }

    var shortcut: KeyboardShortcut? {
        switch self {
        case .undo: return KeyboardShortcut("z", modifiers: .command)
        case .redo: return KeyboardShortcut("z", modifiers: [.command, .shift])
        case .brush: return KeyboardShortcut("b", modifiers: [.command, .shift])
        case .eraser: return KeyboardShortcut("e", modifiers: [.command, .shift])
        case .layers: return KeyboardShortcut("l", modifiers: [.command, .shift])
        case .colours: return KeyboardShortcut("c", modifiers: [.command, .shift])
        case .quickMenu: return KeyboardShortcut("k", modifiers: .command)
        case .fullScreen: return KeyboardShortcut("f", modifiers: [.command, .control])
        default: return nil
        }
    }
}

struct EditorKeyCommands: View {
    let run: (PencilTapAction) -> Void
    var body: some View {
        ZStack {
            ForEach(PencilTapAction.allCases) { action in
                if let shortcut = action.shortcut {
                    // `accessibilityHidden` doesn't hide a shortcut button, so it must not
                    // share a label with the real toolbar button ("Undo", "Layers"…).
                    Button(action.title) { run(action) }.keyboardShortcut(shortcut)
                        .accessibilityLabel("\(action.title) keyboard shortcut")
                }
            }
        }
        .frame(width: 0, height: 0).clipped().opacity(0)
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct DrawingQuickMenu: View {
    let actions: [PencilTapAction]
    let run: (PencilTapAction) -> Void
    let customize: () -> Void
    let close: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.12).ignoresSafeArea().onTapGesture { close() }
            VStack(spacing: 10) {
                HStack {
                    Text("QuickMenu").font(.headline)
                    Spacer()
                    Button("Edit", action: customize)
                    Button(action: close) { Image(systemName: "xmark.circle.fill").frame(width: 40, height: 40) }
                        .accessibilityLabel("Close QuickMenu")
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 10) {
                    ForEach(actions.indices, id: \.self) { index in
                        let action = actions[index]
                        Button { close(); run(action) } label: {
                            VStack(spacing: 6) {
                                Image(systemName: action.symbol).font(.title2)
                                Text(action == .off ? "Unused" : action.title).font(.caption)
                                    .lineLimit(2).minimumScaleFactor(0.8)
                            }
                            .frame(maxWidth: .infinity, minHeight: 75)
                            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
                        }
                        .disabled(action == .off)
                    }
                }
            }
            .padding()
            .frame(maxWidth: 340)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22))
            .shadow(radius: 12).padding()
            .accessibilityAddTraits(.isModal)
        }
    }
}

struct EditorShortcutSettings: View {
    @Binding var menu: String
    @Binding var toolbar: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("QuickMenu") {
                    ForEach(0..<6, id: \.self) { i in
                        Picker("Slot \(i + 1)", selection: slot(i)) {
                            ForEach(PencilTapAction.allCases.filter { $0 != .quickMenu }) { action in
                                Text(action.title).tag(action)
                            }
                        }
                    }
                }
                Section("Painting toolbar") {
                    ForEach(PaintingControl.ordered(toolbar)) { control in Text(control.title) }
                        .onMove { from, to in
                            var items = PaintingControl.ordered(toolbar)
                            items.move(fromOffsets: from, toOffset: to)
                            toolbar = items.map(\.rawValue).joined(separator: ",")
                        }
                }
                Section("Keyboard shortcuts") {
                    Text("⌘Z   Undo\n⇧⌘Z   Redo\n⌘K   QuickMenu\n⌃⌘F   Full screen\n⇧⌘B   Brush\n⇧⌘E   Toggle eraser\n⇧⌘L   Layers\n⇧⌘C   Colours")
                }
                Button("Restore menu and toolbar defaults") {
                    menu = PencilTapAction.defaultMenu
                    toolbar = ""
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Customise tools")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    private func slot(_ i: Int) -> Binding<PencilTapAction> {
        Binding(get: { PencilTapAction.menu(menu)[i] }, set: { value in
            var items = PencilTapAction.menu(menu)
            items[i] = value
            menu = items.map(\.rawValue).joined(separator: ",")
        })
    }
}

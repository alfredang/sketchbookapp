import SwiftUI
import PencilKit
import PhotosUI
import UniformTypeIdentifiers

struct EditorView: View {
    @State private var deletion: DeletionPrompt?
    @EnvironmentObject private var store: DocumentStore
    @StateObject private var vm: EditorViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var showLayers = false
    @State private var showBrushes = false
    @State private var editGuide = false
    @State private var drawingInk = false
    @State private var floatingPhoto: UIImage?
    @State private var showShapes = false
    @AppStorage("showBrushCursor") private var showBrushCursor = true
    @State private var showWidth = false
    @State private var showFillColor = false
    /// Gradient fill being aimed: drag start → current point (display space).
    @State private var fillDrag: (CGPoint, CGPoint)?
    /// In-progress shape drag (canvas coords) before handles appear.
    @State private var draftRect: CGRect?
    @State private var showPhotoPicker = false
    @State private var photoItem: PhotosPickerItem?
    /// Whether a picked photo becomes artwork content or a tracing reference.
    private enum PhotoTarget { case insert, reference, floating }
    @State private var photoTarget: PhotoTarget = .reference
    @State private var showFileImporter = false
    @State private var showAdjustments = false
    // 1.8
    @State private var showColorPanel = false
    @State private var showReplay = false
    @State private var showAddText = false
    @State private var showPenFeel = false
    @State private var canvasOnly = false
    @State private var showQuickMenu = false
    @State private var showShortcutSettings = false
    @AppStorage("editor.quickMenu") private var quickSlots = PencilTapAction.defaultMenu
    @AppStorage("editor.toolbar") private var toolbarOrder = ""
    @State private var showCast = false
    /// Global location of a colour being dragged from the colour button.
    @State private var colorDropPoint: CGPoint?
    @State private var dropCandidate: CGPoint?
    @State private var anchoredDrop: CGPoint?
    @State private var dropThreshold = 0.12
    /// On-screen (global) frame of the canvas, for Colour Drop.
    @State private var canvasGlobalFrame: CGRect = .zero
    /// Live drag of a text layer being moved (display points).
    @State private var textDrag: CGSize = .zero
    @State private var arImage: UIImage?
    @StateObject private var canvasHandle = CanvasHandle()
    @ObservedObject private var orientation = OrientationManager.shared
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.scenePhase) private var scenePhase

    // Live canvas viewport (pinch zoom + pan), reported by the PKCanvasView so
    // every other layer/template image renders in register with the ink.
    // 0 = not yet reported → fit scale, zero offset.
    @State private var canvasZoom: CGFloat = 0
    @State private var canvasOffset: CGPoint = .zero

    @State private var inspector: SidePanelTab?
    @State private var showActions = false
    @State private var afterActions: (() -> Void)?
    @State private var showCamera = false
    @State private var showContactSheet = false
    @State private var actionShare: ShareJob?
    @State private var showShortcuts = false
    /// iPad: the Select tool's options, a dialog beside the right panel.
    @State private var showSelectionPanel = true
    @State private var showSmudgeOptions = false
    @State private var showShare = false
    @State private var showPages = false
    @State private var showTransform = false
    @State private var pagesPanelCollapsed = true

    // Confirmation for destructive "all pages" actions.
    private func requestClearPage() {
        deletion = DeletionPrompt("Clear page \(vm.currentPage + 1)?", message: "This will clear the artwork on this page.", button: "Clear") {
            vm.clearCurrentPage()
        }
    }

    private enum PageConfirm { case clearAll, deleteAll }
    @State private var confirm: PageConfirm?

    /// True on iPad / regular width, where inspectors float over the workspace.
    private var isRegular: Bool { hSize == .regular }
    /// Extra side padding on toolbar buttons; none on iPhone so every tool fits.
    private var toolPad: CGFloat { isRegular ? 4 : 0 }

    init(document: SketchDocument) {
        _vm = StateObject(wrappedValue: EditorViewModel(document: document))
    }

    var body: some View {
        GeometryReader { window in
            workspace(sideTools: isRegular && !canvasOnly && CanvasWorkspace.usesSideTools(in: window.size))
        }
        .statusBarHidden(isRegular || canvasOnly)
        .ignoresSafeArea(.container, edges: isRegular ? .bottom : [])
        .background(Theme.background.ignoresSafeArea())
        .overlay { colorDropMarker }
        .background { EditorKeyCommands(run: performShortcut) }
        .overlay {
            if showQuickMenu {
                DrawingQuickMenu(actions: PencilTapAction.menu(quickSlots), run: performShortcut,
                                 customize: { showQuickMenu = false; showShortcutSettings = true },
                                 close: { showQuickMenu = false })
            }
        }
        .sheet(isPresented: $showShortcutSettings) {
            EditorShortcutSettings(menu: $quickSlots, toolbar: $toolbarOrder)
        }
        .sheet(item: $actionShare) { ShareFlowSheet(job: $0) }
        .sheet(isPresented: $showContactSheet) { ContactSheetBuilder(document: vm.document) }
        .fullScreenCover(isPresented: $showCamera) {
            SketchCamera { image in
                showCamera = false
                if let image { vm.insertImage(image) }
            }.ignoresSafeArea()
        }
        .sheet(isPresented: $showColorPanel) {
            ColorPanelSheet(vm: vm).presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showCast) {
            NavigationStack {
                CastConnectView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showCast = false }
                        }
                    }
            }
            .presentationDetents([.large])
        }
        .sheet(isPresented: $showPenFeel) {
            NavigationStack {
                PenFeelSettingsView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showPenFeel = false }
                        }
                    }
            }
        }
        .sheet(isPresented: $showAddText) {
            TextLayerSheet(vm: vm, editingIndex: nil) { idx in
                if let idx, vm.document.layers.indices.contains(idx) {
                    vm.movingTextLayerID = vm.document.layers[idx].id
                }
            }
            .presentationDetents([.large])
        }
        .fullScreenCover(isPresented: $showReplay) {
            ReplayView(page: vm.document.pages[min(vm.currentPage, vm.document.pages.count - 1)],
                       canvasSize: vm.document.canvasSize,
                       backgroundHex: vm.document.backgroundHex,
                       template: vm.document.template)
        }
        .confirmDeletion($deletion)
        .onAppear {
            vm.attach(store: store)
            CastSession.shared.attach(vm)
            vm.prepareTutorialStep()
            // Default to a landscape-locked canvas on iPad; unlock or re-lock
            // any time via ••• → Orientation. (Disabled under UI tests, where
            // a forced rotation desyncs XCUITest's coordinate space.)
            let uiTestNoLock = ProcessInfo.processInfo.environment["UITEST_DISABLE_ORIENTATION_LOCK"] != nil
            if isRegular && !orientation.isLocked && !uiTestNoLock {
                orientation.lock(to: .landscape)
            }
        }
        .onDisappear { vm.save(); orientation.unlock(); CastSession.shared.detach(vm) }
        .onChange(of: store.saveWarning) { _, warning in
            if let warning { vm.showToast(warning) }
        }
        .onChange(of: vm.width) { _, _ in vm.rememberBrush() }
        .onChange(of: vm.brushOpacity) { _, _ in vm.rememberBrush() }
        .onChange(of: inspector) { _, tab in
            if tab != nil { showShortcuts = false; closeDialogs() }
        }
        .onChange(of: isRegular) { _, _ in inspector = nil; showShortcuts = false; pagesPanelCollapsed = true }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background || phase == .inactive { vm.save() }
        }
        .sheet(isPresented: $showLayers) {
            LayersPanel(vm: vm).presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showBrushes) {
            BrushPanel(vm: vm).presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showShapes) {
            ShapesPanel(vm: vm).presentationDetents([.medium, .large])
        }
        .onChange(of: vm.toolMode) { _, mode in
            if mode != .shape && mode != .draw { inspector = nil }
            if mode == .lasso { showSelectionPanel = true }
            showFillColor = false
            showSmudgeOptions = false
            // Shape/fill/stardust placement maps taps at the fit scale; snap zoom
            // so the overlay registers with the canvas content.
            if mode == .shape || mode == .fill || mode == .lasso { canvasHandle.resetZoom() }
        }
        .onChange(of: vm.brush) { _, brush in
            if brush.isStamp { canvasHandle.resetZoom() }
        }
        .onChange(of: vm.isBrushErasing && vm.isStampActive) { _, active in
            // Particle erasers place stamps at the fit scale, like particle brushes.
            if active { canvasHandle.resetZoom() }
        }
        .photosPicker(isPresented: $showPhotoPicker, selection: $photoItem, matching: .images)
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            let target = photoTarget
            photoItem = nil
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let image = UIImage(data: data) {
                    switch target {
                    case .insert: vm.insertImage(image)
                    case .reference: vm.importReference(image)
                    case .floating: floatingPhoto = image
                    }
                }
            }
        }
        .fileImporter(isPresented: $showFileImporter, allowedContentTypes: [.image]) { result in
            guard case .success(let url) = result else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if let data = try? Data(contentsOf: url), let image = UIImage(data: data) {
                vm.insertImage(image)
            }
        }
        .fullScreenCover(item: Binding(get: { arImage.map { ARImageBox(image: $0) } },
                                       set: { arImage = $0?.image })) { box in
            ARSketchScreen(image: box.image)
        }
    }

    /// Bottom page navigator: flip between pages, add, or delete. Mirrors the
    /// pull gesture (drag firmly past the bottom edge = next/new page, past
    /// the top edge = previous page).
    private var pageControl: some View {
        HStack(spacing: 14) {
            Button { vm.previousPage() } label: {
                Image(systemName: "chevron.up")
            }
            .disabled(vm.currentPage == 0)
            .accessibilityIdentifier("prevPage")
            .accessibilityLabel("Previous page")

            Text("Page \(vm.currentPage + 1) / \(vm.pageCount)")
                .font(.subheadline.weight(.medium).monospacedDigit())
                .foregroundStyle(Theme.ink)
                .frame(minWidth: 92)
                .accessibilityIdentifier("pageIndicator")

            Button { vm.nextPage() } label: {
                Image(systemName: "chevron.down")
            }
            .disabled(vm.currentPage == vm.pageCount - 1)
            .accessibilityIdentifier("nextPage")
            .accessibilityLabel("Next page")

            Divider().frame(height: 18)
            pagesMenu(docked: false)
        }
        .font(.title3)
        .tint(Theme.primary)
        .padding(.horizontal, 18).padding(.vertical, 10)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().stroke(Theme.ink.opacity(0.08), lineWidth: 1))
        .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
        .padding(.bottom, 14)
    }

    /// Page management: add before/after, clear, delete. Destructive actions
    /// for "all" are confirmed before running.
    private func pagesMenu(docked: Bool) -> some View {
        Group {
            if docked {
                Button { toggleDialog($showPages) } label: { dockIcon("doc.on.doc", open: showPages) }
            } else {
                pagesPopUp
            }
        }
        .accessibilityIdentifier("pagesMenu")
        .accessibilityLabel("Pages")
        .accessibilityValue("Page \(vm.currentPage + 1) / \(vm.pageCount)")
        .confirmationDialog("This affects every page in the sketchbook.",
                            isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }),
                            titleVisibility: .visible) {
            switch confirm {
            case .clearAll:
                Button("Clear All Pages", role: .destructive) { vm.clearAllPages() }
            case .deleteAll:
                Button("Delete All Pages", role: .destructive) { vm.deleteAllPages() }
            case nil:
                EmptyView()
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func requestDeletePage() {
        deletion = DeletionPrompt("Delete page \(vm.currentPage + 1)?",
                                  message: vm.document.pages.count == 1
                                    ? "This is the only page. Its contents will be cleared."
                                    : "All layers on this page will be removed.") {
            vm.deleteCurrentPage()
        }
    }

    private func showPagesSidebar() {
        dismissCanvasPanel()
        pagesPanelCollapsed = false
    }

    private var pagesDialog: some View {
        SideDialog(title: "Pages", close: closeDialogs) {
            ActionGroup {
                ActionRow("Show Pages", "sidebar.left") { showPagesSidebar() }
            }
            DialogSection("Page \(vm.currentPage + 1) of \(vm.pageCount)")
            ActionGroup {
                ActionRow("Previous Page", "chevron.up") { vm.previousPage() }.disabled(vm.currentPage == 0)
                Divider()
                ActionRow("Next Page", "chevron.down") { vm.nextPage() }.disabled(vm.currentPage + 1 == vm.pageCount)
            }
            ActionGroup {
                ActionRow("Add Page Before", "arrow.up.to.line") { pick { vm.addPageBefore() } }
                Divider()
                ActionRow("Add Page After", "arrow.down.to.line") { pick { vm.addPageAfter() } }
            }
            ActionGroup {
                ActionRow("Clear Current Page", "eraser") { pick { requestClearPage() } }
                Divider()
                ActionRow("Clear All Pages", "eraser.line.dashed") { pick { confirm = .clearAll } }
                Divider()
                ActionRow("Delete Current Page", "trash", role: .destructive) { pick { requestDeletePage() } }
                Divider()
                ActionRow("Delete All Pages", "trash.slash", role: .destructive) { pick { confirm = .deleteAll } }
            }
        }
    }

    private var pagesPopUp: some View {
        Menu {
            if isRegular {
                Button("Show Pages", systemImage: "sidebar.left") { showPagesSidebar() }
                Section("Page \(vm.currentPage + 1) of \(vm.pageCount)") {
                    Button("Previous Page") { vm.previousPage() }.disabled(vm.currentPage == 0)
                    Button("Next Page") { vm.nextPage() }.disabled(vm.currentPage + 1 == vm.pageCount)
                }
            }
            Button { vm.addPageBefore() } label: { Label("Add Page Before", systemImage: "arrow.up.to.line") }
            Button { vm.addPageAfter() } label: { Label("Add Page After", systemImage: "arrow.down.to.line") }
            Divider()
            Button { requestClearPage() } label: { Label("Clear Current Page", systemImage: "eraser") }
            Button { confirm = .clearAll } label: { Label("Clear All Pages", systemImage: "eraser.line.dashed") }
            Divider()
            Button(role: .destructive) {
                requestDeletePage()
            } label: {
                Label("Delete Current Page", systemImage: "trash")
            }
            Button(role: .destructive) { confirm = .deleteAll } label: {
                Label("Delete All Pages", systemImage: "trash.slash")
            }
        } label: {
            Image(systemName: "doc.on.doc")
                .frame(minWidth: isRegular ? 44 : nil, minHeight: isRegular ? 44 : nil)
        }
    }

    private func openPicker(_ tab: SidePanelTab, sheet: () -> Void) {
        if isRegular {
            pagesPanelCollapsed = true
            inspector = inspector == tab ? nil : tab
        } else {
            sheet()
        }
    }

    private func performShortcut(_ action: PencilTapAction) {
        if action != .quickMenu { showQuickMenu = false }
        switch action {
        case .undo: if vm.canUndo { vm.undo() }
        case .redo: if vm.canRedo { vm.redo() }
        case .eraser: vm.togglePencilEraser()
        case .brush: vm.toolMode = .draw
        case .smudge: vm.toolMode = .smudge
        case .fill: vm.toolMode = .fill
        case .eyedropper: vm.toggleEyedropper()
        case .layers:
            canvasOnly = false
            openPicker(.layers) { showLayers = true }
        case .colours:
            canvasOnly = false
            openColorPanel()
        case .quickMenu: showQuickMenu.toggle()
        case .fullScreen: canvasOnly.toggle()
        case .off: break
        }
    }

    private func dismissCanvasPanel() {
        inspector = nil
        showShortcuts = false
        closeDialogs()
    }

    private func closeDialogs() {
        showActions = false
        showAdjustments = false
        showFillColor = false
        showSmudgeOptions = false
        showShare = false
        showPages = false
        showTransform = false
        showWidth = false
    }

    /// Close the dialog, then do what its row asked for.
    private func pick(_ run: () -> Void) {
        withAnimation(.easeOut(duration: 0.18)) { closeDialogs() }
        run()
    }

    private func workspace(sideTools: Bool) -> some View {
        VStack(spacing: 0) {
            if !sideTools && !canvasOnly { Deferred { topBar }; Divider() }
            // iPhone only: on iPad nothing may open above the canvas (it pushed the
            // page down); these are dialogs beside the side panels instead.
            if !isRegular && !canvasOnly {
                if vm.isolateActiveLayer { showAllLayersButton.padding(6) }
                if vm.toolMode == .lasso { SelectionBar(vm: vm).padding(.bottom, 6) }
            }
            Deferred { canvasArea }
                .background(Theme.background)
                .overlay(alignment: .bottom) { if !isRegular && !canvasOnly { Deferred { pageControl } } }
                .overlay(alignment: .leading) {
                    if !canvasOnly {
                        Deferred { brushSidebar(sideTools: sideTools) }
                            // Clear of the floating iPad window controls.
                            .padding(.top, sideTools ? 44 : 0).padding(.bottom, sideTools ? 8 : 0)
                    }
                }
                .overlay {
                    if !canvasOnly, let photo = floatingPhoto {
                        FloatingReference(photo: photo) { floatingPhoto = nil }
                    }
                }
                .overlay(alignment: .trailing) {
                    if sideTools { sideToolbar }
                }
                .overlay(alignment: .trailing) {
                    if isRegular && !sideTools && !canvasOnly {
                        panelRail
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if canvasOnly {
                        Button { canvasOnly = false } label: {
                            Image(systemName: "arrow.down.right.and.arrow.up.left")
                                .frame(width: 44, height: 44).background(.thinMaterial, in: Circle())
                        }.accessibilityLabel("Show drawing tools").padding(8)
                    } else { CastChip { showCast = true } }
                }
                .overlay(alignment: .topLeading) {
                    if isRegular && !pagesPanelCollapsed && !canvasOnly {
                        PagesSidebar(vm: vm) { pagesPanelCollapsed = true }
                            .dialogCard().padding(.vertical, 8)
                            .padding(.leading, CanvasWorkspace.gutter + 6)
                    }
                }
                // At the top like the other dialogs, but clear of a tutorial's card.
                .overlay(alignment: vm.document.tutorial == nil ? .topTrailing : .trailing) {
                    if isRegular && !canvasOnly && inspector == nil {
                        VStack(alignment: .trailing, spacing: 10) {
                            if vm.toolMode == .lasso && showSelectionPanel && !showTransform {
                                Deferred { SelectionBar(vm: vm) { showSelectionPanel = false } }
                                    .transition(.move(edge: .trailing).combined(with: .opacity))
                            }
                            if vm.isolateActiveLayer {
                                showAllLayersButton.padding(10)
                                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                            }
                        }
                        .padding(.vertical, 8)
                        .padding(.trailing, CanvasWorkspace.gutter + 6)
                    }
                }
                .overlay(alignment: .topLeading) {
                    if sideTools {
                        leftDialog.padding(.vertical, 8).padding(.leading, CanvasWorkspace.gutter + 6)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if sideTools {
                        rightDialog.padding(.vertical, 8).padding(.trailing, CanvasWorkspace.gutter + 6)
                    }
                }
                // Quick Tools opens beside the panel that holds its button.
                .overlay(alignment: sideTools ? .topLeading : .topTrailing) {
                    if isRegular && showShortcuts && !canvasOnly {
                        shortcuts
                            .padding(.vertical, 8)
                            .padding(sideTools ? .leading : .trailing, CanvasWorkspace.gutter + 6)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if isRegular && !canvasOnly, let inspector {
                        EditorSidePanel(vm: vm, tab: inspector,
                                        onCollapse: { self.inspector = nil })
                            .padding(.vertical, 8)
                            .padding(.trailing, CanvasWorkspace.gutter + 6)
                    }
                }
        }
    }

    private var showAllLayersButton: some View {
        Button("Showing selected layer only · Show all") { vm.isolateActiveLayer = false }
            .font(.caption.bold())
    }

    private func panelToggle(onLeft: Bool) -> some View {
        let open = showShortcuts || (!onLeft && inspector != nil)
        return Button {
            withAnimation(.easeInOut(duration: 0.18)) {
                pagesPanelCollapsed = true
                dismissCanvasPanel()
                showShortcuts = !open
            }
        } label: {
            if onLeft {
                dockIcon("sidebar.left", open: open)
            } else {
                Image(systemName: open ? "chevron.right" : "sidebar.right").frame(width: 44, height: 44)
            }
        }
        .accessibilityLabel(open ? "Collapse panel" : "Show panel")
    }

    /// A panel button, filled while the dialog it opened is showing.
    private func dockIcon(_ symbol: String, open: Bool) -> some View {
        Image(systemName: symbol)
            .frame(width: 44, height: 44)
            .foregroundStyle(open ? Theme.onEmber : Theme.ink)
            .background(open ? Theme.primary : .clear, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .contentShape(Rectangle())
    }

    private var shortcuts: some View {
        SideDialog(title: "Quick Tools", close: { showShortcuts = false }) {
            ActionGroup {
                Toggle("Smooth Circles", isOn: $vm.autoRoundEnabled).frame(minHeight: 48)
                Divider()
                Toggle("Shape Snap", isOn: $vm.shapeSnapEnabled).frame(minHeight: 48)
            }
            ActionGroup {
                guidesMenuContent
                Divider()
                ActionRow("Pressure and Smoothing", "scribble.variable") { showShortcuts = false; showPenFeel = true }
            }
            ActionGroup {
                ActionRow("Add Text", "textformat") { showShortcuts = false; vm.commitSelection(); showAddText = true }
                Divider()
                ActionRow("Replay", "play.rectangle") { showShortcuts = false; vm.commitSelection(); showReplay = true }
            }
        }
        .dialogCard()
    }

    @ViewBuilder private var historyButtons: some View {
        Button { vm.undo() } label: { railItem("Undo", "arrow.uturn.backward") }
            .buttonStyle(HistoryButtonStyle()).disabled(!vm.canUndo).keyboardShortcut("z", modifiers: .command)
            .accessibilityHint("Double-tap the canvas with one finger or tap with two fingers to undo.")
        Button { vm.redo() } label: { railItem("Redo", "arrow.uturn.forward") }
            .buttonStyle(HistoryButtonStyle()).disabled(!vm.canRedo).keyboardShortcut("z", modifiers: [.command, .shift])
    }

    private struct HistoryButtonStyle: ButtonStyle {
        @Environment(\.isEnabled) var enabled
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .foregroundStyle(enabled ? Theme.onEmber : Theme.mutedInk)
                .background(enabled ? Theme.primary : Theme.ink.opacity(0.07), in: RoundedRectangle(cornerRadius: 11))
                .opacity(configuration.isPressed ? 0.7 : 1)
        }
    }

    private func railItem(_ title: String, _ icon: String) -> some View {
        VStack(spacing: 2) {
            Image(systemName: icon)
            Text(title).font(.caption2.weight(.medium))
        }
        .frame(width: 44, height: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore).accessibilityLabel(title)
    }

    private var panelRail: some View {
        VStack(spacing: 6) {
            panelToggle(onLeft: false)
            Divider().frame(width: 26)
            Button { canvasHandle.resetZoom() } label: { railItem("Fit", "arrow.up.left.and.arrow.down.right") }
            Button { vm.isRulerActive.toggle() } label: {
                railItem("Ruler", vm.isRulerActive ? "ruler.fill" : "ruler")
            }
            .accessibilityValue(vm.isRulerActive ? "On" : "Off")
        }
        .padding(.vertical, 6)
        .frame(width: 48)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .padding(.trailing, 2)
    }

    /// Right panel: painting tools (brush … layers, colour), then selection
    /// and transform. Everything opened from here appears to its left.
    private var sideToolbar: some View {
        VStack(spacing: 0) {
            trailingTools(docked: true)
            Divider().padding(.vertical, 8)
            toolButton(.lasso)
            Button { toggleDialog($showTransform) } label: { dockIcon("crop.rotate", open: showTransform) }
                .help("Transform")
                .accessibilityLabel("Transform")
        }
        .font(.body)
        .foregroundStyle(Theme.ink)
        .frame(width: CanvasWorkspace.gutter)
        .padding(.vertical, 4)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16))
    }

    /// Top of the left panel: Gallery and the document-level menus. Everything
    /// opened from here appears to its right.
    @ViewBuilder private var documentTools: some View {
        VStack(spacing: 0) {
            galleryButton(showTitle: false)
            Deferred { overflowMenu(docked: true) }
            Deferred { adjustmentMenu(docked: true) }
            Button { toggleDialog($showShare) } label: { dockIcon("square.and.arrow.up", open: showShare) }
                .help("Share")
                .accessibilityLabel("Share")
                .accessibilityIdentifier("shareMenu")
            pagesMenu(docked: true)
            panelToggle(onLeft: true)
        }
        Divider().frame(width: 26)
    }

    // MARK: - Top toolbar

    /// Procreate-style arrangement: Gallery + actions / adjustments /
    /// selection / transform on the LEFT, painting tools + layers + colour on
    /// the RIGHT. Size, opacity and undo/redo live in the left sidebar.
    private var topBar: some View {
        Group {
            if isRegular {
                HStack(spacing: 4) {
                    // Keep Gallery clear of the floating iPad window controls.
                    backButton.padding(.leading, 60)
                    Divider().frame(height: 28)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 4) {
                            Deferred { leadingTools }
                            Spacer(minLength: 16)
                            Deferred { trailingTools(docked: false) }
                        }
                        Deferred { toolStrip }
                    }
                }
            } else {
                // iPhone: one row is wider than the screen, so use two rows
                // (selection/adjust tools, then painting tools at full width).
                VStack(spacing: 0) {
                    HStack(spacing: 4) {
                        backButton
                        Divider().frame(height: 28)
                        Deferred { leadingTools }
                        Spacer(minLength: 0)
                    }
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 2) {
                            Spacer(minLength: 0)
                            Deferred { trailingTools(docked: false) }
                        }
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 2) { Deferred { trailingTools(docked: false) } }
                        }
                    }
                }
            }
        }
        .font(.title3)
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, isRegular ? 12 : 6).padding(.vertical, isRegular ? 0 : 2)
        .background(Theme.surface)
    }

    /// Fallback single scrolling row when even the split layout does not fit.
    private var toolStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                Deferred { leadingTools }
                Divider().frame(height: 28)
                Deferred { trailingTools(docked: false) }
            }
            .padding(.horizontal, 2)
        }
    }

    private var backButton: some View { galleryButton(showTitle: isRegular) }

    private func galleryButton(showTitle: Bool) -> some View {
        Button {
            vm.commitPendingShape()   // don't drop a shape mid-adjustment
            vm.commitSelection()      // …or a selection mid-transform
            if vm.save() { dismiss() }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "house")
                if showTitle { Text("Gallery").font(.body.weight(.medium)) }
            }
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .help("Gallery")
        .accessibilityLabel("Back")
    }

    /// Left cluster: actions, adjustments, selection, transform, guides.
    @ViewBuilder
    private var leadingTools: some View {
        Deferred { overflowMenu(docked: false) }
        Deferred { adjustmentMenu(docked: false) }
        ShareMenuButton(vm: vm)
        if isRegular { pagesMenu(docked: false) }
        toolButton(.lasso)
        transformMenuButton
        if !isRegular { gridMenuButton }
    }

    /// Right cluster: brush, eraser, shapes, fill, finger toggle, layers, colour.
    @ViewBuilder
    private func trailingTools(docked: Bool) -> some View {
        ForEach(PaintingControl.ordered(toolbarOrder)) { control in
            switch control {
            case .brush: brushButton
            case .smudge: smudgeButton(docked: docked)
            case .eraser: eraserButton
            case .shapes: shapesButton
            case .fill: fillButton(docked: docked)
            case .fingerDrawing: if !isRegular { fingerDrawingButton }
            }
        }
        iconButton("square.3.layers.3d", label: "Layers") {
            openPicker(.layers) { showLayers = true }
        }
        Deferred { colorButton }
    }

    /// Current colour. Tap: colour panel. Drag onto the canvas and release:
    /// Colour Drop (flood fill at the release point).
    private var colorButton: some View {
        Circle()
            .fill(vm.color)
            .frame(width: 30, height: 30)
            .overlay(Circle().stroke(Theme.ink.opacity(0.25), lineWidth: 1))
            .padding(3)
            .overlay(Circle().stroke(Theme.ink.opacity(0.12), lineWidth: 2))
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
            .onTapGesture { openColorPanel() }
            .gesture(DragGesture(minimumDistance: 12, coordinateSpace: .global)
                .onChanged { v in
                    let p = v.location
                    colorDropPoint = p
                    if let anchor = anchoredDrop {
                        dropThreshold = min(1, max(0, vm.fillThreshold + Double(p.x - anchor.x) / 240))
                    } else if !canvasGlobalFrame.contains(p) || vm.fillStyle != .solid {
                        dropCandidate = nil
                    } else if let candidate = dropCandidate, hypot(candidate.x - p.x, candidate.y - p.y) < 8 {
                        return
                    } else {
                        dropCandidate = p
                    }
                }
                .onEnded { v in
                    let target = anchoredDrop ?? v.location
                    if anchoredDrop != nil && canvasGlobalFrame.contains(v.location) {
                        vm.fillThreshold = dropThreshold
                    }
                    colorDropPoint = nil
                    dropCandidate = nil
                    anchoredDrop = nil
                    if canvasGlobalFrame.contains(v.location) { dropColor(atGlobal: target) }
                })
            .task(id: dropCandidate) {
                guard let candidate = dropCandidate else { return }
                do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
                guard dropCandidate == candidate, colorDropPoint != nil else { return }
                dropThreshold = vm.fillThreshold
                anchoredDrop = candidate
                Haptics.select()
            }
            .help("Colour")
            .accessibilityElement()
            .accessibilityLabel("Colour")
            .accessibilityValue(vm.document.colourProfile.hex(UIColor(vm.color)))
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Drag onto the canvas to fill an area")
            .accessibilityAction { openColorPanel() }
    }

    private func openColorPanel() {
        openPicker(.color) { showColorPanel = true }
    }

    /// Release point of a Colour Drop → canvas coordinates → fill.
    private func dropColor(atGlobal p: CGPoint) {
        let f = canvasGlobalFrame
        guard f.width > 0, f.contains(p) else { return }
        let cs = vm.document.canvasSize
        let fit = f.width / max(cs.width, 1)
        let eff = canvasZoom > 0 ? canvasZoom : fit
        let off = canvasZoom > 0 ? canvasOffset : .zero
        let local = CGPoint(x: p.x - f.minX, y: p.y - f.minY)
        vm.colorDrop(at: canvasPoint(local, eff: eff, off: off))
    }

    /// The colour blob following the finger during a Colour Drop.
    private var colorDropMarker: some View {
        GeometryReader { g in
            if let p = anchoredDrop ?? colorDropPoint {
                let o = g.frame(in: .global).origin
                Circle()
                    .fill(vm.color)
                    .frame(width: 34, height: 34)
                    .overlay(Circle().stroke(.white, lineWidth: 3))
                    .shadow(color: .black.opacity(0.3), radius: 4, y: 2)
                    .position(x: p.x - o.x, y: p.y - o.y - 36)
                if anchoredDrop != nil {
                    Text("Threshold \(Int((dropThreshold * 100).rounded()))%")
                        .font(.caption.bold()).monospacedDigit()
                        .padding(8).background(.regularMaterial, in: Capsule())
                        .position(x: g.size.width / 2, y: 75)
                }
            }
        }
        .allowsHitTesting(false)
    }

    /// Fixed left sidebar (Procreate layout): brush SIZE on top, the
    /// eyedropper, brush OPACITY below, then undo / redo. Each slider is
    /// labelled for VoiceOver, shows its value, and previews the dab while dragging. On a
    /// landscape iPad, Gallery and the document menus sit above them. Size
    /// follows the eraser when the eraser is the active tool.
    private func brushSidebar(sideTools: Bool) -> some View {
        let erasing = vm.toolMode == .erase
        let smudging = vm.toolMode == .smudge
        let sizeValue = vm.toolSizePercent
        let diameter = vm.toolDiameter
        let screenDiameter = vm.screenDiameter(zoom: canvasZoom > 0 ? canvasZoom : 1)
        return VStack(spacing: 6) {
            if sideTools { documentTools }
            if !isRegular { sidebarTitle(smudging ? "Smudge" : erasing ? "Eraser" : "Size", icon: "circle.circle") }
            VerticalSlider(value: $vm.toolSizePercent, range: 1...100,
                           label: smudging ? "Smudge size" : erasing ? "Eraser size" : "Brush size slider",
                           valueText: "\(Int(sizeValue))% · ≈ \(Int(diameter.rounded())) \(vm.isStampActive ? "pt" : "px")") {
                let d = min(max(screenDiameter, 1), 56)
                Circle()
                    .fill(erasing || smudging ? Theme.ink.opacity(0.15) : vm.color)
                    .overlay(Circle().stroke(Theme.ink.opacity(0.35), lineWidth: erasing || smudging ? 1.5 : 0))
                    .frame(width: d, height: d)
            }
            .frame(minHeight: 24, maxHeight: isRegular ? 150 : 104)
            // The value doubles as the size-options button.
            Button { if sideTools { toggleDialog($showWidth) } else { showWidth.toggle() } } label: {
                Text("\(Int(sizeValue.rounded()))%")
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(sideTools && showWidth ? Theme.onEmber : Theme.ink)
                    .frame(width: 40, height: 22)
                    .background(sideTools && showWidth ? Theme.primary : Theme.ink.opacity(0.06), in: Capsule())
            }
            .accessibilityLabel("Size options")
            .accessibilityValue("\(Int(sizeValue.rounded()))%")
            .popover(isPresented: sideTools ? .constant(false) : $showWidth) { sizeDialog.presentationCompactAdaptation(.popover) }

            // Eyedropper (Procreate's modify button): tap, then touch the canvas.
            Button {
                vm.toggleEyedropper()
            } label: {
                Image(systemName: "eyedropper")
                    .font(.body.weight(.medium))
                    .foregroundStyle(vm.eyedropperArmed ? Theme.onEmber : Theme.ink)
                    .frame(width: 34, height: 30)
                    .background(vm.eyedropperArmed ? Theme.primary : Theme.ink.opacity(0.06),
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .padding(.vertical, 2)
            .accessibilityLabel("Eyedropper")
            .accessibilityIdentifier("sidebarEyedropper")

            // Procreate layout: while smudging, the lower slider is Strength;
            // while erasing, the eraser's own opacity (brush erasers only).
            let opacityBinding: Binding<Double> = vm.drawsSolidColour ? .constant(1) : $vm.brushOpacity
            let lowerValue = smudging ? vm.smudgeSettings.strength : erasing ? vm.eraseOpacity : opacityBinding.wrappedValue
            if !isRegular { sidebarTitle(smudging ? "Strength" : vm.drawsSolidColour ? "Solid" : "Opacity", icon: "circle.lefthalf.filled") }
            VerticalSlider(value: smudging ? $vm.smudgeSettings.strength : erasing ? $vm.eraseOpacity : opacityBinding,
                           range: smudging ? SmudgeSettings.strengthRange : 0.05...1,
                           label: smudging ? "Smudge strength" : erasing ? "Eraser opacity" : "Brush opacity",
                           valueText: "\(Int((lowerValue * 100).rounded()))%") {
                if smudging {
                    SmudgeStrengthPreview(strength: vm.smudgeSettings.strength, color: vm.color)
                        .frame(width: 56, height: 28)
                } else if erasing {
                    ZStack {
                        CheckerboardBackground()
                        Theme.ink.opacity(0.15 + 0.6 * vm.eraseOpacity)
                    }
                    .frame(width: 40, height: 40)
                    .clipShape(Circle())
                } else {
                    ZStack {
                        CheckerboardBackground()
                        vm.color.opacity(vm.brushOpacity)
                    }
                    .frame(width: 40, height: 40)
                    .clipShape(Circle())
                }
            }
            .frame(minHeight: 24, maxHeight: isRegular ? 150 : 104)
            // The Standard eraser always erases fully.
            .disabled(vm.drawsSolidColour || (erasing && !vm.hasEraserTexture))
            .opacity(erasing && !vm.hasEraserTexture ? 0.4 : 1)
            Text("\(Int((lowerValue * 100).rounded()))%")
                .font(.caption.monospacedDigit().weight(.semibold))
                .foregroundStyle(Theme.ink)
                .frame(width: 40, height: 22)
                .accessibilityHidden(true)
            Divider().frame(width: 26)
            historyButtons
        }
        .font(.body)
        .foregroundStyle(Theme.ink)
        .padding(.vertical, 8).padding(.horizontal, 2)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.ink.opacity(0.08)))
        .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
        .padding(.leading, 4)
    }

    /// Small icon + caption heading a sidebar slider.
    private func sidebarTitle(_ title: String, icon: String) -> some View {
        VStack(spacing: 1) {
            Image(systemName: icon).font(.caption2.weight(.semibold))
            Text(title.uppercased())
                .font(.system(size: 8.5, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .foregroundStyle(Theme.mutedInk)
        .frame(width: 44)
        .accessibilityHidden(true)
    }

    /// iPad Actions brush-size submenu: the current size with a dot preview;
    /// pick a preset or open the size options.
    private var sizeMenuButton: some View {
        let erasing = vm.toolMode == .erase
        let smudging = vm.toolMode == .smudge
        let current = vm.toolSizePercent
        let presets: [Double] = [1, 5, 10, 15, 20, 25, 30, 40, 50, 60, 70, 80, 90, 100]
        return Menu {
            Section(smudging ? "Smudge Size" : erasing ? "Eraser Size" : "Brush Size") {
                ForEach(presets, id: \.self) { p in
                    Button {
                        vm.toolSizePercent = p
                        Haptics.select()
                    } label: {
                        if abs(p - current) < 0.5 {
                            Label("\(Int(p))%", systemImage: "checkmark")
                        } else {
                            Text("\(Int(p))%")
                        }
                    }
                }
            }
            Button { performAction { showWidth = true } } label: {
                Label("Custom Size…", systemImage: "slider.horizontal.3")
            }
        } label: {
            HStack(spacing: 5) {
                Circle()
                    .fill(Theme.ink)
                    .frame(width: max(4, min(vm.toolDiameter * 0.45, 18)), height: max(4, min(vm.toolDiameter * 0.45, 18)))
                    .frame(width: 18, height: 18)
                Text("\(Int(current.rounded()))%")
                    .font(.body.monospacedDigit())
                Image(systemName: "chevron.up.chevron.down").font(.caption.weight(.semibold))
            }
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 8)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .help(smudging ? "Smudge size" : erasing ? "Eraser size" : "Brush size")
        .accessibilityLabel(smudging ? "Smudge size" : erasing ? "Eraser size" : "Brush size")
        .accessibilityValue("\(Int(current.rounded()))%")
        .accessibilityIdentifier("sizeMenu")
    }

    /// A toolbar icon button with a HIG-compliant 44×44 pt tap target.
    private func iconButton(_ systemName: String, label: String,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .help(label)
        .accessibilityLabel(label)
    }

    // Brush (draw) — shows the current brush and opens the brush picker.
    private var brushButton: some View {
        Button {
            if vm.toolMode != .draw { inspector = nil }
            vm.toolMode = .draw
            openPicker(.brush) { showBrushes = true }
        } label: {
            Image(systemName: vm.brush.systemImage)
                .foregroundStyle(vm.toolMode == .draw ? Theme.onEmber : Theme.ink)
                .padding(.horizontal, toolPad).frame(minWidth: 44, minHeight: 44)
                .background(vm.toolMode == .draw ? Theme.primary : .clear,
                            in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .help("Brushes")
        .accessibilityLabel("Brushes")
    }

    // Smudge — tap to select; tap again (when active) for size + strength.
    private func smudgeButton(docked: Bool) -> some View {
        Button {
            if vm.toolMode == .smudge {
                if docked { toggleDialog($showSmudgeOptions) } else { showWidth = true }
            } else { vm.toolMode = .smudge; Haptics.select() }
        } label: {
            Image(systemName: ToolMode.smudge.systemImage)
                .foregroundStyle(vm.toolMode == .smudge ? Theme.onEmber : Theme.ink)
                .padding(.horizontal, toolPad).frame(minWidth: 44, minHeight: 44)
                .background(vm.toolMode == .smudge ? Theme.primary : .clear,
                            in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .help("Smudge")
        .accessibilityLabel("Smudge")
    }

    private func tapEraser() {
        if vm.toolMode == .erase {
            openPicker(.brush) { showBrushes = true }
        } else {
            vm.toolMode = .erase
            Haptics.select()
        }
    }

    private var eraserButton: some View {
        Image(systemName: vm.isBrushErasing ? "eraser.fill" : "eraser")
            .foregroundStyle(vm.toolMode == .erase ? Theme.onEmber : Theme.ink)
            .padding(.horizontal, toolPad).frame(minWidth: 44, minHeight: 44)
            .background(vm.toolMode == .erase ? Theme.primary : .clear,
                        in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .contentShape(Rectangle())
            .gesture(LongPressGesture(minimumDuration: 0.45).exclusively(before: TapGesture())
                .onEnded { gesture in
                    switch gesture {
                    case .first: vm.eraseWithCurrentBrush()
                    case .second: tapEraser()
                    }
                }
            )
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { tapEraser() }
            .accessibilityAction(named: "Erase with current brush") { vm.eraseWithCurrentBrush() }
            .help("Eraser")
            .accessibilityLabel("Eraser")
            .accessibilityValue(vm.eraserBrush?.title ?? (vm.editableEraser ? "Editable Ink Only" : "Standard"))
            .accessibilityHint("At 100 percent, erase completely. Lower opacity to use brush texture. Tap again to choose an eraser.")
    }

    // Shapes — selects shape mode and opens the shape picker.
    private var shapesButton: some View {
        Button {
            vm.toolMode = .shape
            openPicker(.shapes) { showShapes = true }
        } label: {
            Image(systemName: vm.shapeKind.systemImage)
                .foregroundStyle(vm.toolMode == .shape ? Theme.onEmber : Theme.ink)
                .padding(.horizontal, toolPad).frame(minWidth: 44, minHeight: 44)
                .background(vm.toolMode == .shape ? Theme.primary : .clear,
                            in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .help("Shapes")
        .accessibilityLabel("Shapes")
    }

    /// Grid / template picker, promoted from the overflow menu to the top bar.
    private var gridMenuButton: some View {
        Menu {
            ForEach(TemplateKind.allCases) { kind in
                Button { vm.setTemplate(kind) } label: {
                    Label(kind.title, systemImage: vm.document.template == kind ? "checkmark" : kind.systemImage)
                }
            }
        } label: {
            Image(systemName: "grid")
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .help("Grid & Template")
        .accessibilityLabel("Grid")
    }

    /// Flip / fit transform menu, promoted from the overflow menu to the top bar.
    private var transformMenuButton: some View {
        Menu {
            ForEach(TransformMode.allCases) { mode in
                Button { vm.beginTransform(mode) } label: {
                    Label(mode.title, systemImage: mode.systemImage)
                }
            }
            Divider()
            Button { vm.flipSelectionOrLayer(horizontal: true) } label: {
                Label("Flip Horizontal", systemImage: "arrow.left.and.right.righttriangle.left.righttriangle.right")
            }
            Button { vm.flipSelectionOrLayer(horizontal: false) } label: {
                Label("Flip Vertical", systemImage: "arrow.up.and.down.righttriangle.up.righttriangle.down")
            }
            Button { vm.rotateSelectionOrLayer(by: .pi / 4) } label: {
                Label("Rotate 45°", systemImage: "rotate.right")
            }
            Divider()
            Button { canvasHandle.resetZoom() } label: {
                Label("Fit to Canvas", systemImage: "arrow.up.left.and.down.right.magnifyingglass")
            }
        } label: {
            Image(systemName: "crop.rotate")
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .help("Transform")
        .accessibilityLabel("Transform")
    }

    private var transformDialog: some View {
        SideDialog(title: "Transform", close: closeDialogs) {
            ActionGroup {
                ForEach(TransformMode.allCases) { mode in
                    if mode != TransformMode.allCases.first { Divider() }
                    ActionRow(mode.title, mode.systemImage) {
                        pick { showSelectionPanel = true; vm.beginTransform(mode) }
                    }
                }
            }
            ActionGroup {
                ActionRow("Flip Horizontal", "arrow.left.and.right.righttriangle.left.righttriangle.right") {
                    pick { vm.flipSelectionOrLayer(horizontal: true) }
                }
                Divider()
                ActionRow("Flip Vertical", "arrow.up.and.down.righttriangle.up.righttriangle.down") {
                    pick { vm.flipSelectionOrLayer(horizontal: false) }
                }
                Divider()
                ActionRow("Rotate 45°", "rotate.right") { pick { vm.rotateSelectionOrLayer(by: .pi / 4) } }
            }
            ActionGroup {
                ActionRow("Fit to Canvas", "arrow.up.left.and.down.right.magnifyingglass") {
                    pick { canvasHandle.resetZoom() }
                }
            }
        }
    }

    /// Fill tool — tap to select; tap again (when active) for the colour
    /// dialog. Opening the dialog on the FIRST tap would swallow the next
    /// canvas tap as a popover dismissal, forcing an extra tap before every
    /// fill (mirrors the eraser button's tap-again-for-size pattern).
    private func fillButton(docked: Bool) -> some View {
        Button {
            if vm.toolMode == .fill { if docked { toggleDialog($showFillColor) } else { showFillColor = true } }
            else { vm.toolMode = .fill; Haptics.select() }
        } label: {
            Image(systemName: ToolMode.fill.systemImage)
                .foregroundStyle(vm.toolMode == .fill ? Theme.onEmber : Theme.ink)
                .padding(.horizontal, toolPad).frame(minWidth: 44, minHeight: 44)
                .background(vm.toolMode == .fill ? Theme.primary : .clear,
                            in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .help("Fill")
        .accessibilityLabel("Fill")
        .popover(isPresented: docked ? .constant(false) : $showFillColor) { fillColorPopover }
    }

    /// Fill dialog: Solid / Linear / Radial, the colours, and (for gradients)
    /// the Gradient Library.
    private var fillColorPopover: some View {
        Deferred {
            FillOptionsView(vm: vm, width: isRegular ? DialogMetrics.width : DialogMetrics.phoneWidth) { showFillColor = false }
        }
    }

    /// Finger drawing on/off, visible in the bar (not buried in the overflow
    /// menu): with the iPad default being Pencil-only, users without an Apple
    /// Pencil need one obvious tap to start drawing with a finger.
    private var fingerDrawingButton: some View {
        Button { vm.setFingerDrawing(!vm.fingerDrawingEnabled) } label: {
            Image(systemName: vm.fingerDrawingEnabled ? "hand.draw.fill" : "hand.draw")
                .foregroundStyle(vm.fingerDrawingEnabled ? Theme.onEmber : Theme.ink)
                .frame(minWidth: 44, minHeight: 44)
                .background(vm.fingerDrawingEnabled ? Theme.primary : .clear,
                            in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .help(vm.fingerDrawingEnabled ? "Finger drawing on" : "Finger drawing off (Pencil only)")
        .accessibilityLabel("Finger drawing")
    }

    private func toolButton(_ mode: ToolMode) -> some View {
        Button {
            if mode == .lasso, vm.toolMode == .lasso, isRegular {
                // iPad: tapping the active Select tool shows or hides its dialog.
                showSelectionPanel = inspector != nil || !showSelectionPanel
                dismissCanvasPanel()
            }
            vm.toolMode = mode
        } label: {
            Image(systemName: mode.systemImage)
                .foregroundStyle(vm.toolMode == mode ? Theme.onEmber : Theme.ink)
                .frame(minWidth: 44, minHeight: 44)
                .background(vm.toolMode == mode ? Theme.primary : Color.clear,
                            in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .accessibilityLabel(mode.title)
    }

    private func adjustmentMenu(docked: Bool) -> some View {
        Button {
            toggleDialog($showAdjustments)
        } label: {
            dockIcon("wand.and.stars", open: showAdjustments)
        }
        .accessibilityLabel("Adjustments")
        .help("Adjustments")
        .popover(isPresented: docked ? .constant(false) : $showAdjustments, arrowEdge: .top) { adjustmentsDialog }
    }

    /// Occasional actions grouped into an overflow menu to keep the bar uncluttered.
    private func overflowMenu(docked: Bool) -> some View {
        Button {
            toggleDialog($showActions)
        } label: {
            dockIcon("wrench.adjustable.fill", open: showActions)
        }
        .help("Actions")
        .accessibilityLabel("Actions")
        .accessibilityIdentifier("More options")
        .popover(isPresented: docked ? .constant(false) : $showActions, arrowEdge: .top) { actionsDialog }
    }

    private var adjustmentsDialog: some View {
        AdjustmentsPanel(vm: vm, isPopover: isRegular) { showAdjustments = false }
    }

    private var actionsDialog: some View {
        ActionsPalette(isPopover: isRegular, close: { showActions = false }) { section in
            actionRows(section)
        }
        .onDisappear {
            let run = afterActions
            afterActions = nil
            run?()
        }
    }

    /// Dialogs opened from the side panels (landscape iPad). They are docked in
    /// the workspace, not system popovers: a popover beside a screen-edge panel
    /// covers the panel or runs off the screen.
    @ViewBuilder private var leftDialog: some View {
        Group {
            if showActions { Deferred { actionsDialog.dialogCard() } }
            else if showAdjustments { Deferred { adjustmentsDialog.dialogCard() } }
            else if showShare { Deferred { shareDialog.dialogCard() } }
            else if showPages { Deferred { pagesDialog.dialogCard() } }
            else if showWidth { Deferred { sizeDialog.dialogCard() } }
        }
        .transition(.move(edge: .leading).combined(with: .opacity))
    }

    @ViewBuilder private var rightDialog: some View {
        Group {
            if showFillColor { fillColorPopover.dialogCard() }
            else if showSmudgeOptions { Deferred { sizeDialog.dialogCard() } }
            else if showTransform { Deferred { transformDialog.dialogCard() } }
        }
        .transition(.move(edge: .trailing).combined(with: .opacity))
    }

    private var dialogOpen: Bool {
        showActions || showAdjustments || showFillColor || showSmudgeOptions
            || showShare || showPages || showTransform || showWidth
    }

    /// Open one dialog and close every other panel; tapping its button again closes it.
    private func toggleDialog(_ dialog: Binding<Bool>) {
        let open = !dialog.wrappedValue
        pagesPanelCollapsed = true
        dismissCanvasPanel()
        withAnimation(.easeOut(duration: 0.18)) { dialog.wrappedValue = open }
    }

    // Wait for the popover to dismiss before presenting a picker or sheet.
    private func performAction(_ run: @escaping () -> Void) {
        afterActions = run
        showActions = false
    }

    @ViewBuilder private func actionRows(_ section: ActionSection) -> some View {
        switch section {
        case .add: addActions
        case .canvas:
            ActionGroup {
                ActionRow("QuickMenu", "square.grid.2x2") { performAction { showQuickMenu = true } }
                Divider()
                ActionRow("Customise Tools", "slider.horizontal.3") { performAction { showShortcutSettings = true } }
                Divider()
                ActionRow("Full Screen", "arrow.up.left.and.arrow.down.right") { performAction { canvasOnly = true } }
            }
            canvasActions
        case .share:
            ActionGroup {
                exportRows([.png, .jpeg, .pdf])
                ActionRow("Contact Sheet", "rectangle.grid.3x1") {
                    performAction { vm.commitPendingShape(); vm.commitSelection(); showContactSheet = true }
                }
            }
            ActionGroup {
                ActionRow("Cast to Screen", "rectangle.on.rectangle") {
                    performAction { vm.commitSelection(); showCast = true }
                }
                Divider()
                ActionRow("View in AR", "arkit") { performAction { arImage = vm.exportedImage() } }
            }
        case .video:
            ActionGroup {
                ActionRow("Replay", "play.rectangle") {
                    performAction { vm.commitSelection(); showReplay = true }
                }
                Divider()
                exportRows([.timelapse30, .timelapseFull])
            }
        case .prefs: preferenceActions
        case .help:
            ActionGroup {
                ForEach(["Undo with a two-finger tap. Redo with a three-finger tap.",
                         "Double-tap the canvas with one finger to undo.",
                         "Pinch to zoom. Choose Canvas → Fit to Canvas to see the whole page.",
                         "Draw a loop and lift to smooth it. Hold an oval and touch with another finger to make a circle.",
                         "Open Tutorials beside Sketches to start a guided drawing."], id: \.self) { tip in
                    Text(tip).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 12)
                    Divider()
                }
            }
        }
    }

    private var addActions: some View {
        Group {
            ActionGroup {
                ActionRow("Insert a File", "folder") { performAction { showFileImporter = true } }
                Divider()
                ActionRow("Insert a Photo", "photo") {
                    performAction { photoTarget = .insert; showPhotoPicker = true }
                }
                Divider()
                ActionRow("Take a Photo", "camera") {
                    performAction {
                        Task { @MainActor in
                            if await SketchCamera.requestAccess() { showCamera = true }
                            else { vm.showToast("Camera unavailable. Check camera access in Settings.") }
                        }
                    }
                }
                Divider()
                ActionRow("Add Text", "textformat") {
                    performAction { vm.commitSelection(); showAddText = true }
                }
            }
            ActionGroup {
                ActionRow("Cut", "scissors") { performAction { vm.copyArtwork(cut: true) } }
                    .disabled(!vm.canCopyArtwork || vm.activeLayerLocked)
                Divider()
                ActionRow("Copy", "doc.on.doc") { performAction { vm.copyArtwork(cut: false) } }
                    .disabled(!vm.canCopyArtwork)
                Divider()
                ActionRow("Copy Canvas", "rectangle.on.rectangle") {
                    performAction {
                        vm.commitPendingShape()
                        vm.commitSelection()
                        UIPasteboard.general.image = LayerCompositor.composite(vm.document,
                            includeReference: false, includeBackground: true, scale: 1)
                        vm.showToast("Canvas copied")
                    }
                }
                Divider()
                ActionRow("Paste", "doc.on.clipboard") {
                    performAction {
                        guard let image = UIPasteboard.general.image else {
                            vm.showToast("Copy an image first")
                            return
                        }
                        vm.commitPendingShape()
                        vm.commitSelection()
                        vm.insertImage(image, preserveCanvasSize: true)
                    }
                }
            }
        }
    }

    private var canvasActions: some View {
        Group {
            ActionGroup {
                ActionRow("Fit to Canvas", "arrow.up.left.and.arrow.down.right") {
                    performAction { canvasHandle.resetZoom() }
                }
                Divider()
                guidesMenuContent
                Divider()
                orientationMenuContent
                Divider()
                ActionRow("Floating Reference", "rectangle.on.rectangle") {
                    performAction { photoTarget = .floating; showPhotoPicker = true }
                }
                Divider()
                ActionRow("Import Reference Photo", "photo.on.rectangle.angled") {
                    performAction { photoTarget = .reference; showPhotoPicker = true }
                }
            }
            ActionGroup {
                ActionRow("Save", "icloud.and.arrow.up") {
                    performAction { vm.commitPendingShape(); vm.commitSelection(); vm.save() }
                }
                Divider()
                Text("\(Int(vm.document.canvasWidth)) × \(Int(vm.document.canvasHeight)) px   ·   \(vm.document.layers.count) layers")
                    .foregroundStyle(Theme.mutedInk)
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            }
        }
    }

    private var preferenceActions: some View {
        Group {
            ActionGroup {
                ActionRow("Pressure and Smoothing", "scribble.variable") {
                    performAction { showPenFeel = true }
                }
                Divider()
                ActionRow(vm.fingerDrawingEnabled ? "Finger Drawing: On" : "Finger Drawing: Off", "hand.draw") {
                    performAction { vm.setFingerDrawing(!vm.fingerDrawingEnabled) }
                }
                Divider()
                Toggle("Smooth Circles", isOn: $vm.autoRoundEnabled).frame(minHeight: 48)
                Divider()
                Toggle("Shape Snap", isOn: $vm.shapeSnapEnabled).frame(minHeight: 48)
            }
            ActionGroup {
                Toggle("Brush Cursor", isOn: $showBrushCursor).frame(minHeight: 48)
                if isRegular {
                    Divider()
                    HStack { Text("Tool Size"); Spacer(); sizeMenuButton }
                }
            }
        }
    }

    @ViewBuilder private func exportRows(_ formats: [ShareFormat]) -> some View {
        ForEach(formats) { format in
            ActionRow(format.title, format.systemImage) { performAction { share(format) } }
            Divider()
        }
    }

    private func share(_ format: ShareFormat, to destination: ShareDestination = .sheet) {
        vm.commitPendingShape()
        vm.commitSelection()
        vm.save()
        actionShare = ShareJob(document: vm.document, format: format, destination: destination)
    }

    /// Same choices as `ShareMenuButton`, which the top bar still uses.
    private var shareDialog: some View {
        SideDialog(title: "Share", close: closeDialogs) {
            DialogSection("Social")
            ActionGroup {
                ActionRow("Post Image to Instagram", "camera") { pick { share(.png, to: .instagram) } }
                Divider()
                ActionRow("Post Time-lapse to Instagram", "play.rectangle") { pick { share(.timelapse30, to: .instagram) } }
            }
            DialogSection("Image")
            ActionGroup {
                ForEach([ShareFormat.png, .jpeg, .pdf]) { f in
                    ActionRow(f.title, f.systemImage) { pick { share(f) } }
                    Divider()
                }
                ActionRow("Contact Sheet", "rectangle.grid.3x1") {
                    pick { vm.commitPendingShape(); vm.commitSelection(); showContactSheet = true }
                }
            }
            DialogSection("Video")
            ActionGroup {
                ActionRow(ShareFormat.timelapse30.title, ShareFormat.timelapse30.systemImage) { pick { share(.timelapse30) } }
                Divider()
                ActionRow(ShareFormat.timelapseFull.title, ShareFormat.timelapseFull.systemImage) { pick { share(.timelapseFull) } }
            }
        }
    }

    /// Size options for the active tool (the left panel's % button), and the
    /// Smudge tool's own dialog.
    private var sizeDialog: some View {
        let smudging = vm.toolMode == .smudge, erasing = vm.toolMode == .erase
        let percent = "\(Int(vm.toolSizePercent.rounded()))%"
        return SideDialog(title: smudging ? "Smudge" : erasing ? "Eraser" : "Brush Size",
                          width: isRegular ? DialogMetrics.width : DialogMetrics.phoneWidth,
                          close: { showWidth = false; showSmudgeOptions = false }) {
            ActionGroup {
                DialogSlider(title: "Size", valueText: percent, value: $vm.toolSizePercent, range: 1...100, step: 1,
                             label: smudging ? "Smudge size" : erasing ? "Eraser size percent" : "Brush size")
                if smudging {
                    Divider()
                    DialogSlider(title: "Strength", valueText: "\(Int((vm.smudgeSettings.strength * 100).rounded()))%",
                                 value: $vm.smudgeSettings.strength, range: SmudgeSettings.strengthRange, label: "Smudge strength")
                }
            }
            if smudging { smudgeOptions }
            ActionGroup {
                Toggle("Brush Cursor on Hover", isOn: $showBrushCursor).frame(minHeight: 48)
                Divider()
                ActionRow("Eyedropper", "eyedropper") { pick { vm.armEyedropper() } }
            }
            if erasing {
                ActionGroup {
                    ActionRow("Clear Current Page", "eraser", role: .destructive) { pick { requestClearPage() } }
                    Divider()
                    ActionRow("Clear All Pages", "eraser.line.dashed", role: .destructive) { pick { confirm = .clearAll } }
                }
            }
        }
    }

    @ViewBuilder private var smudgeOptions: some View {
        ActionGroup {
            Toggle("Use \(vm.brush.title) texture", isOn: $vm.smudgeSettings.useBrushTip).frame(minHeight: 48)
            Divider()
            Toggle("Wet Paint", isOn: $vm.smudgeSettings.wetPaint).frame(minHeight: 48)
            if vm.smudgeSettings.wetPaint {
                Divider()
                DialogSlider(title: "Dilution", valueText: "\(Int((vm.smudgeSettings.dilution * 100).rounded()))%",
                             value: $vm.smudgeSettings.dilution, range: 0...1)
                Divider()
                DialogSlider(title: "Colour Pickup", valueText: "\(Int((vm.smudgeSettings.paintPickup * 100).rounded()))%",
                             value: $vm.smudgeSettings.paintPickup, range: 0...1, label: "Colour pickup")
            }
        }
        DialogHint(vm.smudgeSettings.wetPaint
                   ? "Dilution reduces the starting colour. Pickup adds colour from the layer as you drag."
                   : "High strength pulls paint further. Choose a brush before smudging to change the texture.")
    }

    /// Rulers, symmetry guides, page templates and filter effects — embedded in
    /// the overflow menu so the top bar stays uncluttered.
    @ViewBuilder
    private var guidesMenuContent: some View {
        Menu {
            Button {
                vm.isRulerActive.toggle()
            } label: {
                Label("Ruler", systemImage: vm.isRulerActive ? "checkmark" : "ruler")
            }

            Menu("Symmetry") {
                ForEach(SymmetryMode.allCases) { mode in
                    Button { vm.symmetry = mode } label: {
                        Label(mode.title, systemImage: vm.symmetry == mode ? "checkmark" : mode.systemImage)
                    }
                }
            }

            if vm.perspective != .off {
                Toggle("Drawing Assist", isOn: $vm.drawingAssistEnabled)
            }
            Menu("Drawing Guide") {
                ForEach(PerspectiveGuide.allCases) { g in
                    Button {
                        vm.perspective = g
                        editGuide = [PerspectiveGuide.onePoint, .twoPoint, .threePoint].contains(g)
                    } label: {
                        Label(g.title, systemImage: vm.perspective == g ? "checkmark" : "skew")
                    }
                }
            }

            if [PerspectiveGuide.onePoint, .twoPoint, .threePoint].contains(vm.perspective) {
                Toggle("Edit Perspective Guide", isOn: $editGuide)
                Button("Reset Guide") { vm.guideLayout = GuideLayout() }
            }

            Menu("Filter Effect") {
                ForEach(SketchFilter.photo.filter { $0 != .none }) { f in effectButton(f) }
                Button("Reset to Original") { vm.applyFilter(.none) }.disabled(vm.activeEffects.isEmpty)
            }

            Menu("Painting Style") {
                ForEach(SketchFilter.painting) { f in effectButton(f) }
                Button("Reset to Original") { vm.applyFilter(.none) }.disabled(vm.activeEffects.isEmpty)
            }

            Menu("Distort & Blur") {
                ForEach(SketchFilter.distort) { f in
                    Button { vm.applyFilter(f) } label: { Text(f.title) }
                }
            }
        } label: {
            ActionRowLabel("Guides & Effects", "square.grid.3x3", trailing: "chevron.up.chevron.down")
        }
        .accessibilityLabel("Guides & Effects")
    }

    private func effectButton(_ effect: SketchFilter) -> some View {
        let selected = vm.activeEffects.contains(effect)
        return Button { vm.applyFilter(effect) } label: {
            if selected { Label(effect.title, systemImage: "checkmark") }
            else { Text(effect.title) }
        }
    }

    /// Auto / Portrait / Landscape orientation lock.
    @ViewBuilder
    private var orientationMenuContent: some View {
        Menu {
            Button { orientation.unlock() } label: {
                Label("Auto", systemImage: !orientation.isLocked ? "checkmark" : "rotate.right")
            }
            Button { orientation.lock(to: .portrait) } label: {
                Label("Portrait", systemImage: orientation.isPortraitLocked ? "checkmark" : "rectangle.portrait")
            }
            Button { orientation.lock(to: .landscape) } label: {
                Label("Landscape", systemImage: orientation.isLandscapeLocked ? "checkmark" : "rectangle")
            }
        } label: {
            ActionRowLabel("Orientation", "rectangle.landscape.rotate", trailing: "chevron.up.chevron.down")
        }
        .accessibilityLabel("Orientation")
    }

    // MARK: - Canvas

    private var canvasArea: some View {
        GeometryReader { geo in
            let cs = vm.document.canvasSize
            let fit = min(geo.size.width / cs.width, geo.size.height / cs.height)
            // On-screen (display) size of the canvas; drawing stays in `cs` space.
            let disp = CGSize(width: cs.width * fit, height: cs.height * fit)
            // Effective viewport: the PKCanvasView owns pinch-zoom/pan; every
            // other layer image mirrors its zoom + offset so all layers stay in
            // register (previously only the live ink zoomed, so strokes landed
            // "in the wrong place" relative to the other layers).
            let eff = canvasZoom > 0 ? canvasZoom : fit
            let off = canvasZoom > 0 ? canvasOffset : .zero
            let zf = fit > 0 ? eff / fit : 1
            ZStack {
                // Background + template (zoom-synced)
                Group {
                    Color(hex: vm.document.backgroundHex)
                    Image(uiImage: vm.templateImage(size: cs))
                        .resizable().frame(width: disp.width, height: disp.height)
                }
                .scaleEffect(zf, anchor: .topLeading)
                .offset(x: -off.x, y: -off.y)

                // Layers in order. ONE persistent PencilKit canvas hosts the
                // active layer's ink; all other layers are zoom-synced images.
                layerStack(cs: cs, disp: disp, zf: zf, off: off)

                // Symmetry + perspective/drawing guides (zoom-synced)
                Group {
                    SymmetryGuides(mode: vm.symmetry, size: disp)
                    PerspectiveGuides(guide: vm.perspective, size: disp, layout: vm.guideLayout)
                    if let step = vm.tutorialStep, vm.document.tutorial?.showsGuide != false {
                        Deferred { TutorialGuideView(step: step, size: disp) }
                    }
                }
                .scaleEffect(zf, anchor: .topLeading)
                .offset(x: -off.x, y: -off.y)
                .allowsHitTesting(false)

                // Fill tap catcher (only active in fill mode, sits on top).
                // Map the tap from display space back into canvas coordinates.
                if vm.toolMode == .fill {
                    Color.clear.contentShape(Rectangle())
                        .frame(width: disp.width, height: disp.height)
                        .overlay { Deferred { FillDragGuide(drag: fillDrag, colors: vm.fillGradientPreview) } }
                        .gesture(DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                // Gradient: dragging aims it (start → end).
                                let far = hypot(value.translation.width, value.translation.height) > 12
                                fillDrag = vm.fillStyle != .solid && far
                                    ? (value.startLocation, value.location) : nil
                            }
                            .onEnded { value in
                                let aimed = fillDrag != nil
                                fillDrag = nil
                                vm.performFill(at: canvasPoint(value.startLocation, eff: eff, off: off),
                                               dragTo: aimed ? canvasPoint(value.location, eff: eff, off: off) : nil)
                            })
                }

                // Shape mode: drag out a bounding rect, then adjust with handles.
                if vm.toolMode == .shape {
                    if vm.pendingShape == nil {
                        shapeDraftCatcher(disp: disp, eff: eff, off: off)
                    } else {
                        ShapeEditingOverlay(vm: vm, scale: fit, displaySize: disp)
                            .frame(width: disp.width, height: disp.height)
                    }
                }

                // Particle brushes (Stardust, stars, hearts, spray …): drag to
                // sprinkle, baked into the layer on release.
                if vm.isStampActive && !vm.eyedropperArmed && vm.movingTextLayerID == nil {
                    stampCatcher(disp: disp, eff: eff, off: off)
                }

                // Select tool: region selection + transform handles.
                if vm.toolMode == .lasso {
                    SelectionOverlay(vm: vm, eff: eff, off: off, disp: disp)
                }

                // Moving a text layer.
                if vm.movingTextLayerID != nil {
                    textMoveOverlay(cs: cs, disp: disp, eff: eff, off: off)
                }

                // The next touch samples the canvas when the eyedropper is armed.
                if vm.eyedropperArmed {
                    Color.clear.contentShape(Rectangle())
                        .frame(width: disp.width, height: disp.height)
                        .gesture(DragGesture(minimumDistance: 0)
                            .onChanged { v in
                                let p = canvasPoint(v.location, eff: eff, off: off)
                                if vm.eyedropper == nil { vm.eyedropperBegin(at: p) } else { vm.eyedropperMove(to: p) }
                            }
                            .onEnded { _ in vm.eyedropperEnd() })
                        .accessibilityIdentifier("eyedropperCatcher")
                }

                if editGuide {
                    GuideControls(guide: vm.perspective, layout: $vm.guideLayout,
                                  size: disp, zoom: zf, offset: off) { editGuide = false }
                }

                if let e = vm.eyedropper {
                    let pos = CGPoint(x: e.point.x * eff - off.x, y: e.point.y * eff - off.y)
                    EyedropperLoupe(state: e)
                        .position(x: pos.x, y: pos.y > 110 ? pos.y - 80 : pos.y + 80)
                        .allowsHitTesting(false)
                }
            }
            .frame(width: disp.width, height: disp.height)
            .modifier(BrushCursor(enabled: showBrushCursor && !vm.eyedropperArmed &&
                (vm.toolMode == .draw || vm.toolMode == .erase || vm.toolMode == .smudge),
                diameter: vm.screenDiameter(zoom: eff)))
            .clipped()
            .background(GeometryReader { g in
                Color.clear
                    .onAppear { canvasGlobalFrame = g.frame(in: .global) }
                    .onChange(of: g.frame(in: .global)) { _, f in canvasGlobalFrame = f }
            })
            .overlay(alignment: .top) {
                VStack(spacing: 8) {
                    if let t = vm.toast {
                        Text(t)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.onEmber)
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .background(Theme.primary.opacity(0.92), in: Capsule())
                            .shadow(color: .black.opacity(0.2), radius: 6, y: 2)
                            .accessibilityIdentifier("toast")
                            .transition(.opacity)
                    }
                }
                .padding(.top, 4)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .shadow(color: .black.opacity(0.12), radius: 12, y: 6)
            // Catch the dismissal before it can paint, erase or fill. Keep the
            // canvas mounted so closing the inspector preserves zoom and pan.
            // A shape draft already ignores taps and must still accept drags.
            .overlay {
                if isRegular && inspector == .brush {
                    BrushDismissSurface(onContact: dismissCanvasPanel)
                        .accessibilityHidden(true)
                } else if isRegular && (inspector != nil || showShortcuts || dialogOpen) && (vm.toolMode != .shape || dialogOpen) {
                    Color.clear.contentShape(Rectangle())
                        .onTapGesture { dismissCanvasPanel() }
                        .accessibilityHidden(true)
                }
            }
            .simultaneousGesture(TapGesture().onEnded {
                if vm.toolMode == .shape { dismissCanvasPanel() }
            })
            .overlay(alignment: .topTrailing) {
                if vm.document.tutorial != nil {
                    Deferred { TutorialCard(vm: vm) }.padding(8)
                }
            }
        }
        // Reserve equal space for the fixed ribbon and the right rail.
        .padding(.horizontal, isRegular ? CanvasWorkspace.gutter : 16)
        .padding(.vertical, isRegular ? 0 : 16)
    }

    /// All layers in order, split around the single persistent PencilKit
    /// canvas: layers below the active one (and the active layer's raster
    /// contents) render beneath it, layers above render on top. Keeping ONE
    /// canvas during layer switches preserves zoom. A new page gets a fresh
    /// coordinator so delayed PencilKit callbacks cannot overwrite another page.
    @ViewBuilder
    private func layerStack(cs: CGSize, disp: CGSize, zf: CGFloat, off: CGPoint) -> some View {
        // Group visibility / opacity folded in (same indices as layers).
        let layers = vm.document.resolvedLayers
        let active = vm.activeIndex
        let activeLayer = layers.indices.contains(active) ? layers[active] : nil

        let previewEffects = activeLayer?.hasEffects == true && !drawingInk && vm.selection == nil && !vm.smudgeHidesActive
        // Below the ink: earlier layers + the active layer's raster contents
        // (fills, filters, imported art).
        ForEach(Array(layers.enumerated()), id: \.element.id) { idx, layer in
            if layer.isVisible && idx <= active && (!vm.isolateActiveLayer || idx == active) {
                if idx == active {
                    if layer.isReference || previewEffects {
                        // A reference selected as the active layer still shows
                        // (the live canvas is hidden/locked for references).
                        zoomSyncedImage(vm.inactiveLayerImage(layer, size: cs),
                                        disp: disp, zf: zf, off: off)
                            .opacity(layer.opacity)
                            .mask { clipMask(for: idx, cs: cs, disp: disp, zf: zf, off: off) }
                            .blendMode(layer.blend.swiftUI)
                    } else if let image = layer.image, !vm.selectionHidesActiveImage, !vm.smudgeHidesActive {
                        zoomSyncedImage(image, disp: disp, zf: zf, off: off)
                            .offset(textOffset(layer))
                            .opacity(layer.opacity)
                            .mask { clipMask(for: idx, cs: cs, disp: disp, zf: zf, off: off) }
                            .blendMode(layer.blend.swiftUI)
                    }
                } else {
                    zoomSyncedImage(vm.inactiveLayerImage(layer, size: cs),
                                    disp: disp, zf: zf, off: off)
                        .offset(textOffset(layer))
                        .opacity(layer.opacity)
                        .mask { clipMask(for: idx, cs: cs, disp: disp, zf: zf, off: off) }
                        .blendMode(layer.blend.swiftUI)
                }
            }
        }

        let pageID = vm.document.pages[vm.currentPage].id
        CanvasView(drawing: Binding(get: { vm.canvasDrawing }, set: { ink in
                       guard vm.document.pages[vm.currentPage].id == pageID,
                             vm.document.layers.indices.contains(vm.activeIndex),
                             vm.document.layers[vm.activeIndex].id == activeLayer?.id else { return }
                       vm.activeDrawing = ink
                   }),
                   drawingActivity: { drawing in
                       if activeLayer?.hasEffects == true { drawingInk = drawing }
                   },
                   tool: vm.currentTool,
                   isRulerActive: vm.isRulerActive,
                   // Allow finger for lasso selection even when finger-drawing is off.
                   pencilOnly: vm.pencilOnly && vm.toolMode != .lasso,
                   symmetry: vm.symmetry,
                   canvasSize: cs,
                   isLocked: (activeLayer?.isLocked ?? true)
                       || !(activeLayer?.isVisible ?? false)
                       || (activeLayer?.isReference ?? false)
                       || vm.toolMode == .fill || vm.toolMode == .shape
                       || vm.toolMode == .lasso || vm.isStampActive
                       || vm.eyedropperArmed || vm.movingTextLayerID != nil,
                   handle: canvasHandle,
                   // Pull firmly past the bottom edge → next page (creates one
                   // past the last); past the top edge → previous page (creates
                   // one before the first) — same as the notepad app.
                   onPullNext: { vm.nextPageOrCreate() },
                   onPullPrevious: { vm.previousPageOrCreate() },
                   onTwoFingerTap: { performShortcut(PenFeelStore.current.twoFingerTap) },
                   onThreeFingerTap: { performShortcut(PenFeelStore.current.threeFingerTap) },
                   onFourFingerTap: { performShortcut(PenFeelStore.current.fourFingerTap) },
                   onFingerDoubleTap: { performShortcut(PenFeelStore.current.doubleTap) },
                   prepareFingerUndo: { vm.prepareFingerUndo() },
                   onPencilAction: { performShortcut(PenFeelStore.current.squeeze) },
                   onPencilDoubleTap: { performShortcut(PenFeelStore.current.pencilDoubleTap) },
                   onViewportChange: { zoom, offset in
                       guard vm.document.pages[vm.currentPage].id == pageID else { return }
                       canvasZoom = zoom
                       canvasOffset = offset
                   },
                   strokeProcessor: vm.strokeProcessor,
                   livePipeline: vm.livePipeline,
                   eyedropperEnabled: vm.pencilOnly && !vm.eyedropperArmed
                       && (vm.toolMode == .draw || vm.toolMode == .erase || vm.toolMode == .smudge),
                   onEyedropper: { state, point in
                       switch state {
                       case .began: vm.eyedropperBegin(at: point)
                       case .changed: vm.eyedropperMove(to: point)
                       case .ended: vm.eyedropperEnd()
                       default: vm.eyedropperEnd(commit: false)
                       }
                   },
                   smudge: vm.smudgeHooks,
                   // Brush eraser: the stroke previews the layers beneath it
                   // and is cut out of the layer on lift.
                   eraseBackdrop: vm.isBrushErasing ? { vm.eraseBackdrop() } : nil,
                   onEraseStrokes: vm.isBrushErasing ? { vm.eraseWithStrokes($0) } : nil)
            .frame(width: disp.width, height: disp.height)
            .id(pageID)
            .onChange(of: activeLayer?.id) { _, _ in drawingInk = false }
            .mask { Color.white.opacity(previewEffects ? 0 : 1) }
            .opacity((activeLayer?.isVisible ?? false) && !(activeLayer?.isReference ?? false)
                     ? (activeLayer?.opacity ?? 1) : 0)
            .mask { clipMask(for: active, cs: cs, disp: disp, zf: zf, off: off) }
            .blendMode(activeLayer?.blend.swiftUI ?? .normal)

        // Above the ink: later layers (including any tracing reference).
        ForEach(Array(layers.enumerated()), id: \.element.id) { idx, layer in
            if layer.isVisible && idx > active && !vm.isolateActiveLayer {
                zoomSyncedImage(vm.inactiveLayerImage(layer, size: cs),
                                disp: disp, zf: zf, off: off)
                    .offset(textOffset(layer))
                    .opacity(layer.opacity)
                    .mask { clipMask(for: idx, cs: cs, disp: disp, zf: zf, off: off) }
                    .blendMode(layer.blend.swiftUI)
            }
        }
    }

    /// Live drag offset for the text layer being moved.
    private func textOffset(_ layer: Layer) -> CGSize {
        layer.id == vm.movingTextLayerID ? textDrag : .zero
    }

    /// Move a text layer: drag anywhere to reposition (one undo step per
    /// drag), Done to finish.
    @ViewBuilder
    private func textMoveOverlay(cs: CGSize, disp: CGSize, eff: CGFloat, off: CGPoint) -> some View {
        if let id = vm.movingTextLayerID,
           let idx = vm.document.layers.firstIndex(where: { $0.id == id }),
           let info = vm.document.layers[idx].text {
            let block = TextRenderer.blockSize(info, canvasSize: cs)
            ZStack {
                Color.clear.contentShape(Rectangle())
                    .frame(width: disp.width, height: disp.height)
                    .gesture(DragGesture(minimumDistance: 1)
                        .onChanged { textDrag = $0.translation }
                        .onEnded { v in
                            var moved = info
                            moved.center = CGPoint(x: info.centerX + v.translation.width / eff,
                                                   y: info.centerY + v.translation.height / eff)
                            textDrag = .zero
                            vm.updateTextLayer(at: idx, moved)
                        })
                    .accessibilityIdentifier("textMoveArea")
                Rectangle()
                    .stroke(Theme.primary, style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                    .frame(width: block.width * eff + 16, height: block.height * eff + 12)
                    .position(x: info.centerX * eff - off.x + textDrag.width,
                              y: info.centerY * eff - off.y + textDrag.height)
                    .allowsHitTesting(false)
                Button {
                    vm.movingTextLayerID = nil
                } label: {
                    Label("Done", systemImage: "checkmark")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(.regularMaterial, in: Capsule())
                }
                .accessibilityLabel("Done moving text")
                .position(x: disp.width / 2, y: disp.height - 40)
            }
            .frame(width: disp.width, height: disp.height)
        }
    }

    /// Clipping mask for layer `idx`: the clip base's pixels, or a full
    /// rectangle when the layer isn't clipped.
    @ViewBuilder
    private func clipMask(for idx: Int, cs: CGSize, disp: CGSize, zf: CGFloat, off: CGPoint) -> some View {
        if let base = vm.clipBaseIndex(for: idx) {
            zoomSyncedImage(vm.inactiveLayerImage(vm.document.layers[base], size: cs),
                            disp: disp, zf: zf, off: off)
        } else {
            Rectangle()
        }
    }

    /// A non-active layer image, transformed to match the canvas viewport.
    private func zoomSyncedImage(_ image: UIImage, disp: CGSize, zf: CGFloat,
                                 off: CGPoint) -> some View {
        Image(uiImage: image)
            .resizable()
            .frame(width: disp.width, height: disp.height)
            .scaleEffect(zf, anchor: .topLeading)
            .offset(x: -off.x, y: -off.y)
            .allowsHitTesting(false)
    }

    /// Display-space point → canvas coordinates, honoring the live viewport.
    private func canvasPoint(_ p: CGPoint, eff: CGFloat, off: CGPoint) -> CGPoint {
        let s = max(eff, 0.0001)
        return CGPoint(x: (p.x + off.x) / s, y: (p.y + off.y) / s)
    }

    /// Catches the initial drag that lays out a new shape, drawing a live outline
    /// preview until the drag ends (at which point the handle overlay takes over).
    @ViewBuilder
    private func shapeDraftCatcher(disp: CGSize, eff: CGFloat, off: CGPoint) -> some View {
        ZStack {
            Color.clear.contentShape(Rectangle())
                .frame(width: disp.width, height: disp.height)
                .gesture(DragGesture(minimumDistance: 4)
                    .onChanged { value in
                        draftRect = canvasRect(value.startLocation, value.location, eff: eff, off: off)
                    }
                    .onEnded { value in
                        let rect = canvasRect(value.startLocation, value.location, eff: eff, off: off)
                        draftRect = nil
                        if rect.width > 4 || rect.height > 4 { vm.beginShape(rect: rect) }
                    })
            if let dr = draftRect {
                ShapeOutline(kind: vm.shapeKind)
                    .stroke(vm.color, style: StrokeStyle(lineWidth: max(1, vm.shapeStrokeWidth * eff),
                                                         lineCap: .round, lineJoin: .round))
                    .frame(width: dr.width * eff, height: dr.height * eff)
                    .position(x: dr.midX * eff - off.x, y: dr.midY * eff - off.y)
                    .allowsHitTesting(false)
            }
        }
    }

    /// Sprinkles particles along the drag with a live preview; they are baked
    /// into the layer as strokes when the finger lifts (one undo step).
    @ViewBuilder
    private func stampCatcher(disp: CGSize, eff: CGFloat, off: CGPoint) -> some View {
        ZStack {
            Color.clear.contentShape(Rectangle())
                .frame(width: disp.width, height: disp.height)
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        vm.sprinkle(at: canvasPoint(value.location, eff: eff, off: off),
                                    displayScale: max(eff, 0.0001))
                    }
                    .onEnded { _ in vm.endSprinkle() })
            Canvas { ctx, _ in
                let drawParticles = { (c: inout GraphicsContext) in
                    for particle in vm.particles {
                        if let image = particle.preview {
                            let r = particle.previewRect
                            c.draw(Image(uiImage: image),
                                   in: CGRect(x: r.minX * eff, y: r.minY * eff,
                                              width: r.width * eff, height: r.height * eff))
                        } else {
                            StampEngine.draw(particle, in: &c, scale: eff)
                        }
                    }
                }
                if let backdrop = vm.stampEraseBackdrop {
                    // Particle eraser: the layers beneath show through the
                    // particles (they are cut out of the layer on release).
                    let cs = vm.document.canvasSize
                    ctx.drawLayer { layer in
                        var l = layer
                        drawParticles(&l)
                        l.blendMode = .sourceIn
                        l.draw(Image(uiImage: backdrop),
                               in: CGRect(x: 0, y: 0, width: cs.width * eff, height: cs.height * eff))
                    }
                } else {
                    drawParticles(&ctx)
                }
            }
            .frame(width: disp.width, height: disp.height)
            .offset(x: -off.x, y: -off.y)
            .allowsHitTesting(false)
        }
    }

    private func canvasRect(_ a: CGPoint, _ b: CGPoint, eff: CGFloat, off: CGPoint) -> CGRect {
        let pa = canvasPoint(a, eff: eff, off: off)
        let pb = canvasPoint(b, eff: eff, off: off)
        return CGRect(x: min(pa.x, pb.x), y: min(pa.y, pb.y),
                      width: abs(pa.x - pb.x), height: abs(pa.y - pb.y))
    }
}

/// Identifiable wrapper so we can present AR via `fullScreenCover(item:)`.
/// Builds its content in its own body evaluation instead of inline in the
/// parent's. EditorView's computed sub-views otherwise nest into one deep
/// chain of very large stack frames (Debug builds): on a device's 1 MB main
/// thread stack that overflowed when the editor opened (1.9 build 24), while
/// the simulator's larger stack hid it. Wrap heavy sub-trees in this.
struct Deferred<Content: View>: View {
    let content: () -> Content
    init(@ViewBuilder _ content: @escaping () -> Content) { self.content = content }
    var body: some View { content() }
}

/// Close the floating library on contact, even if the Pencil moves before
/// lift. This view owns the dismissing touch so PencilKit never draws it.
private struct BrushDismissSurface: UIViewRepresentable {
    let onContact: () -> Void

    final class Surface: UIView {
        var onContact: (() -> Void)?

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            onContact?()
        }
    }

    func makeUIView(context: Context) -> Surface {
        let surface = Surface()
        surface.backgroundColor = .clear
        return surface
    }

    func updateUIView(_ surface: Surface, context: Context) {
        surface.onContact = onContact
    }
}

struct ARImageBox: Identifiable {
    let id = UUID()
    let image: UIImage
}

/// Dashed center lines indicating active symmetry axes.
struct SymmetryGuides: View {
    let mode: SymmetryMode
    let size: CGSize

    var body: some View {
        Canvas { ctx, _ in
            var path = Path()
            if mode.sectors > 0 {
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let radius = hypot(center.x, center.y)
                for i in 0..<mode.sectors {
                    let angle = 2 * CGFloat.pi * CGFloat(i) / CGFloat(mode.sectors)
                    path.move(to: center)
                    path.addLine(to: CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle)))
                }
            }
            if mode == .vertical || mode == .quad {
                path.move(to: CGPoint(x: size.width / 2, y: 0))
                path.addLine(to: CGPoint(x: size.width / 2, y: size.height))
            }
            if mode == .horizontal || mode == .quad {
                path.move(to: CGPoint(x: 0, y: size.height / 2))
                path.addLine(to: CGPoint(x: size.width, y: size.height / 2))
            }
            ctx.stroke(path, with: .color(Theme.secondary.opacity(0.7)),
                       style: StrokeStyle(lineWidth: 2, dash: [12, 10]))
        }
        .frame(width: size.width, height: size.height)
    }
}

/// Procreate-style vertical slider for the left sidebar (drag up = more).
/// While dragging, a bubble beside it previews the result (dab size or ink
/// opacity) with the exact value.
struct VerticalSlider<Preview: View>: View {
    @Binding var value: Double
    var range: ClosedRange<Double>
    var label: String
    var valueText: String
    @ViewBuilder var preview: () -> Preview
    @State private var dragging = false

    var body: some View {
        GeometryReader { geo in
            let h = geo.size.height
            let t = (value - range.lowerBound) / (range.upperBound - range.lowerBound)
            ZStack(alignment: .bottom) {
                Capsule().fill(Theme.ink.opacity(0.1)).frame(width: 8)
                Capsule().fill(Theme.primary.opacity(0.8))
                    .frame(width: 8, height: max(8, h * t))
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color.white)
                    .frame(width: 26, height: 16)
                    .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                    .offset(y: -(h - 16) * t)
            }
            .frame(width: 44, height: h)
            .overlay(alignment: .bottomLeading) {
                if dragging {
                    HStack(spacing: 8) {
                        preview()
                            .frame(width: 56, height: 56)
                        Text(valueText)
                            .font(.headline.monospacedDigit())
                            .foregroundStyle(Theme.ink)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
                    .fixedSize()
                    .offset(x: 58, y: -(h - 16) * t + 20)
                    .allowsHitTesting(false)
                    .transition(.opacity)
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { g in
                    if !dragging { withAnimation(.easeOut(duration: 0.12)) { dragging = true } }
                    let f = 1 - min(max(g.location.y / h, 0), 1)
                    value = range.lowerBound + f * (range.upperBound - range.lowerBound)
                }
                .onEnded { _ in withAnimation(.easeIn(duration: 0.2)) { dragging = false } })
        }
        .frame(width: 44)
        .zIndex(dragging ? 1 : 0)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue(valueText)
        .accessibilityAdjustableAction { dir in
            let step = (range.upperBound - range.lowerBound) / 20
            value = min(range.upperBound, max(range.lowerBound, value + (dir == .increment ? step : -step)))
        }
    }
}

extension LayerBlendMode {
    var swiftUI: BlendMode {
        switch self {
        case .normal: return .normal
        case .multiply: return .multiply
        case .darken: return .darken
        case .colorBurn: return .colorBurn
        case .screen: return .screen
        case .lighten: return .lighten
        case .colorDodge: return .colorDodge
        case .add: return .plusLighter
        case .overlay: return .overlay
        case .softLight: return .softLight
        case .hardLight: return .hardLight
        case .difference: return .difference
        case .exclusion: return .exclusion
        case .hue: return .hue
        case .saturation: return .saturation
        case .color: return .color
        case .luminosity: return .luminosity
        }
    }
}

/// Eyedropper loupe: a ring in the sampled colour (outer half) over the
/// previous colour (inner disc), drawn above the finger.
struct EyedropperLoupe: View {
    let state: EyedropperState
    var body: some View {
        ZStack {
            Circle().stroke(Color(uiColor: state.color), lineWidth: 18)
                .frame(width: 92, height: 92)
            Circle().stroke(.white, lineWidth: 2).frame(width: 112, height: 112)
            Circle().stroke(.black.opacity(0.25), lineWidth: 1).frame(width: 114, height: 114)
            Circle().stroke(.white, lineWidth: 2).frame(width: 74, height: 74)
            Circle().fill(Color(uiColor: state.previous)).frame(width: 30, height: 30)
                .overlay(Circle().stroke(.white, lineWidth: 2))
        }
        .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
        .accessibilityElement()
        .accessibilityLabel("Eyedropper")
        .accessibilityValue(state.color.hexString)
        .accessibilityIdentifier("eyedropperLoupe")
    }
}

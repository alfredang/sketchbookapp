import SwiftUI

/// Select tool overlay: drag out a Freehand / Rectangle / Ellipse region to
/// select strokes on the active layer, then move (drag inside), scale
/// (corner handles: Freeform, Uniform or Distort) and rotate (top handle).
/// Geometry lives in canvas coordinates on the view model; this view maps it
/// through the live viewport (`eff` zoom, `off` scroll offset).
struct SelectionOverlay: View {
    @ObservedObject var vm: EditorViewModel
    let eff: CGFloat
    let off: CGPoint
    let disp: CGSize

    private enum Drag { case region, move }
    @State private var drag: Drag?
    @State private var region: [CGPoint] = []
    @State private var start: SelectionSession?
    @AppStorage("editor.transformSnap") private var snapping = false
    @State private var guides: TransformSnap?
    @State private var rotateStartAngle: CGFloat = 0

    private let handleSize: CGFloat = 24
    private static let space = "selectionOverlay"

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
                .contentShape(Rectangle())
                .frame(width: disp.width, height: disp.height)
                .gesture(mainGesture)

            if let s = vm.selection {
                let q = s.corners.map(toDisplay)
                let imgSize = CGSize(width: s.bounds.width * eff, height: s.bounds.height * eff)
                Image(uiImage: s.preview)
                    .resizable()
                    .frame(width: imgSize.width, height: imgSize.height)
                    .projectionEffect(ProjectionTransform(
                        Homography.rect(CGRect(origin: .zero, size: imgSize), to: q).transform3D))
                    .allowsHitTesting(false)
                quadPath(q)
                    .stroke(Theme.primary, style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                    .allowsHitTesting(false)
                ForEach(0..<4, id: \.self) { i in
                    handle(filled: vm.transformMode == .distort || s.quad != nil)
                        .position(q[i])
                        .gesture(cornerGesture(i))
                        .accessibilityElement()
                        .accessibilityLabel("Transform handle \(i + 1)")
                }
                if vm.transformMode != .distort && s.quad == nil {
                    rotateHandle(q)
                }
            }

            if let guides {
                Path { path in
                    if let x = guides.vertical {
                        let dx = x * eff - off.x
                        path.move(to: CGPoint(x: dx, y: 0))
                        path.addLine(to: CGPoint(x: dx, y: disp.height))
                    }
                    if let y = guides.horizontal {
                        let dy = y * eff - off.y
                        path.move(to: CGPoint(x: 0, y: dy))
                        path.addLine(to: CGPoint(x: disp.width, y: dy))
                    }
                }
                .stroke(Color.orange, lineWidth: 2)
                .allowsHitTesting(false)
            }

            if !region.isEmpty {
                regionPreview
                    .stroke(Theme.primary, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    .allowsHitTesting(false)
            }
        }
        .frame(width: disp.width, height: disp.height, alignment: .topLeading)
        .coordinateSpace(name: Self.space)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("selectionOverlay")
    }

    // MARK: - Coordinates

    private func toDisplay(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * eff - off.x, y: p.y * eff - off.y) }
    private func toCanvas(_ p: CGPoint) -> CGPoint {
        let s = max(eff, 0.0001)
        return CGPoint(x: (p.x + off.x) / s, y: (p.y + off.y) / s)
    }

    private func quadPath(_ q: [CGPoint]) -> Path {
        var p = Path()
        p.addLines(q)
        p.closeSubpath()
        return p
    }

    private var regionPreview: Path {
        let pts = region.map(toDisplay)
        var p = Path()
        guard let a = pts.first, let b = pts.last else { return p }
        switch vm.selectionShape {
        case .freehand:
            p.addLines(pts)
            p.closeSubpath()
        case .rectangle:
            p.addRect(CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y)))
        case .ellipse:
            p.addEllipse(in: CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y)))
        }
        return p
    }

    private func handle(filled: Bool) -> some View {
        Circle()
            .fill(filled ? Theme.primary : .white)
            .overlay(Circle().stroke(Theme.primary, lineWidth: 2))
            .frame(width: handleSize, height: handleSize)
            .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
            .frame(width: 44, height: 44)
            .contentShape(Circle())
    }

    private func rotateHandle(_ q: [CGPoint]) -> some View {
        let topMid = CGPoint(x: (q[0].x + q[1].x) / 2, y: (q[0].y + q[1].y) / 2)
        let center = CGPoint(x: q.map(\.x).reduce(0, +) / 4, y: q.map(\.y).reduce(0, +) / 4)
        let dx = topMid.x - center.x, dy = topMid.y - center.y
        let len = max(hypot(dx, dy), 0.001)
        let p = CGPoint(x: topMid.x + dx / len * 34, y: topMid.y + dy / len * 34)
        return Image(systemName: "arrow.clockwise")
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(Theme.onEmber)
            .frame(width: handleSize, height: handleSize)
            .background(Theme.primary, in: Circle())
            .frame(width: 44, height: 44)
            .contentShape(Circle())
            .position(p)
            .gesture(rotateGesture)
            .accessibilityLabel("Rotate handle")
    }

    // MARK: - Gestures

    /// Drag inside the selection moves it; anywhere else applies the current
    /// transform and starts a new region (a tap just deselects).
    private var mainGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
            .onChanged { v in
                if drag == nil {
                    let p = toCanvas(v.startLocation)
                    if let s = vm.selection, contains(s.corners, p) {
                        drag = .move
                        start = s
                    } else {
                        vm.commitSelection()
                        drag = .region
                        region = [p]
                    }
                }
                let p = toCanvas(v.location)
                switch drag {
                case .move:
                    guard let s0 = start else { return }
                    let movement = CGVector(dx: v.translation.width / eff, dy: v.translation.height / eff)
                    let snap = snapping ? TransformSnap(corners: s0.corners, drag: movement,
                                                       canvas: vm.document.canvasSize, zoom: eff) : nil
                    guides = snap
                    let d = snap?.delta ?? movement
                    if let q = s0.quad {
                        vm.selection?.quad = q.map { CGPoint(x: $0.x + d.dx, y: $0.y + d.dy) }
                    } else {
                        vm.selection?.translation = CGVector(dx: s0.translation.dx + d.dx,
                                                             dy: s0.translation.dy + d.dy)
                    }
                case .region:
                    if vm.selectionShape == .freehand {
                        if let last = region.last, hypot(p.x - last.x, p.y - last.y) > 2 { region.append(p) }
                    } else {
                        region = [region[0], p]
                    }
                case nil: break
                }
            }
            .onEnded { v in
                if drag == .region {
                    let moved = hypot(v.translation.width, v.translation.height)
                    if moved > 8 { vm.selectRegion(points: region) }
                }
                drag = nil
                guides = nil
                region = []
                start = nil
            }
    }

    private func cornerGesture(_ i: Int) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
            .onChanged { v in
                let s0 = start ?? vm.selection
                start = s0
                guard let s0 else { return }
                let p = toCanvas(v.location)
                if vm.transformMode == .distort || s0.quad != nil {
                    var q = s0.corners
                    q[i] = p
                    vm.selection?.quad = q
                    return
                }
                resize(from: s0, corner: i, to: p, uniform: vm.transformMode == .uniform)
            }
            .onEnded { _ in start = nil }
    }

    /// Scale about the opposite corner, in the selection's rotated frame.
    private func resize(from s0: SelectionSession, corner i: Int, to p: CGPoint, uniform: Bool) {
        let signs: [(CGFloat, CGFloat)] = [(-1, -1), (1, -1), (1, 1), (-1, 1)]
        let (gx, gy) = signs[i]
        let corners = s0.corners
        let o = corners[(i + 2) % 4]
        let c = corners[i]
        let w = s0.bounds.width, h = s0.bounds.height
        let a = s0.rotation
        let u = CGVector(dx: cos(a), dy: sin(a)), vv = CGVector(dx: -sin(a), dy: cos(a))
        var sx: CGFloat, sy: CGFloat
        if uniform {
            let diag = CGVector(dx: c.x - o.x, dy: c.y - o.y)
            let len2 = max(diag.dx * diag.dx + diag.dy * diag.dy, 0.0001)
            let k = ((p.x - o.x) * diag.dx + (p.y - o.y) * diag.dy) / len2
            sx = s0.scaleX * k
            sy = s0.scaleY * k
        } else {
            let d = CGVector(dx: p.x - o.x, dy: p.y - o.y)
            sx = (d.dx * u.dx + d.dy * u.dy) / (gx * max(w, 0.001))
            sy = (d.dx * vv.dx + d.dy * vv.dy) / (gy * max(h, 0.001))
        }
        if abs(sx) < 0.03 { sx = sx < 0 ? -0.03 : 0.03 }
        if abs(sy) < 0.03 { sy = sy < 0 ? -0.03 : 0.03 }
        // Corner = centre + R·(g·w/2·sx, g·h/2·sy); the opposite corner stays at o.
        let lx = gx * w / 2 * sx, ly = gy * h / 2 * sy
        let center = CGPoint(x: o.x + lx * u.dx + ly * vv.dx, y: o.y + lx * u.dy + ly * vv.dy)
        vm.selection?.scaleX = sx
        vm.selection?.scaleY = sy
        vm.selection?.translation = CGVector(dx: center.x - s0.center0.x, dy: center.y - s0.center0.y)
    }

    private var rotateGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
            .onChanged { v in
                guard let current = vm.selection else { return }
                let c = toDisplay(current.center)
                let angle = atan2(v.location.y - c.y, v.location.x - c.x)
                if start == nil {
                    start = current
                    rotateStartAngle = angle
                }
                guard let s0 = start else { return }
                vm.selection?.rotation = s0.rotation + (angle - rotateStartAngle)
            }
            .onEnded { _ in start = nil }
    }

    private func contains(_ quad: [CGPoint], _ p: CGPoint) -> Bool {
        let path = CGMutablePath()
        path.addLines(between: quad)
        path.closeSubpath()
        return path.contains(p)
    }
}

/// Options for the Select tool: region shape, Invert, and (with a selection)
/// transform mode, Flip, Rotate 45°, Duplicate, Delete, Done. A scrolling bar on
/// iPhone; with `onClose` (iPad) a dialog that sits beside the right panel.
struct SelectionBar: View {
    @State private var showWarp = false
    @AppStorage("editor.transformSnap") private var snapping = false
    @State private var deletion: DeletionPrompt?
    @ObservedObject var vm: EditorViewModel
    var onClose: (() -> Void)?

    private var isDialog: Bool { onClose != nil }

    var body: some View {
        Group {
            if let onClose { dialog(onClose) } else { bar }
        }
        .confirmDeletion($deletion)
        .sheet(isPresented: $showWarp) {
            if let selected = vm.selection {
                MeshWarpSheet(image: selected.preview) { grid in vm.applyWarp(grid) }
            }
        }
    }

    private var bar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                regionButtons
                if vm.selection != nil {
                    Divider().frame(height: 22)
                    transformButtons
                }
                status.padding(.horizontal, 6)
            }
            .padding(.horizontal, 10).padding(.vertical, 4)
        }
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().stroke(Theme.ink.opacity(0.08), lineWidth: 1))
        .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 8)
        .padding(.top, 10)
    }

    private func dialog(_ close: @escaping () -> Void) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 2)
        return VStack(spacing: 8) {
            DialogHeader(title: "Select", close: close)
            ActionGroup(inset: 6) {
                LazyVGrid(columns: columns, spacing: 4) { regionButtons }.padding(.vertical, 6)
            }
            status
            if vm.selection != nil {
                ActionGroup(inset: 6) {
                    LazyVGrid(columns: columns, spacing: 4) { transformButtons }.padding(.vertical, 6)
                }
            }
        }
        .dialogText()
        .padding(.horizontal, 10).padding(.top, 8).padding(.bottom, 10)
        .frame(width: DialogMetrics.compactWidth)
        .dialogCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("selectionPanel")
    }

    @ViewBuilder private var regionButtons: some View {
        ForEach(SelectionShape.allCases) { shape in
            barButton(shape.systemImage, "\(shape.title) selection", shape.title,
                      selected: vm.selectionShape == shape) { vm.selectionShape = shape }
        }
        barButton("circle.lefthalf.striped.horizontal.inverse", "Invert selection", "Invert") { vm.invertSelection() }
    }

    @ViewBuilder private var transformButtons: some View {
        if let s = vm.selection {
            barButton("square.grid.3x3", "Mesh Warp", "Warp") {
                if let issue = vm.warpUnavailable(s) { vm.showToast(issue) }
                else { showWarp = true }
            }
            barButton("scope", "Snap to canvas centre and edges", "Snap", selected: snapping) { snapping.toggle() }
            ForEach(TransformMode.allCases) { mode in
                barButton(mode.systemImage, mode.title, mode.title, selected: vm.transformMode == mode) {
                    vm.transformMode = mode
                }
            }
            barButton("arrow.left.and.right.righttriangle.left.righttriangle.right",
                      "Flip selection horizontally", "Flip H") { vm.flipSelection(horizontal: true) }
            barButton("arrow.up.and.down.righttriangle.up.righttriangle.down",
                      "Flip selection vertically", "Flip V") { vm.flipSelection(horizontal: false) }
            barButton("rotate.right", "Rotate 45 degrees", "Rotate") { vm.rotateSelection(by: .pi / 4) }
            if !s.includesImage {
                barButton("plus.square.on.square", "Duplicate selection", "Duplicate") { vm.duplicateSelection() }
            }
            barButton("trash", "Delete selection", "Delete") {
                deletion = DeletionPrompt("Delete selection?", message: "The selected artwork will be removed.") {
                    vm.deleteSelection()
                }
            }
            barButton("checkmark", "Apply transform", "Apply", tint: Theme.primary) { vm.commitSelection() }
        }
    }

    private var status: some View {
        let text = vm.selection.map { $0.includesImage ? "Layer" : "\($0.indices.count) selected" } ?? "Drag to select"
        return Text(text)
            .font(.caption.weight(vm.selection == nil ? .regular : .semibold))
            .foregroundStyle(Theme.mutedInk)
            .accessibilityIdentifier("selectionStatus")
    }

    private func barButton(_ icon: String, _ label: String, _ caption: String, selected: Bool = false,
                           tint: Color = Theme.ink, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            if isDialog {
                DialogTile(title: caption, symbol: icon, selected: selected, tint: tint, height: 52)
            } else {
                Image(systemName: icon)
                    .font(.body)
                    .foregroundStyle(selected ? Theme.onEmber : tint)
                    .frame(width: 40, height: 40)
                    .background(selected ? Theme.primary : .clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .contentShape(Rectangle())
            }
        }
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

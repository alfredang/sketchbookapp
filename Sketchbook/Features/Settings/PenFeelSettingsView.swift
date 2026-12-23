import SwiftUI

/// Pressure and Smoothing (after Procreate's Actions → Prefs → Pressure and
/// Smoothing): the Apple Pencil pressure curve, Stabilization, Motion
/// Filtering (+ Expression), Pressure Smoothing and the touch undo gestures.
/// Changes apply to the next stroke.
struct PenFeelSettingsView: View {
    @State private var feel = PenFeelStore.current

    private func gesturePicker(_ name: String, _ value: Binding<PencilTapAction>) -> some View {
        Picker(name, selection: value) {
            ForEach(PencilTapAction.allCases) { Text($0.title).tag($0) }
        }
    }

    var body: some View {
        Form {
            Section {
                PressureCurveEditor(points: $feel.curve)
                    .frame(height: 260)
                    .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
                Button("Reset Curve") { feel.curve = PenFeel.linear }
                    .disabled(feel.isLinear)
            } header: {
                Text("Pressure Curve")
            } footer: {
                Text("Drag the curve to change how Apple Pencil pressure maps to the brush. Tap the curve to add a point (up to \(PenFeel.maxHandles)), tap a point to remove it. Raise the curve for a lighter touch, lower it for a heavier one. Applies to effect brushes such as glow, strands and sparkle trails; plain brushes use Apple Pencil's own pressure and tilt.")
            }

            Section {
                slider("Stabilization", value: $feel.stabilization,
                       help: "Smooths the line more the faster you draw.")
                slider("Motion Filtering", value: $feel.motionFiltering,
                       help: "Removes the extremes of shakes and wobbles.")
                slider("Motion Filtering Expression", value: $feel.motionExpression,
                       help: "Adds some of the filtered character back.")
                    .disabled(feel.motionFiltering <= 0.001)
                slider("Pressure Smoothing", value: $feel.pressureSmoothing,
                       help: "Evens out sudden pressure changes.")
            } header: {
                Text("Smoothing")
            } footer: {
                Text("Applies to effect brushes on top of their own StreamLine. Plain brushes draw directly with Apple Pencil and keep every stroke exactly as you draw it.")
            }

            Section {
                Toggle("Finger shortcuts", isOn: $feel.touchUndoGestures)
                if feel.touchUndoGestures {
                    gesturePicker("One-finger double-tap", $feel.doubleTap)
                    gesturePicker("Two-finger tap", $feel.twoFingerTap)
                    gesturePicker("Three-finger tap", $feel.threeFingerTap)
                    gesturePicker("Four-finger tap", $feel.fourFingerTap)
                }
                gesturePicker("Apple Pencil squeeze", $feel.squeeze)
                Picker("Apple Pencil double-tap", selection: $feel.pencilDoubleTap) {
                    ForEach(PencilTapAction.allCases) { Text($0.title).tag($0) }
                }
                .accessibilityIdentifier("pencilDoubleTap")
            } header: {
                Text("Gestures")
            } footer: {
                Text("Double-tap the canvas with one finger to undo, even with Finger Drawing on. Other double-tap actions need Finger Drawing off. Pencil shortcuts require a supported Apple Pencil.")
            }

            Section {
                Button("Reset All", role: .destructive) { feel = PenFeel() }
                    .disabled(feel == PenFeel())
            }
        }
        .navigationTitle("Pressure and Smoothing")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: feel) { _, new in PenFeelStore.current = new }
    }

    private func slider(_ title: String, value: Binding<Double>, help: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text("\(Int((value.wrappedValue * 100).rounded()))%")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Slider(value: value, in: 0...1)
                .accessibilityLabel(title)
            Text(help).font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}

/// The pressure curve: x = Pencil pressure, y = brush pressure. Drag a point
/// to move it, tap the curve to add one, tap a point to remove it.
struct PressureCurveEditor: View {
    @Binding var points: [CGPoint]
    @State private var dragIndex: Int?
    @State private var moved = false
    /// The point being dragged was just added by touching the curve.
    @State private var added = false

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let feel = PenFeel(curve: points)
            ZStack {
                RoundedRectangle(cornerRadius: 10).fill(Color(.secondarySystemBackground))
                grid(size)
                Path { p in
                    for i in 0...80 {
                        let x = CGFloat(i) / 80
                        let pt = toView(CGPoint(x: x, y: feel.evaluate(x)), size)
                        i == 0 ? p.move(to: pt) : p.addLine(to: pt)
                    }
                }
                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                ForEach(Array(PenFeel.normalised(points).enumerated()), id: \.offset) { i, pt in
                    Circle()
                        .fill(dragIndex == i ? Color.accentColor : Color(.systemBackground))
                        .overlay(Circle().stroke(Color.accentColor, lineWidth: 2.5))
                        .frame(width: 22, height: 22)
                        .position(toView(pt, size))
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                drag(g, size: size)
            }.onEnded { g in
                end(g, size: size)
            })
        }
        .accessibilityElement()
        .accessibilityIdentifier("pressureCurve")
        .accessibilityLabel("Pressure curve")
        .accessibilityValue(PenFeel(curve: points).isLinear ? "Linear" : "Custom, \(points.count) points")
    }

    private let inset: CGFloat = 14

    private func toView(_ p: CGPoint, _ s: CGSize) -> CGPoint {
        CGPoint(x: inset + p.x * (s.width - 2 * inset), y: s.height - inset - p.y * (s.height - 2 * inset))
    }

    private func toCurve(_ v: CGPoint, _ s: CGSize) -> CGPoint {
        CGPoint(x: min(max((v.x - inset) / (s.width - 2 * inset), 0), 1),
                y: min(max((s.height - inset - v.y) / (s.height - 2 * inset), 0), 1))
    }

    private func grid(_ s: CGSize) -> some View {
        Path { p in
            for i in 0...4 {
                let f = CGFloat(i) / 4
                p.move(to: toView(CGPoint(x: f, y: 0), s)); p.addLine(to: toView(CGPoint(x: f, y: 1), s))
                p.move(to: toView(CGPoint(x: 0, y: f), s)); p.addLine(to: toView(CGPoint(x: 1, y: f), s))
            }
        }
        .stroke(Color.secondary.opacity(0.25), lineWidth: 1)
    }

    private func drag(_ g: DragGesture.Value, size: CGSize) {
        var pts = PenFeel.normalised(points)
        if dragIndex == nil {
            let near = pts.indices.min { a, b in
                dist(toView(pts[a], size), g.startLocation) < dist(toView(pts[b], size), g.startLocation)
            }
            moved = false
            added = false
            if let near, dist(toView(pts[near], size), g.startLocation) < 26 {
                dragIndex = near
            } else {
                // Touching the curve elsewhere adds a point there to drag.
                let x = toCurve(g.startLocation, size).x
                guard pts.count < PenFeel.maxHandles, x > 0.03, x < 0.97,
                      !pts.contains(where: { abs($0.x - x) < 0.04 }) else { return }
                pts.append(CGPoint(x: x, y: PenFeel(curve: pts).evaluate(x)))
                pts = PenFeel.normalised(pts)
                points = pts
                dragIndex = pts.firstIndex { abs($0.x - x) < 0.0001 }
                added = true
            }
        }
        guard let i = dragIndex else { return }
        if dist(g.location, g.startLocation) > 4 { moved = true }
        guard moved else { return }
        var c = toCurve(g.location, size)
        if i == 0 { c.x = 0 } else if i == pts.count - 1 { c.x = 1 } else {
            c.x = min(max(c.x, pts[i - 1].x + 0.02), pts[i + 1].x - 0.02)
        }
        pts[i] = c
        points = pts
    }

    private func end(_ g: DragGesture.Value, size: CGSize) {
        defer { dragIndex = nil; moved = false; added = false }
        var pts = PenFeel.normalised(points)
        // A tap on an existing inner point removes it.
        if let i = dragIndex, !moved, !added, i > 0, i < pts.count - 1 {
            pts.remove(at: i)
            points = pts
        }
    }

    private func dist(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }
}

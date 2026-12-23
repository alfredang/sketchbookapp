import SwiftUI
import PencilKit

/// Holds a weak reference to the live PKCanvasView so the toolbar can drive
/// PencilKit's undo/redo.
final class CanvasHandle: ObservableObject {
    weak var canvas: PKCanvasView?
    func undo() { canvas?.undoManager?.undo() }
    func redo() { canvas?.undoManager?.redo() }
    var canUndo: Bool { canvas?.undoManager?.canUndo ?? false }
    var canRedo: Bool { canvas?.undoManager?.canRedo ?? false }
    /// Reset pinch-zoom back to the fit-to-screen scale.
    func resetZoom() {
        guard let canvas else { return }
        canvas.setZoomScale(canvas.minimumZoomScale / CanvasView.thumbnailScale, animated: true)
    }
}

/// `PKCanvasView` that reports layout passes, so zoom can re-fit when the
/// on-screen area changes AFTER `updateUIView` ran (side panel / pages sidebar
/// expand-collapse, rotation) — SwiftUI applies the new frame in a later
/// layout pass, which `updateUIView` alone never sees.
final class FittingCanvasView: PKCanvasView {
    var onLayout: (() -> Void)?
    override func layoutSubviews() {
        super.layoutSubviews()
        onLayout?()
    }
}

/// SwiftUI wrapper around `PKCanvasView` for the active layer.
///
/// - Apple Pencil + palm rejection are handled by PencilKit; `pencilOnly`
///   switches the drawing policy so a resting palm (or any finger) is ignored.
/// - Live symmetry mirroring is applied on stroke commit via the coordinator.
/// - The canvas is the ONE zoomable scroll view; its live zoom/offset is
///   reported up via `onViewportChange` so the surrounding SwiftUI layer
///   images can be transformed to match (otherwise only the active layer's
///   ink zooms and strokes appear "in the wrong place" next to other layers).
struct CanvasView: UIViewRepresentable {
    static let thumbnailScale: CGFloat = 0.25
    @Binding var drawing: PKDrawing
    var canvasID = "drawingCanvas"
    var drawingActivity: (Bool) -> Void = { _ in }
    var tool: PKTool
    var isRulerActive: Bool
    var pencilOnly: Bool
    var symmetry: SymmetryMode
    var canvasSize: CGSize
    var isLocked: Bool
    var handle: CanvasHandle?
    /// GoodNotes-style page pull: dragging firmly past the bottom edge (and
    /// releasing) flips to the next page / creates one; past the top edge goes
    /// to the previous page. Only fires at the fit (unzoomed) scale.
    var onPullNext: (() -> Void)?
    var onPullPrevious: (() -> Void)?
    /// Procreate-style quick gestures: two-finger tap = undo, three-finger
    /// tap = redo.
    var onTwoFingerTap: (() -> Void)?
    var onThreeFingerTap: (() -> Void)?
    var onFourFingerTap: (() -> Void)?
    var onFingerDoubleTap: (() -> Void)?
    var prepareFingerUndo: (() -> (() -> Void))?
    /// Apple Pencil double-tap (2nd gen) / squeeze (Pencil Pro) — used to
    /// toggle between the current tool and the eraser.
    var onPencilAction: (() -> Void)?
    /// Apple Pencil double-tap; falls back to `onPencilAction` when nil.
    var onPencilDoubleTap: (() -> Void)?
    /// Reports the live zoom scale + content offset so sibling layers render
    /// in register with the canvas content.
    var onViewportChange: ((CGFloat, CGPoint) -> Void)?
    /// Finished-stroke pipeline (smoothing, Shape Snap, brush effects …),
    /// applied to the strokes a tool-up just finished, with the tool-up time
    /// (Shape Snap measures the end-of-stroke hold from it). Never applied to
    /// undo/lasso changes.
    var strokeProcessor: (([PKStroke], Date) -> [PKStroke]?)?
    /// Live stroke rendering: the same pipeline run on the raw touch samples
    /// every frame, so the stroke never changes on lift (see LiveStroke.swift).
    /// nil = PencilKit's own live ink and `strokeProcessor` on lift.
    var livePipeline: LiveStrokePipeline?
    /// Finger touch-and-hold eyedropper (only when fingers don't draw).
    var eyedropperEnabled: Bool = false
    /// Eyedropper callback: gesture state + location in DRAWING coordinates.
    var onEyedropper: ((UIGestureRecognizer.State, CGPoint) -> Void)?
    /// Smudge tool active: PencilKit's drawing gesture is off and one touch
    /// (Pencil, or a finger when fingers draw) drags the layer's pixels.
    var smudge: SmudgeHooks? = nil
    /// Brush eraser (1.12): what lies beneath the active layer (paper,
    /// template, lower layers) at canvas size. The live preview shows it
    /// through the stroke, so erasing looks like erasing while you draw.
    var eraseBackdrop: (() -> UIImage?)? = nil
    /// Brush eraser: the finished eraser strokes (processed, mirrored) go
    /// here to be cut out of the layer, never into the drawing.
    var onEraseStrokes: (([PKStroke]) -> Void)? = nil

    var isBrushErasing: Bool { onEraseStrokes != nil }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> PKCanvasView {
        let canvas = FittingCanvasView()
        canvas.accessibilityIdentifier = canvasID   // UI tests anchor drags here
        canvas.delegate = context.coordinator
        handle?.canvas = canvas
        canvas.onLayout = { [weak canvas, weak coordinator = context.coordinator] in
            guard let canvas, let coordinator else { return }
            coordinator.refitIfNeeded(canvas)
        }

        let pencil = UIPencilInteraction()
        pencil.delegate = context.coordinator
        canvas.addInteraction(pencil)

        // Configurable finger shortcuts. Apple Pencil has its own interaction.
        for (touches, action) in [(2, #selector(Coordinator.handleTwoFingerTap(_:))),
                                  (3, #selector(Coordinator.handleThreeFingerTap(_:))),
                                  (4, #selector(Coordinator.handleFourFingerTap(_:)))] {
            let tap = UITapGestureRecognizer(target: context.coordinator, action: action)
            tap.numberOfTouchesRequired = touches
            tap.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
            tap.delegate = context.coordinator
            canvas.addGestureRecognizer(tap)
        }

        // Observe finger taps without delaying the Pencil or finger strokes.
        // This recognizer covers Pencil-only mode; a drawing finger's
        // double-tap is handled by the capture recognizer (undo only).
        let doubleTap = UITapGestureRecognizer(target: context.coordinator,
                                               action: #selector(Coordinator.handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        doubleTap.numberOfTouchesRequired = 1
        doubleTap.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        doubleTap.delegate = context.coordinator
        doubleTap.isEnabled = pencilOnly
        doubleTap.delaysTouchesEnded = false
        doubleTap.cancelsTouchesInView = false
        canvas.addGestureRecognizer(doubleTap)
        context.coordinator.doubleTapRecognizer = doubleTap

        // Raw touch samples for live stroke rendering (observes only).
        let capture = StrokeCaptureRecognizer(target: nil, action: nil)
        capture.delegate = context.coordinator
        capture.requiresExclusiveTouchType = false
        capture.pencilOnly = pencilOnly
        capture.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.pencil.rawValue),
                                     NSNumber(value: UITouch.TouchType.direct.rawValue)]
        capture.prepareFingerUndo = { [weak coordinator = context.coordinator] in
            guard let coordinator, PenFeelStore.current.touchUndoGestures,
                  PenFeelStore.current.doubleTap == .undo else { return nil }
            return coordinator.parent.prepareFingerUndo?()
        }
        capture.onModifierTouch = { [weak coordinator = context.coordinator] in
            coordinator?.constrainHeldOval()
        }
        capture.onUpdate = { [weak coordinator = context.coordinator] in coordinator?.captureUpdated() }
        canvas.addGestureRecognizer(capture)
        context.coordinator.capture = capture
        context.coordinator.canvas = canvas

        // Finger touch-and-hold → eyedropper (enabled only while fingers
        // don't draw, so it never fights a finger stroke).
        let hold = UILongPressGestureRecognizer(target: context.coordinator,
                                                action: #selector(Coordinator.handleEyedropper(_:)))
        hold.minimumPressDuration = 0.45
        hold.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        hold.delegate = context.coordinator
        hold.isEnabled = eyedropperEnabled
        canvas.addGestureRecognizer(hold)
        context.coordinator.eyedropperRecognizer = hold

        // Smudge tool (enabled only while it is the active tool).
        let smudge = SmudgeRecognizer(target: nil, action: nil)
        smudge.delegate = context.coordinator
        context.coordinator.installSmudge(smudge)
        canvas.addGestureRecognizer(smudge)

        canvas.drawing = drawing
        context.coordinator.lastPushedUp = drawing
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        // Vertical bounce enables the pull-past-the-edge page gesture.
        canvas.alwaysBounceVertical = true
        canvas.alwaysBounceHorizontal = false
        canvas.bouncesZoom = false
        canvas.showsVerticalScrollIndicator = false
        canvas.showsHorizontalScrollIndicator = false
        // No automatic safe-area insets: the sibling layer images are aligned
        // to the reported contentOffset, which must stay in pure content space.
        canvas.contentInsetAdjustmentBehavior = .never
        canvas.contentSize = canvasSize
        context.coordinator.lastContentSize = canvasSize
        applyConfig(canvas)
        return canvas
    }

    static func dismantleUIView(_ canvas: PKCanvasView, coordinator: Coordinator) {
        canvas.delegate = nil
        coordinator.tearDown()
    }

    func updateUIView(_ canvas: PKCanvasView, context: Context) {
        context.coordinator.parent = self
        // Only push the binding INTO the canvas when the change came from outside
        // (page/layer switch, clear, filter, undo) — never when it's the value the
        // canvas itself just reported up, and NEVER while a stroke is in progress
        // (that cancels the live stroke — the "can't draw with the panel open" bug).
        let coord = context.coordinator
        if !coord.isDrawing,
           canvas.drawing != drawing,
           drawing != coord.lastPushedUp,
           drawing != coord.pushedIn,
           !coord.isApplyingSymmetry {
            coord.isPullingIn = true
            // Detached: an undo snapshot is an older version of the drawing
            // the canvas holds, and PencilKit would merge instead of replace
            // (the undone strokes came back with the next stroke).
            canvas.drawing = drawing.detached
            coord.isPullingIn = false
            coord.syncStrokeCount(drawing.strokes.count)
            coord.lastPushedUp = drawing
            coord.pushedIn = drawing
            coord.erasePushedIn()
        }
        applyConfig(canvas)
        coord.eyedropperRecognizer?.isEnabled = eyedropperEnabled
        coord.doubleTapRecognizer?.isEnabled = pencilOnly
        let touchTypes = pencilOnly
            ? [NSNumber(value: UITouch.TouchType.pencil.rawValue)]
            : [NSNumber(value: UITouch.TouchType.pencil.rawValue),
               NSNumber(value: UITouch.TouchType.direct.rawValue)]
        coord.capture?.pencilOnly = pencilOnly
        coord.smudgeRecognizer?.allowedTouchTypes = touchTypes
        coord.smudgeRecognizer?.isEnabled = smudge != nil && !isLocked
        // Fit the fixed-size drawing canvas into the on-screen frame using
        // PencilKit's own zoom (NOT a SwiftUI .scaleEffect, which breaks Pencil
        // touch handling). Drawing stays in canvasSize coordinates.
        //
        // contentSize is only (re)assigned when the underlying canvas size
        // actually changes: UIScrollView scales contentSize with the zoom, so
        // blindly resetting it every update while the user is zoomed in
        // clips/jumps the viewport (the "zoom keeps snapping" bug).
        if coord.lastContentSize != canvasSize {
            canvas.contentSize = canvasSize
            coord.lastContentSize = canvasSize
            coord.didInitialZoom = false
        }
        coord.refitIfNeeded(canvas)
    }

    /// Live rendering applies to inking tools without the ruler (PencilKit
    /// snaps ruler strokes itself, which raw samples can't reproduce).
    var usesLivePipeline: Bool {
        livePipeline != nil && !isRulerActive && tool is PKInkingTool && smudge == nil
    }

    private func applyConfig(_ canvas: PKCanvasView) {
        // While the overlay draws strokes, PencilKit's own ink is made
        // transparent (the stroke it records is replaced on commit).
        // A brush eraser's ink is always hidden: it is a mask, never paint.
        if let ink = tool as? PKInkingTool {
            let hidden = isBrushErasing || (usesLivePipeline && livePipeline?.hidesInk == true)
            let target = hidden ? ink.hidingInk : ink
            if (canvas.tool as? PKInkingTool) != target { canvas.tool = target }
        } else if let eraser = tool as? PKEraserTool {
            if (canvas.tool as? PKEraserTool) != eraser { canvas.tool = eraser }
        } else { canvas.tool = tool }
        canvas.isRulerActive = isRulerActive
        canvas.drawingPolicy = pencilOnly ? .pencilOnly : .anyInput
        canvas.isUserInteractionEnabled = !isLocked
        // Smudge drags pixels itself; PencilKit must not lay ink meanwhile.
        canvas.drawingGestureRecognizer.isEnabled = smudge == nil
        // In Dark Mode PencilKit inverts ink colors (black ink → white), making
        // black strokes invisible on the white canvas. Pin the canvas to light
        // so ink renders in the authored color.
        canvas.overrideUserInterfaceStyle = .light
    }

    final class Coordinator: NSObject, PKCanvasViewDelegate, UIGestureRecognizerDelegate,
                             UIPencilInteractionDelegate {
        var parent: CanvasView
        var isApplyingSymmetry = false
        var didInitialZoom = false
        /// Last canvasSize pushed to `contentSize` (see updateUIView).
        var lastContentSize: CGSize = .zero
        /// The fit (zoomed-out baseline) scale from the last layout, used to
        /// tell "the user was at fit" from "the user pinch-zoomed in" when the
        /// on-screen area resizes.
        var lastFit: CGFloat = 0
        /// True between tool-down and tool-up. While true, `updateUIView` must not
        /// reassign `canvas.drawing`, or the active stroke is cancelled.
        var isDrawing = false
        /// Set when a tool lifts: PencilKit appends the finished stroke to
        /// the drawing only AFTER `canvasViewDidEndUsingTool`, so brush
        /// effects are applied on the next commit that sees new strokes.
        ///
        /// A count, not a flag: when strokes follow each other quickly
        /// PencilKit can append a stroke after the NEXT one has begun.
        var pendingToolStrokes = 0
        /// True while we are programmatically assigning `canvas.drawing` from the
        /// binding, so the resulting delegate callback doesn't echo it back.
        var isPullingIn = false
        /// The last drawing this canvas reported up through the binding. Used to
        /// distinguish our own round-trip from a genuine external change so
        /// `updateUIView` doesn't overwrite a stroke in progress.
        var lastPushedUp: PKDrawing?
        /// The model value last pushed INTO the canvas. The canvas holds a
        /// detached copy of it (never `==`), so this is what says "the model
        /// still has what the canvas shows" until the canvas reports a change.
        var pushedIn: PKDrawing?
        private var lastStrokeCount = 0
        /// Re-enables scrolling shortly after the tool lifts so a resting palm
        /// can't pan the canvas in the gaps between strokes.
        private var scrollReEnableWork: DispatchWorkItem?
        /// One page flip per drag gesture.
        private var pullFired = false
        /// When the tool last lifted (Shape Snap hold detection).
        var toolUpDate = Date()
        weak var eyedropperRecognizer: UILongPressGestureRecognizer?

        // MARK: Smudge state
        weak var smudgeRecognizer: SmudgeRecognizer?
        private var smudgeSession: SmudgeSession?
        private var smudgeView: SmudgeDisplayView?

        // MARK: Live stroke state
        weak var capture: StrokeCaptureRecognizer?
        weak var doubleTapRecognizer: UITapGestureRecognizer?
        weak var canvas: PKCanvasView?
        /// Shows the stroke in progress (and, after lift, the committed
        /// result until PencilKit has rendered it).
        private let overlay = UIImageView()
        /// Overlays of strokes just committed, kept until PencilKit renders them.
        private var retiring: [UIImageView] = []
        private var displayLink: CADisplayLink?
        /// Pipeline fixed for the stroke in progress.
        private var sessionPipeline: LiveStrokePipeline?
        /// PencilKit began drawing during the current touch.
        private var sessionToolBegan = false
        private var lastPreview: LiveStrokeOutput?
        private var liveDirty = false
        private var lastHoldReached = false
        private var constrainedAt: CGPoint?
        /// Lifted strokes whose live output waits for PencilKit to append
        /// the stroke it belongs to (matched by where the stroke starts).
        private var finished: [FinishedLive] = []
        /// The `FinishedLive.date` whose output the overlay is showing.
        private var overlayOwner: Date?
        private var awaitingRender = false
        /// Brush eraser: the layer beneath, fixed for the stroke in progress.
        private var sessionBackdrop: UIImage?
        /// An eraser stroke was handed to the editor; its bake arrives as a
        /// pushed-in drawing, after which the reveal overlay can go.
        private var awaitingErasePush = false

        /// The editor's erase bake reached the canvas: retire the overlay
        /// once PencilKit has rendered the new drawing.
        func erasePushedIn() {
            guard awaitingErasePush else { return }
            awaitingErasePush = false
            awaitingRender = true
        }
        private var overlayClearWork: DispatchWorkItem?
        /// `startDate` of the capture the current session belongs to.
        private var sessionStart: Date?

        /// The canvas is going away: stop the frame timer (it retains us).
        func tearDown() {
            displayLink?.invalidate()
            displayLink = nil
            overlayClearWork?.cancel()
        }

        init(_ parent: CanvasView) {
            self.parent = parent
            self.lastStrokeCount = parent.drawing.strokes.count
        }

        func syncStrokeCount(_ count: Int) { lastStrokeCount = count }

        // MARK: Quick gestures

        @objc func handleTwoFingerTap(_ gr: UITapGestureRecognizer) {
            guard gr.state == .ended, smudgeSession == nil, !isDrawing, PenFeelStore.current.touchUndoGestures else { return }
            parent.onTwoFingerTap?()
        }

        @objc func handleDoubleTap(_ gr: UITapGestureRecognizer) {
            guard gr.state == .ended, smudgeSession == nil, !isDrawing, parent.pencilOnly else { return }
            if PenFeelStore.current.touchUndoGestures {
                parent.onFingerDoubleTap?()
            } else {
                parent.handle?.resetZoom()
            }
        }

        @objc func handleFourFingerTap(_ gr: UITapGestureRecognizer) {
            guard gr.state == .ended, smudgeSession == nil, !isDrawing, PenFeelStore.current.touchUndoGestures else { return }
            parent.onFourFingerTap?()
        }

        @objc func handleThreeFingerTap(_ gr: UITapGestureRecognizer) {
            guard gr.state == .ended, smudgeSession == nil, !isDrawing, PenFeelStore.current.touchUndoGestures else { return }
            parent.onThreeFingerTap?()
        }

        @objc func handleEyedropper(_ gr: UILongPressGestureRecognizer) {
            guard !isDrawing, let canvas = gr.view as? PKCanvasView else { return }
            let p = gr.location(in: canvas)
            let z = max(canvas.zoomScale, 0.0001)
            // Freeze panning while sampling so moving the loupe doesn't scroll.
            switch gr.state {
            case .began: canvas.isScrollEnabled = false
            case .ended, .cancelled, .failed: canvas.isScrollEnabled = true
            default: break
            }
            parent.onEyedropper?(gr.state, CGPoint(x: p.x / z, y: p.y / z))
        }

        // Allow our taps to coexist with PencilKit's own gestures.
        func gestureRecognizer(_ g: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

        // MARK: Smudge

        func installSmudge(_ recognizer: SmudgeRecognizer) {
            smudgeRecognizer = recognizer
            recognizer.isEnabled = parent.smudge != nil
            recognizer.onBegin = { [weak self] s in self?.smudgeBegan(s) ?? false }
            recognizer.onMove = { [weak self] samples in self?.smudgeMoved(samples) }
            recognizer.onEnd = { [weak self] cancelled in self?.smudgeEnded(cancelled: cancelled) }
        }

        private func drawingPoint(_ p: CGPoint, in canvas: PKCanvasView) -> CGPoint {
            let z = max(canvas.zoomScale, 0.0001)
            return CGPoint(x: p.x / z, y: p.y / z)
        }

        private func smudgeBegan(_ s: SmudgeRecognizer.Sample) -> Bool {
            guard smudgeSession == nil, let canvas, let hooks = parent.smudge,
                  let session = hooks.begin() else { return false }
            // Like a drawing tool: a resting palm must not pan meanwhile.
            scrollReEnableWork?.cancel()
            canvas.isScrollEnabled = false
            let view = SmudgeDisplayView(session: session, canvasSize: parent.canvasSize)
            view.setZoom(canvas.zoomScale)
            canvas.addSubview(view)
            smudgeView?.removeFromSuperview()
            smudgeView = view
            smudgeSession = session
            session.begin(at: drawingPoint(s.location, in: canvas), pressure: s.pressure)
            view.refresh()
            return true
        }

        private func smudgeMoved(_ samples: [SmudgeRecognizer.Sample]) {
            guard let canvas, let session = smudgeSession else { return }
            for s in samples { session.move(to: drawingPoint(s.location, in: canvas), pressure: s.pressure) }
            if canvas.subviews.last !== smudgeView, let v = smudgeView { canvas.bringSubviewToFront(v) }
            smudgeView?.refresh()
        }

        private func smudgeEnded(cancelled: Bool) {
            guard let session = smudgeSession else { return }
            smudgeSession = nil
            let hooks = parent.smudge
            if !cancelled, session.changed { hooks?.commit(session) }
            // The layer's own image comes back on the next turn, in the same
            // frame the display goes (both on screen at once would draw
            // translucent paint twice for a frame).
            let view = smudgeView
            hooks?.finish()
            DispatchQueue.main.async { [weak self] in
                view?.removeFromSuperview()
                if self?.smudgeView === view { self?.smudgeView = nil }
            }
            scrollReEnableWork?.cancel()
            let work = DispatchWorkItem { [weak canvas] in canvas?.isScrollEnabled = true }
            scrollReEnableWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + (cancelled ? 0 : 0.6), execute: work)
        }

        // MARK: Apple Pencil double-tap / squeeze → toggle eraser

        func pencilInteractionDidTap(_ interaction: UIPencilInteraction) {
            (parent.onPencilDoubleTap ?? parent.onPencilAction)?()
        }

        @available(iOS 17.5, *)
        func pencilInteraction(_ interaction: UIPencilInteraction,
                               didReceiveTap tap: UIPencilInteraction.Tap) {
            (parent.onPencilDoubleTap ?? parent.onPencilAction)?()
        }

        @available(iOS 17.5, *)
        func pencilInteraction(_ interaction: UIPencilInteraction,
                               didReceiveSqueeze squeeze: UIPencilInteraction.Squeeze) {
            if squeeze.phase == .ended { parent.onPencilAction?() }
        }

        // MARK: Fit-to-bounds zoom

        /// Keep the zoom range (and, when appropriate, the zoom itself) in step
        /// with the on-screen bounds. Called from `updateUIView` AND from every
        /// layout pass: when the side panel / pages sidebar expands or collapses
        /// the new frame lands in a layout pass after `updateUIView` already ran,
        /// so bounds-driven re-fitting must hook layout too. Cheap when nothing
        /// changed.
        func refitIfNeeded(_ canvas: PKCanvasView) {
            // Never adjust zoom under a live stroke; the stroke-end commit
            // triggers an update that re-runs this with settled bounds.
            guard !isDrawing else { return }
            let bounds = canvas.bounds.size
            let cs = parent.canvasSize
            guard bounds.width > 0, bounds.height > 0, cs.width > 0, cs.height > 0 else { return }
            let fit = min(bounds.width / cs.width, bounds.height / cs.height)
            guard fit > 0, fit.isFinite else { return }

            let wasAtFit = lastFit > 0 && abs(canvas.zoomScale - lastFit) <= lastFit * 0.02
            let fitChanged = abs(fit - lastFit) > 0.0001

            // Pinch-to-zoom is handled by PencilKit's own scroll-view zoom
            // (from the fit scale up to 5× of it, and at least 3 screen points
            // per canvas pixel so large canvases still zoom in for detail).
            // Permit a quarter-size thumbnail while keeping fit as the reset target.
            canvas.minimumZoomScale = fit * CanvasView.thumbnailScale
            canvas.maximumZoomScale = max(fit * 5, 3)
            lastFit = fit

            if !didInitialZoom || (fitChanged && wasAtFit) {
                // First layout, or the visible area resized while the user sat
                // at the fit scale (panel expand/collapse, rotation): follow the
                // new fit. Shrinking must re-fit too — previously only growth
                // did, so expanding the side panel left the canvas "zoomed in"
                // at the old scale, clipping the artwork and disabling the
                // pull-to-flip page gesture. A genuine pinch-zoom (zoomScale
                // well above the old fit) is never fought, only re-reported.
                canvas.zoomScale = fit
                didInitialZoom = true
                reportViewport(canvas)
            } else if fitChanged {
                reportViewport(canvas)
            }
        }

        // MARK: Viewport reporting (zoom + scroll → SwiftUI layer images)

        func reportViewport(_ scrollView: UIScrollView) {
            let zoom = scrollView.zoomScale
            let x = max(0, (scrollView.bounds.width - parent.canvasSize.width * zoom) / 2)
            let y = max(0, (scrollView.bounds.height - parent.canvasSize.height * zoom) / 2)
            let inset = UIEdgeInsets(top: y, left: x, bottom: y, right: x)
            if scrollView.contentInset != inset { scrollView.contentInset = inset }
            let offset = scrollView.contentOffset
            let change = parent.onViewportChange
            // Defer: these fire during layout/updateUIView, and publishing
            // SwiftUI state mid-update is undefined behavior.
            DispatchQueue.main.async { change?(zoom, offset) }
        }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            smudgeView?.setZoom(scrollView.zoomScale)
            reportViewport(scrollView)
        }
        func scrollViewDidScroll(_ scrollView: UIScrollView) { reportViewport(scrollView) }

        // MARK: Pull past the edge → flip / create page

        /// The drag must travel well past the edge (against the rubber-band)
        /// before release; a casual scroll or flick never reaches this.
        private let pullThreshold: CGFloat = 110

        func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
            pullFired = false
        }

        func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
            // Page pulls only at the fit scale — while zoomed in, panning past an
            // edge is navigation within the page, never a page flip.
            guard !pullFired, !isDrawing,
                  abs(scrollView.zoomScale - lastFit) <= lastFit * 0.02 else { return }
            let bottomOverscroll = scrollView.contentOffset.y + scrollView.bounds.height
                - max(scrollView.contentSize.height, scrollView.bounds.height)
            let topOverscroll = -(scrollView.contentOffset.y + scrollView.contentInset.top)
            if bottomOverscroll > pullThreshold {
                pullFired = true
                parent.onPullNext?()
            } else if topOverscroll > pullThreshold {
                pullFired = true
                parent.onPullPrevious?()
            }
        }

        // MARK: Drawing lifecycle

        func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
            isDrawing = true
            parent.drawingActivity(true)
            if capture?.isTracking == true, sessionPipeline != nil {
                sessionToolBegan = true
                liveDirty = true
            }
            // Palm rejection for the scroll view: while the tool is down a
            // resting palm must not pan/zoom the page.
            scrollReEnableWork?.cancel()
            canvasView.isScrollEnabled = false
        }

        func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
            isDrawing = false
            parent.drawingActivity(false)
            if canvasView.tool is PKInkingTool { pendingToolStrokes += 1 }
            toolUpDate = Date()
            // PencilKit ended the stroke while the touch goes on (it became a
            // scroll or pinch): drop the live preview. Checked on the next
            // run-loop turn: PencilKit's recognizer may simply have handled
            // this touch's end before the capture recognizer did.
            if let capture, capture.isTracking, sessionPipeline != nil {
                // The capture recognizer may receive touchesEnded after PencilKit.
                // Wait for it instead of replacing the preview with a separately
                // processed PencilKit path in the fallback branch of commit.
                let session = capture.startDate
                DispatchQueue.main.async { [weak self] in
                    guard let self, let capture = self.capture, capture.startDate == session else { return }
                    if capture.isTracking { self.abortLiveStroke() }
                    if !self.isDrawing { self.commit(canvasView) }
                }
            } else {
                commit(canvasView)
            }
            // Wait a short grace period before re-enabling scroll: between
            // strokes the pencil lifts for a fraction of a second while the palm
            // still rests on the glass.
            scrollReEnableWork?.cancel()
            let work = DispatchWorkItem { [weak canvasView] in
                canvasView?.isScrollEnabled = true
            }
            scrollReEnableWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
        }

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            // Ignore the continuous stream of changes WHILE a stroke is being
            // drawn: committing per segment churns the binding, the iPad side
            // panel (which observes the model) re-renders, and the re-entrant
            // updateUIView would cancel the live stroke. The finished stroke is
            // committed in canvasViewDidEndUsingTool. Changes that arrive when
            // NOT actively drawing (undo/redo, programmatic edits) commit here.
            guard !isDrawing, !isPullingIn else { return }
            if sessionPipeline != nil && capture?.isTracking == true && pendingToolStrokes > 0 { return }
            commit(canvasView)
        }

        /// Apply symmetry (if any) and push the finished drawing up to the model.
        private func commit(_ canvasView: PKCanvasView) {
            guard parent.smudge == nil, !isApplyingSymmetry, !isPullingIn else { return }
            var newDrawing = canvasView.drawing
            var changed = false

            // Brush effects: replace the strokes just drawn with their
            // processed versions (only for a real tool-up, never undo/lasso).
            if canvasView.tool is PKInkingTool, newDrawing.strokes.count > lastStrokeCount {
                let added = Array(newDrawing.strokes[lastStrokeCount...])
                if pendingToolStrokes > 0 || !finished.isEmpty || added.contains(where: \.hasHiddenInk) {
                    queueFinishedCapture()
                    var result: [PKStroke] = []
                    var usedLive = false
                    // Strokes drawn directly are left exactly as PencilKit
                    // drew them: the canvas is only written back when a
                    // stroke was really replaced, so lifting the Pencil
                    // never re-renders (or alters) the line.
                    var modified = false
                    for stroke in added {
                        // PencilKit can adjust the first point of a filtered
                        // stroke. Hidden placeholders arrive in drawing order.
                        let match = finished.firstIndex { $0.matches(stroke) }
                        let placeholder = stroke.hasHiddenInk ? finished.firstIndex {
                            $0.output.replacesLine && abs(stroke.path.creationDate.timeIntervalSince($0.date)) < 1
                        } : nil
                        if let i = match ?? placeholder {
                            // Commit exactly what the overlay showed, for the
                            // stroke it was drawn for.
                            let entry = finished.remove(at: i)
                            if !entry.output.replacesLine { result.append(revealed(stroke)) }
                            if entry.output.replacesLine || !entry.output.strokes.isEmpty
                                || stroke.hasHiddenInk { modified = true }
                            result += entry.output.strokes
                            if let view = entry.view { retiring.append(view) }
                            usedLive = true
                            pendingToolStrokes = max(pendingToolStrokes - 1, 0)
                        } else if pendingToolStrokes > 0 {
                            // A tool stroke drawn without the live path.
                            pendingToolStrokes -= 1
                            if let capture, capture.isTracking, sessionPipeline != nil,
                               FinishedLive.starts(stroke, near: capture.samples.first?.location) {
                                // PencilKit already appended the stroke the
                                // capture is still finishing: no live copy.
                                abortLiveStroke()
                            }
                            let plain = revealed(stroke)
                            if stroke.hasHiddenInk { modified = true }
                            if let processed = parent.strokeProcessor?([plain], toolUpDate) {
                                result += processed
                                modified = true
                            } else {
                                result.append(plain)
                            }
                        } else {
                            if stroke.hasHiddenInk { modified = true }
                            result.append(revealed(stroke))
                        }
                    }
                    if parent.isBrushErasing {
                        // Brush eraser: the strokes are a mask. They leave the
                        // drawing at once (their ink was hidden, so nothing
                        // flashes) and the editor cuts them out of the layer;
                        // the reveal overlay stays until that bake is drawn.
                        var mask = result
                        if parent.symmetry != .off {
                            mask += SymmetryEngine.mirror(strokes: result, mode: parent.symmetry,
                                                          canvasSize: parent.canvasSize)
                        }
                        newDrawing.strokes.removeLast(added.count)
                        isApplyingSymmetry = true
                        canvasView.drawing = newDrawing
                        isApplyingSymmetry = false
                        lastStrokeCount = newDrawing.strokes.count
                        lastPushedUp = newDrawing
                        awaitingErasePush = true
                        parent.onEraseStrokes?(mask)
                        // After the bake (it can take a moment on big canvases).
                        scheduleOverlayClear(after: 0.5)
                        return
                    }
                    if modified {
                        newDrawing.strokes.removeLast(added.count)
                        newDrawing.strokes.append(contentsOf: result)
                        changed = true
                    }
                    if usedLive && modified {
                        awaitingRender = true
                        scheduleOverlayClear(after: 0.4)
                    } else if usedLive {
                        scheduleOverlayClear(after: 0.05)
                    }
                }
            } else if !isDrawing, capture?.isTracking != true, Date().timeIntervalSince(toolUpDate) > 1.5 {
                // A tool use that never appended a stroke (cancelled).
                pendingToolStrokes = 0
            }

            // Mirror strokes added since the last commit.
            if canvasView.tool is PKInkingTool, parent.symmetry != .off, newDrawing.strokes.count > lastStrokeCount {
                let added = Array(newDrawing.strokes[lastStrokeCount...])
                let mirrored = SymmetryEngine.mirror(strokes: added,
                                                     mode: parent.symmetry,
                                                     canvasSize: parent.canvasSize)
                if !mirrored.isEmpty {
                    newDrawing.strokes.append(contentsOf: mirrored)
                    changed = true
                }
            }
            #if DEBUG
            let probe = ProcessInfo.processInfo.environment["STROKE_DIAG_DIR"] != nil
            if probe { CanvasProbe.snap(canvasView, tag: "live") }
            #endif
            if changed {
                isApplyingSymmetry = true
                canvasView.drawing = newDrawing
                isApplyingSymmetry = false
            }
            #if DEBUG
            if probe {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak canvasView] in
                    if let canvasView { CanvasProbe.snap(canvasView, tag: "settled") }
                }
            }
            #endif
            lastStrokeCount = newDrawing.strokes.count
            // Record what we pushed, then commit SYNCHRONOUSLY. An async commit
            // leaves a window where the canvas holds the finished stroke but the
            // binding still holds the previous value; a re-render in that window
            // makes updateUIView treat the stale binding as an external change
            // and reset the canvas — erasing the stroke (the "sometimes the
            // stroke disappears" bug). These callbacks are user-event driven
            // (touch-up / undo), so setting state synchronously is safe.
            lastPushedUp = newDrawing
            parent.drawing = newDrawing
            // The canvas no longer shows the pushed-in value: forget it (an
            // undo may bring that exact value back, and it must be pushed;
            // so must the model when it declines the change, as Alpha Lock does).
            if let p = pushedIn, !newDrawing.hasSameContent(as: p) { pushedIn = nil }
        }

        // MARK: Live strokes

        /// A stroke drawn with hidden ink whose live commit was missed gets
        /// its real colour back.
        private func revealed(_ stroke: PKStroke) -> PKStroke {
            guard stroke.hasHiddenInk, let tool = parent.tool as? PKInkingTool else { return stroke }
            var s = stroke
            s.ink = PKInk(stroke.ink.inkType, color: tool.color)
            return s
        }

        func canvasViewDidFinishRendering(_ canvasView: PKCanvasView) {
            guard awaitingRender else { return }
            awaitingRender = false
            // Retire the overlay with the rendered tiles. Keeping both for
            // extra frames briefly doubles the opacity of textured ink.
            clearRetiredOverlays()
        }

        /// The capture recognizer saw a new sample, or the touch ended.
        func captureUpdated() {
            guard let capture, let canvas else { return }
            if canvas.drawingGestureRecognizer.isEnabled {
                // Cast viewers draw a brush eraser's stroke as an erase.
                let tool: PKTool = parent.isBrushErasing
                    ? PKEraserTool(.bitmap, width: (parent.tool as? PKInkingTool)?.width ?? 20)
                    : parent.tool
                MainActor.assumeIsolated {
                    CastSession.shared.captureChanged(samples: capture.samples, tracking: capture.isTracking,
                                                      cancelled: capture.wasCancelled, tool: tool)
                }
            }
            if capture.isTracking && capture.startDate != sessionStart {
                sessionStart = capture.startDate
                startLiveStroke(canvas)
            }
            guard sessionPipeline != nil else { return }
            liveDirty = true
            // Consume real movement while the nib is down. The display link
            // still handles stationary holds and delayed tool recognition.
            if capture.isTracking && sessionToolBegan { tick() }
            if !capture.isTracking {
                displayLink?.invalidate()
                displayLink = nil
                if capture.wasCancelled || !sessionToolBegan && !isDrawing {
                    // PencilKit drew nothing live for this touch (cancelled,
                    // or a tap it turns into a dot after the touch ends): any
                    // stroke it still appends takes the lift-time path.
                    abortLiveStroke()
                    return
                }
                finishLiveStroke(canvas)
            }
        }

        private func startLiveStroke(_ canvas: PKCanvasView) {
            // The overlay may still show the previous lifted stroke (waiting
            // for PencilKit to append or render it): move that image into a
            // view of its own until then.
            if !overlay.isHidden, let image = overlay.image {
                let copy = UIImageView(image: image)
                copy.frame = overlay.frame
                copy.isUserInteractionEnabled = false
                copy.accessibilityElementsHidden = true
                canvas.insertSubview(copy, belowSubview: overlay)
                if let i = finished.firstIndex(where: { $0.date == overlayOwner }) {
                    finished[i].view = copy
                } else {
                    retiring.append(copy)
                    scheduleOverlayClear(after: 0.5)
                }
            }
            overlayOwner = nil
            overlay.isHidden = true
            overlay.image = nil
            sessionToolBegan = isDrawing
            lastPreview = nil
            lastHoldReached = false
            constrainedAt = nil
            guard parent.usesLivePipeline, let pipeline = parent.livePipeline else {
                sessionPipeline = nil
                return
            }
            sessionPipeline = pipeline
            // The layer beneath, fetched once per stroke (cached by the editor).
            sessionBackdrop = parent.isBrushErasing ? parent.eraseBackdrop?() : nil
            if overlay.superview !== canvas {
                overlay.isUserInteractionEnabled = false
                overlay.accessibilityElementsHidden = true
                canvas.addSubview(overlay)
            }
            displayLink?.invalidate()
            let link = CADisplayLink(target: self, selector: #selector(tick))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
            link.add(to: .main, forMode: .common)
            displayLink = link
        }

        func constrainHeldOval() {
            guard let capture, let canvas, capture.isTracking, sessionToolBegan,
                  lastPreview?.snapped == .ellipse, let pipeline = sessionPipeline,
                  let circle = pipeline.constrainHeldOval(capture.samples, date: capture.startDate)
            else { return }
            constrainedAt = capture.samples.last?.location
            lastPreview = circle
            render(circle, in: canvas)
            Haptics.select()
        }

        @objc private func tick() {
            guard let capture, let canvas, let pipeline = sessionPipeline,
                  capture.isTracking, sessionToolBegan else { return }
            if let anchor = constrainedAt, let p = capture.samples.last?.location {
                if ShapeRecognizer.distance(anchor, p) * canvas.zoomScale <= 8 { return }
                constrainedAt = nil
            }
            let now = CACurrentMediaTime()
            // Re-run when the tool rests past the Shape Snap hold, too.
            let held = LiveStrokeBuilder.holdDuration(capture.samples, now: now)
                >= StrokeProcessing.snapHoldDuration
            if held != lastHoldReached { lastHoldReached = held; liveDirty = true }
            guard liveDirty else { return }
            liveDirty = false
            // Real samples only: predicted touches ran ahead of the nib and
            // were dropped on lift, so the stroke's end jumped back (and its
            // smoothed, tapered tail re-formed) when the Pencil lifted.
            let out = pipeline.build(capture.samples, now, capture.startDate, false)
            if out.snapped != nil && lastPreview?.snapped == nil { Haptics.select() }
            lastPreview = out
            if !out.replacesLine && out.preview.isEmpty && out.strokes.isEmpty && overlay.isHidden { return }
            render(out, in: canvas)
        }

        /// The rendered frame owns the ink. Never resample a visible line
        /// because of release pressure, a late hold or a changed touch count.
        private func finishLiveStroke(_ canvas: PKCanvasView) {
            guard let capture, let pipeline = sessionPipeline, let first = capture.samples.first else { return }
            let out = pipeline.committedFrame(lastPreview, samples: capture.samples,
                                              now: capture.endTime ?? CACurrentMediaTime(),
                                              date: capture.startDate)
            if lastPreview == nil || (out.snapped != nil && lastPreview?.snapped == nil) { render(out, in: canvas) }
            lastPreview = nil
            // The overlay keeps showing it (`overlayOwner`) until it is
            // committed and rendered, or the next stroke starts.
            overlayOwner = capture.startDate
            let width = (parent.tool as? PKInkingTool)?.width ?? 10
            finished.append(FinishedLive(start: first.location, date: capture.startDate,
                                         tolerance: max(12, width), output: out, view: nil,
                                         time: CACurrentMediaTime()))
            sessionPipeline = nil
            sessionToolBegan = false
            // A stroke PencilKit never appends is dropped after a while.
            DispatchQueue.main.asyncAfter(deadline: .now() + FinishedLive.lifetime + 0.1) { [weak self] in
                self?.expireFinished()
            }
        }

        /// The capture already ended but its update has not run yet (the
        /// commit came first): queue its output now.
        private func queueFinishedCapture() {
            guard let capture, let canvas, !capture.isTracking, !capture.wasCancelled,
                  sessionPipeline != nil, sessionToolBegan else { return }
            displayLink?.invalidate()
            displayLink = nil
            finishLiveStroke(canvas)
        }

        private func expireFinished() {
            guard !isDrawing, capture?.isTracking != true else { return }
            let now = CACurrentMediaTime()
            finished.removeAll { entry in
                guard now - entry.time > FinishedLive.lifetime else { return false }
                entry.view?.removeFromSuperview()
                if entry.date == overlayOwner { overlayOwner = nil }
                return true
            }
            clearRetiredOverlays()
        }

        private func abortLiveStroke() {
            displayLink?.invalidate()
            displayLink = nil
            sessionPipeline = nil
            lastPreview = nil
            sessionToolBegan = false
            overlayOwner = nil
            overlay.isHidden = true
            overlay.image = nil
        }

        private func render(_ output: LiveStrokeOutput, in canvas: PKCanvasView) {
            var strokes = output.strokes + output.preview
            if output.replacesLine || parent.isBrushErasing, parent.symmetry != .off {
                strokes += SymmetryEngine.mirror(strokes: strokes, mode: parent.symmetry,
                                                 canvasSize: parent.canvasSize)
            }
            let zoom = max(canvas.zoomScale, 0.0001)
            let visible = CGRect(x: canvas.bounds.minX / zoom, y: canvas.bounds.minY / zoom,
                                 width: canvas.bounds.width / zoom, height: canvas.bounds.height / zoom)
            let drawing = PKDrawing(strokes: strokes)
            var rect = drawing.bounds.insetBy(dx: -2, dy: -2).intersection(visible)
            guard !strokes.isEmpty, !rect.isNull, rect.width > 0.5, rect.height > 0.5 else {
                overlay.isHidden = true
                overlay.image = nil
                return
            }
            // Snap the overlay to whole screen points so it lands in register.
            let onScreen = CGRect(x: rect.minX * zoom, y: rect.minY * zoom,
                                  width: rect.width * zoom, height: rect.height * zoom).integral
            rect = CGRect(x: onScreen.minX / zoom, y: onScreen.minY / zoom,
                          width: onScreen.width / zoom, height: onScreen.height / zoom)
            let scale = zoom * canvas.traitCollection.displayScale
            let image = LayerCompositor.renderDrawing(drawing, rect: rect, scale: scale)
            if let backdrop = sessionBackdrop {
                // Brush eraser: show what lies beneath, through the stroke.
                overlay.image = Self.reveal(backdrop, through: image, rect: rect, scale: scale)
            } else {
                overlay.image = image
            }
            overlay.frame = onScreen
            overlay.isHidden = false
            if canvas.subviews.last !== overlay { canvas.bringSubviewToFront(overlay) }
        }

        /// `backdrop` (canvas-sized) cut to `mask`'s alpha over `rect`: the
        /// paper and lower layers showing through an eraser stroke. Only the
        /// rect's pixels of the backdrop are read (a crop, not the canvas).
        static func reveal(_ backdrop: UIImage, through mask: UIImage, rect: CGRect, scale: CGFloat) -> UIImage {
            let format = UIGraphicsImageRendererFormat()
            format.scale = scale
            format.opaque = false
            return UIGraphicsImageRenderer(size: rect.size, format: format).image { _ in
                let local = CGRect(origin: .zero, size: rect.size)
                mask.draw(in: local)
                let s = backdrop.scale
                guard let cg = backdrop.cgImage else { return }
                let px = CGRect(x: rect.minX * s, y: rect.minY * s, width: rect.width * s, height: rect.height * s)
                    .integral.intersection(CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
                guard !px.isNull, let crop = cg.cropping(to: px) else { return }
                // Place the whole-pixel crop exactly where it sits in `rect`.
                let at = CGRect(x: px.minX / s - rect.minX, y: px.minY / s - rect.minY,
                                width: px.width / s, height: px.height / s)
                UIImage(cgImage: crop, scale: s, orientation: .up).draw(in: at, blendMode: .sourceIn, alpha: 1)
            }
        }

        private func scheduleOverlayClear(after delay: TimeInterval) {
            overlayClearWork?.cancel()
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.expireFinished()
                self.awaitingRender = false
                self.clearRetiredOverlays()
            }
            overlayClearWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        }

        /// Remove the overlays of committed strokes (PencilKit draws them now).
        private func clearRetiredOverlays() {
            retiring.forEach { $0.removeFromSuperview() }
            retiring.removeAll()
            // Keep the overlay while it shows a stroke still waiting for
            // PencilKit (its ink may be hidden until the commit).
            let waiting = finished.contains { $0.date == overlayOwner }
            if sessionPipeline == nil, !waiting {
                overlay.isHidden = true
                overlay.image = nil
            }
        }
    }
}

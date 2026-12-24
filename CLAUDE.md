# CLAUDE.md

Guidance for working in this repository.

## Project

**Sketchbook Studio** — a native iPhone & iPad sketching app (SwiftUI + PencilKit +
RealityKit). Live on the App Store (bundle `com.tertiaryinfotech.sketchbookapp`, team
`GU9WTSTX9M`).

## Structure

- `Sketchbook/App/` — app entry, orientation lock.
- `Sketchbook/Drawing/` — `CanvasView` (the `PKCanvasView` wrapper), symmetry, perspective
  guides, templates, flood fill, filters, layer compositor.
- `Sketchbook/Models/` — `SketchDocument` (multi-page, Codable + legacy migration), `Page`,
  `Layer`, `BrushType` (brush library → PencilKit ink types), `PencilGrade`, `Template`.
- `Sketchbook/Features/` — `Editor` (view + `EditorViewModel` + toolbar/side panels),
  `Gallery`, `Settings`, `About`.
- `Sketchbook/Store/` — `DocumentStore` (iCloud + local), sample art.
- `SketchbookUITests/` — XCUITest screenshots + drawing/multi-page validation.

## Build & release

- **XcodeGen project**: edit `project.yml`, then `xcodegen generate` (a PostToolUse hook in
  `.claude/settings.json` runs it automatically after any `project.yml` edit). The version is
  `MARKETING_VERSION` / `CURRENT_PROJECT_VERSION` in `project.yml`; `App/Info.plist` uses
  `$(…)` placeholders, so bump only `project.yml`.
- **Build number must strictly increase** on every App Store upload.
- App Store submission is driven via the App Store Connect API — see the
  `app-store-submission` / `ios-app-update` skills and the gitignored `.env`
  (`ASC_*` keys; the `.p8` lives outside the repo). Never commit `.env` or `*.p8`.
- Install on a device: `ios-install-device` skill (`xcrun devicectl`).

## Conventions

- Keep drawing input robust: a SwiftUI `.scaleEffect` over `PKCanvasView` breaks Pencil/
  touch input — use PencilKit's own `zoomScale` for canvas zoom. Never reassign
  `canvas.drawing` while a stroke is in progress (gate on `canvasViewDidBegin/EndUsingTool`),
  or the live stroke is cancelled.
- Commit drawing changes to the model synchronously on stroke end (not async), to avoid a
  re-render resetting the canvas to a stale value.
- **One persistent `PKCanvasView`** (1.5+): the editor renders exactly one canvas, outside
  the layer `ForEach`, with image layers split below/above it. Never move it back inside the
  ForEach — recreating the canvas per layer switch resets zoom and can commit an in-flight
  stroke to the wrong layer (the shared `activeDrawing` binding resolves at call time).
- **Viewport sync** (1.5+): the canvas is the only zoomable scroll view; it reports
  `zoomScale`/`contentOffset` up (`onViewportChange`) and every sibling layer/template/guide
  image applies `scaleEffect(zoom/fit, anchor: .topLeading).offset(-contentOffset)` so all
  layers stay in register. Don't reassign `contentSize` while zoomed (it clips the viewport).
- Page-flip gesture is an overscroll pull (drag ~110 pt past the top/bottom edge at fit
  zoom), not a swipe recognizer. Two-finger tap = undo, three-finger tap = redo.
- Finger drawing defaults OFF on iPad (Pencil-only; fingers pan/zoom) and ON on iPhone —
  keep `EditorViewModel.init` and `SettingsView` in agreement; UI tests pass
  `-fingerDrawing YES` so synthetic touches draw.
- **Render PKDrawing under light traits only** (1.5+): in Dark Mode `PKDrawing.image`
  returns colour-INVERTED ink (black → white), which silently wipes artwork when baked
  (adjustments, filters, exports, thumbnails). All rasterisation goes through
  `LayerCompositor` (`renderInLightMode`) — never call `drawing.image(from:scale:)` outside
  it without pinning `UITraitCollection(userInterfaceStyle: .light)`.
- A pending vector shape is COMMITTED (not dropped) when the tool mode leaves `.shape` or
  on Back — see `EditorViewModel.toolMode.didSet`. Tool buttons that open pickers use the
  tap-again pattern (first tap selects the tool, second opens its popover); a popover on
  the first tap swallows the next canvas tap as its dismissal.
- Flood-fill boundary detection composites the ARTWORK only (`includeBackground: false`) —
  template grid/ruled lines must not fence fills.

- **Brush library** (1.7+): `BrushType` is a data-driven struct; its `rawValue` ids are
  persisted, so never rename a shipped id. Extra behaviour comes from `StrokeEffects`
  (post-processing finished strokes; PencilKit appends the stroke AFTER
  `canvasViewDidEndUsingTool`, hence `pendingToolStroke` in `CanvasView`) and
  `StampEngine` (particle brushes). Build particle strokes with `StampEngine.solid`:
  slow, distance-based `timeOffset`s. With 1/240 s spacing the pen thins the ink until
  particles vanish. Check every brush with the DEBUG contact sheet
  (`SIMCTL_CHILD_BRUSH_SHEET_PATH=<png> xcrun simctl launch …`).

- **Brush dynamics** (1.8): brushes sharing a PencilKit ink differ through
  `BrushDynamics` (own size range, pressure/speed → size/opacity, jitter, taper,
  StreamLine; overrides in `BrushType+Dynamics.swift`). A new brush must get distinct
  dynamics, not just a different `defaultWidth`, and be checked on the contact sheet.
  Pressure is normalised per stroke (`force / max force`); finger strokes count as full
  pressure. Avoid `.monoline` ink for hairlines (renders faint grey, caps width) — use
  `.pen` with `pressureSize: 0`. `.pencil` ink can't draw below **2.4 pt**
  (`validWidthRange` 2.4…16): pencil grades set real point widths
  (`PencilGrade.pointWidth`, converted with `BrushType.nominalSize(forPoints:)`) above
  that, and the pencil brush gets no extra pressure → opacity (the ink already fades).
- **Never rebuild pencil / crayon / watercolor points** (1.8 build 23): PencilKit keeps
  hidden per-point texture state for these inks that `PKStrokePoint(...)` cannot recreate —
  even an exact copy (all fields incl. `secondaryScale`) renders ~30% thinner and fainter,
  so strokes "went thin on lift". `PKInk.keepsNativePoints` gates smoothing and dynamics;
  move/scale/rotate them via `PKStroke.transform`, never by re-creating points. Measure
  with the DEBUG probe: `SIMCTL_CHILD_STROKE_DIAG_DIR=<dir>` (or `TEST_RUNNER_STROKE_DIAG_DIR`
  in a UI test) writes each finished stroke's pipeline stages as PNG + dark-pixel counts.
- **Stroke post-processing** (1.8): `CanvasView.strokeProcessor` gets the finished strokes
  plus the tool-up `Date`; Shape Snap (hold ≥ `StrokeProcessing.snapHoldDuration`) or
  StreamLine smoothing, then `BrushDynamicsEngine` (pressure/speed/jitter/taper), then
  brush effects, all in one commit = one undo step. Keep it pure
  (no model writes inside it; UI feedback via `Task { @MainActor … }`).
- **Live strokes** (1.10): `StrokeCaptureRecognizer` (observe-only) collects raw samples;
  `vm.livePipeline` builds the stroke from them (`LiveStrokeBuilder`: Pen Feel curve,
  stabilization, then StreamLine, `BrushDynamicsEngine(absolutePressure: true)`, effects) every
  frame into an overlay `UIImageView` inside the canvas, with PencilKit's ink hidden
  (`PKInkingTool.hidingInk`, alpha 0.004). The commit replaces PencilKit's stroke with the
  last frame's output, and the overlay is removed in `canvasViewDidFinishRendering`. Rules:
  all stroke randomness goes through `StrokeRandom` (seeded per stroke, or the preview
  flickers and the lift changes the stroke); built points need `secondaryScale = 1/width`
  and PencilKit's finger azimuth (else marker ink draws thin); taper length follows brush
  width, never stroke length. Pencil / crayon / watercolor keep PencilKit's live ink and the
  overlay only adds effect extras. The ruler disables the live path (PencilKit snaps ruler
  strokes itself). Verify with `LiveStrokeUITests` + `TEST_RUNNER_STROKE_DIAG_DIR`
  (`canvas.txt` must show `changed=0`).
  PencilKit can append a stroke AFTER the next one has begun: each lifted stroke's output is
  queued as a `FinishedLive` and committed only onto the appended stroke that starts where it
  started (same `creationDate`); never a single "last output" slot (it put stroke 2's output
  on stroke 1: lost or doubled lines). `testQuickStrokesCommitOnceEach` checks the counts.
- **Direct drawing** (1.11): plain brushes (`BrushType.drawsDirect`: no effects, no particles)
  draw with PencilKit directly, like Procreate's one-engine strokes: `livePipeline` is nil
  unless Shape Snap is on (then it only adds the snapped shape), `strokeProcessor` is nil (it
  returns nil when it changed nothing), and `CanvasView.commit` reassigns `canvas.drawing`
  only when a stroke was really replaced (`modified`). So lifting the Pencil never touches
  the stroke. Brush dynamics, StreamLine and Pen Feel apply only to effect brushes. Live
  frames use real samples only: predicted touches made the tail jump back on lift (Apple
  Pencil only, so simulator tests never saw it). PencilKit's own live ink differs slightly
  from its finished render (fountain pen edge, watercolor tip); `LiveStrokeUITests` allows
  that for direct brushes and holds app-drawn brushes to 2%.
- **Particle (stamp) brushes** (1.10): the drag preview draws each particle's BAKED
  strokes (`StampEngine.prepared` → `StampParticle.preview`), never a separate SwiftUI
  shape, and `endSprinkle` commits those same strokes. Build each particle as ONE stroke
  (overlapping strokes of a translucent particle build up alpha: 0.74 vs 0.49) with
  `solid(…, sharp: true)` (densified + tripled vertices; PencilKit's B-spline smoothing
  otherwise rounds stars/squares into blobs). Check shapes with the DEBUG sheet
  `SIMCTL_CHILD_STAMP_SHEET_PATH=<png>` (row 1 old flat preview, row 2 baked).
- **Cast to Screen** (1.10): `Features/Cast/CastSession` streams to Firebase RTDB
  `cast/<CODE>` (project edtools-whiteboard-asia, REST only, no SDK). The protocol is
  documented at the top of `web/cast.js` in `~/projects/tertiary/mobile/desktop/sketchbook-cast`
  (the viewer); change both sides together, and the RTDB rules (whiteboard repo
  `database.rules.json`, `cast` block) reject unknown fields. Use non-numeric chunk keys
  (`k00000`): numeric keys turn into arrays. Writes go through `CastLane` (serial, merged
  multi-path PATCH; never send an ancestor and a descendant path in one update). Page
  snapshots never render mid-stroke. Verify with `CastUITests` (needs the network).
- **Selection sessions** (1.8): the selected strokes are hidden from the live canvas via
  `vm.canvasDrawing` and previewed in `SelectionOverlay`; nothing touches the model until
  `commitSelection()` (one snapshot). Commit before page/layer switches, tool changes and Back.
- **Alpha Lock bakes to raster**: painting on an alpha-locked layer is composited
  source-atop into the layer image and the strokes are cleared.
- Hex colours: `UIColor.hexString` rounds; the colour panel pushes the exact
  `UIColor(hex:)` for typed/tapped hex values (no HSB round trip).
- Don't detect "strokes were appended" with `PKDrawing(strokes: prefix) == old` (a rebuilt
  `PKDrawing` doesn't compare equal); compare per-stroke `path.creationDate`/count as in
  `activeDrawing`'s setter (Alpha Lock and recent colours depend on it).
- Colour swatches use `swatchTap` (shape + `onTapGesture` + button trait), not small
  plain-style `Button`s in a grid: those got overlapping hit areas on iPad and a tap picked
  the right-hand neighbour.
- **Rebuilt textured strokes** (1.9): when you must construct points for pencil / crayon /
  watercolor ink (Shape Snap, projective selection transforms, effects), build the stroke
  with `PKStroke.rebuilt(ink:points:creationDate:…)`, never `PKStroke(ink:path:)` directly —
  it applies the measured size/opacity compensation for the texture state PencilKit drops.
- **Adjustments** (1.9): recombine split colour planes with `CIMaximumCompositing`, not
  addition (additive recombination shifted hues: orange → yellow). Check every adjustment
  and mode on the DEBUG contact sheet (`SIMCTL_CHILD_ADJUST_SHEET_PATH=<png>`).
- **Top bar** (1.9): on iPad the trailing tools show the brush size menu (`sizeMenu`);
  Layers lives in the side panel. UI tests open it with `openLayers(app)`
  (`UITestHelpers.swift`), which shows the panel first if needed.
- **Side panels** (1.15): on a landscape iPad (`sideTools`) the LEFT panel
  (`brushSidebar`) holds Gallery, Actions, Adjustments, Share, Pages and Quick Tools above
  size / opacity / undo; the RIGHT panel (`sideToolbar`) holds the painting tools, Select and
  Transform. Anything opened from a panel is a dialog docked BESIDE it (`leftDialog` /
  `rightDialog`, padded by `CanvasWorkspace.gutter`; not `.popover`, which covers the panel or
  runs off the screen there), never above the canvas: a bar in the
  `workspace` VStack pushes the page down. `SelectionBar` is a top bar on iPhone only.
  Every dialog is built from `DialogKit.swift` (Actions is the reference): `SideDialog` or
  `DialogHeader`, `ActionGroup` cards, `ActionRow` / `ActionRowLabel` (menus), `DialogSlider`,
  `DialogTile`, `DialogHint`, one width (`DialogMetrics.width`; Brushes wider, Select narrower),
  opening at the top. Two text sizes only: `.body` to read or tap, `.caption` for section heads,
  tile captions and hints; never `.subheadline` / `.caption2` in a dialog. A new dialog needs its
  flag in `closeDialogs()` and `dialogOpen`. The app sets its own theme, so test dark with
  `-theme dark` (the simulator's appearance does nothing). Check with `SidePanelUITests`.
- **UI tests on iPad** (1.15): iPadOS 26 can open the app in a floating window on an
  iPad Pro simulator, and every pixel or position test then reads the wrong place. Set full-screen
  apps on your own simulator first (`xcrun simctl spawn <id> defaults write com.apple.springboard
  SBChamoisWindowingEnabled -bool false`, the same for `SBFlexibleWindowingEnabled` and
  `SBMedusaMultitaskingEnabled`, reboot it, reinstall the app). The app remembers the last brush,
  so a test can fail because an earlier one left Stardust selected: `simctl uninstall` before you
  rerun a failure. Pick brushes with `showBrush` (`UITestHelpers.swift`), never by swiping "the
  last scroll view" (it can be the canvas).
- **Share** (1.9): `Features/Share` commits any pending shape / selection and saves before
  exporting. Instagram needs `LSApplicationQueriesSchemes` [instagram] and
  `NSPhotoLibraryAddUsageDescription` in `App/Info.plist`.
- **EditorView stack depth** (1.9 build 25): `EditorView`'s computed `some View` properties
  nest into one call chain of huge Debug-build stack frames. In 1.9 build 24 that overflowed
  the device's main-thread stack the moment the editor opened (simulators have a larger stack
  and all UI tests passed). Wrap heavy sub-trees in `Deferred { … }` (bottom of
  `EditorView.swift`) and, after any editor UI change, smoke-test on a real device:
  `xcrun devicectl device process launch --device <udid> --terminate-existing
  --environment-variables '{"SKETCH_OPEN":"1"}' com.tertiaryinfotech.sketchbookapp`, then
  confirm the process is alive and no new `Sketchbook-*.ips` appears under
  `devicectl device info files --domain-type systemCrashLogs`.
- **Canvas sizes** (1.11): `Models/CanvasSpec.swift` holds the New Sketch presets (by
  `CanvasCategory`), Custom Size units/DPI and `CustomCanvasStore` (My Sizes, UserDefaults).
  1 canvas point = 1 output pixel, and fills, layers and filters work on full-size images, so
  `CanvasLimits` caps a canvas by device memory (26 MP on 8 GB, 8192 px a side); never add a
  preset or path that skips `spec.problem`. Check big canvases with `CanvasSizeUITests`.
  `SketchDocument.dpi` (exports tag it; PDF pages are sized from it) and `maxLayers` (nil =
  `CanvasLimits.maxLayers(for:)`, about a third of device memory at 4 B/px, like Procreate).
  Every path that adds a layer must `guard ensureLayerRoom()` first. Custom Size number
  fields clamp only when editing ends (clamping per keystroke rewrites the number mid-typing).
- **Smudge** (1.11): a pixel tool, so a stroke bakes the active layer to raster (image +
  strokes → one image, like Alpha Lock), one undo step. `SmudgeRecognizer` on the ONE canvas
  (PencilKit's `drawingGestureRecognizer` is disabled while `toolMode == .smudge`; pinch-zoom
  and the Pencil-only policy still apply; a second touch within 0.35 s cancels the stroke).
  `SmudgeSession` (Drawing/SmudgeEngine.swift) smudges a premultiplied RGBA bitmap with soft
  dabs carrying paint; keep the per-dab maths in vDSP (Swift loops are ~10× slower in Debug)
  and dab spacing at 1–3 px (10% of the diameter printed a comb of stripes).
  `SmudgeDisplayView` sits inside the canvas and re-uploads only dirty 256² tiles; while it
  shows, `vm.smudgeHidesActive` hides the layer's own raster + strokes, and both swap back in
  the same run-loop turn (never both on screen: translucent paint would double up). Check
  with the DEBUG sheet `SIMCTL_CHILD_SMUDGE_SHEET_PATH=<png>` and `SmudgeUITests`.
- **UI-test pixel reads** (1.11): use `canvasBrightness` / `canvasPeakBrightness` /
  `canvasBrightFraction` (`UITestHelpers.swift`) after one `calibrateCanvasSampling(app,
  darkAt:)` on a point known to hold dark paint. A landscape screenshot is a raw PORTRAIT
  image on both the simulator and a real iPad, and the rotation direction differs, so never
  hard-code the mapping. Thin bands and sparse speckles need the peak / bright-fraction
  reads: a 5 pt average misses them.
- **Brush eraser** (1.11): the eraser can use any library brush (`vm.eraserBrush`, nil =
  Standard bitmap eraser that keeps strokes editable; persisted under `eraserBrush`, with its
  own `eraserBrushSettings`). The stroke is drawn with PencilKit's ink hidden while the live
  overlay shows the layers BELOW revealed through the stroke (`eraseBackdrop`, cached by a
  hash of those layers); on lift `CanvasView.commit` removes the stroke and hands it to
  `onEraseStrokes`, which bakes the layer to raster and cuts the stroke out with
  `.destinationOut` (`LayerCompositor.erase`), one undo step. Particle brushes erase the same
  way through `endSprinkle`. The stroke's alpha is the mask: a brush erases at its own
  opacity (Hard Airbrush, 0.65, takes about half) times the Eraser opacity slider, as in
  Procreate. Tap the active Eraser to open its brush library; touch and hold for the
  Standard / last brush. Check with `EraserBrushUITests`.
- **Undo pushes a detached drawing** (1.11): `updateUIView` hands the canvas
  `drawing.detached` (`PKDrawing(strokes:)`, a new identity), never the model value itself.
  An undo snapshot is an OLDER version of the drawing the canvas already holds; PencilKit
  merges the two and the undone strokes come back with the next stroke drawn. A detached
  drawing never compares `==`, so "did it change?" checks use `hasSameContent(as:)`
  (`activeDrawing`'s setter) and the coordinator's `pushedIn` (the model value last pushed
  in) stops a re-push. Check with `UndoRedrawUITests`.
- **Tutorials** (1.11): `Models/Tutorial.swift` holds the step-by-step lessons (Cute Panda)
  as shapes in a unit square; `SketchDocument.tutorial` (`TutorialProgress`) saves the step
  and is kept across undo / redo (progress is not an undo step). The editor shows the
  step's dashed guide (`TutorialGuideView`, zoom-synced with the other guides) and
  `TutorialCard`, which must stay OUTSIDE the canvas's double-tap view (inside it, every
  second quick tap on Next was taken as the zoom-reset double tap). Check with
  `TutorialUITests`.
- **Gradient fill** (1.11): the Fill tool has a style (`vm.fillStyle`: Solid / Linear /
  Radial, session only, never persisted: other fills and UI tests expect Solid on launch).
  A gradient uses the flood-fill region as its mask (`FloodFill.fillRegion` also returns the
  region's bounds; `GradientFill.patch`): a tap spans the region's bounding box, a drag aims
  it (linear start → end; radial centre → radius). It is pixels, so it goes into the layer's
  raster image; when the tap lands on the layer's own strokes (e.g. a vector-filled shape)
  the layer is baked first (image + strokes → one image, `placedShapes` cleared), or the
  strokes would hide it. Colours: current colour → `fillEndColor`, or a Gradient Library
  gradient (`fillGradientID`). Check with `GradientFillUITests`.
- **What you draw is what you get** (1.11 build 27): nothing about a stroke may change when the
  Pencil lifts. PencilKit's `.marker` and `.watercolor` inks MULTIPLY with the paint
  beneath once a stroke finishes (marker also drops to ~62% alpha): lavender over cream
  turned mauve on lift. `BrushType.tool` therefore gives every marker / watercolor brush
  PencilKit's opaque `.pen` ink at the width the old ink drew (`OpaqueInk`), so PencilKit
  draws it live with Pencil pressure and never replaces it on lift. The width is capped at
  the pen's 25.7 (Wet Blend's default 30 once went past it into the live pipeline and
  changed 3.8% on lift). Do NOT
  route plain brushes through the pipeline to fix looks: reassigning `canvas.drawing` on
  lift re-renders the canvas (the "jump"). For the same reason `broadScale` is 1 for every
  plain (`drawsDirect`) brush: they never grow past PencilKit's own width. Only effect
  brushes, Shape Snap and the brush eraser still go through the pipeline. Glow halos use
  pen ink too. Shape Snap defaults OFF (a pause at the end of a stroke turned it into a
  line); read it with `bool(forKey:)`, since a `-shapeSnap YES` launch argument is a
  string. `LiveStrokeUITests` holds Felt Tip, Acrylic (crossing earlier paint) and Wet
  Blend to 2%.
  Procreate avoids the problem by design: its Metal engine stamps dabs straight into the
  layer texture, so the live pixels are the final pixels. PencilKit renders a live preview
  and then a finished vector stroke, so with PencilKit the rule is: never replace a stroke.
- **Solid Colour** (Brush Settings, opt-in, default OFF): opaque `.pen` ink at full alpha
  (`vm.drawsSolidColour`, `solidPenWidth`), drawn directly by PencilKit with Pencil
  pressure, never replaced on lift. Codex's first version (main ee0aaa5) redrew a monoline
  through the live pipeline and replaced it on lift, which jumped and lost pressure.
- **Layer groups** (1.11 build 27): `LayerGroup` (nested via `parentID`) on `Page.groups`;
  `Layer.groupID` is the innermost group; the layer array stays flat and
  `Page.normalizeGroups()` keeps each group contiguous, prunes empty groups and migrates the
  old `groupName` labels. Rendering reads `document.resolvedLayers` (group visibility and
  opacity folded in, same indices); never render `document.layers` directly. The panel is
  `vm.layerTreeRows` with drag and drop (`LayerRowDropDelegate`: top/bottom 30% of a row
  reorders, the middle groups with a layer or drops into a group; `vm.dropLayerRow`).
  Codex's parent/child sublayers (main ee0aaa5, `Layer.parentID`) were replaced by groups
  in the merge; `normalizeGroups()` turns any saved parent + sublayers into a group.
- **Shape gradients** (1.11 build 27): the shape tool's Fill has Solid / Linear / Radial; a gradient
  is pixels inside `ShapeFactory.path(for:)` with the outline kept as a vector stroke
  (`fillShapeWithGradient`), and the Fill tool's gradient tap inside a placed shape fills
  the shape's exact outline. The preview uses the same axis (`gradientAxis`).
- After adding new Swift files, re-run `xcodegen generate` (sources are globbed at
  generation time).

## Follow-ups / future work

See **[ROADMAP.md](ROADMAP.md)** for the tracked backlog. **1.9** (build 24) adds gradients,
more adjustments and sharing. **1.5** fixed the
layer/zoom registration, dark-mode adjustment wipe, pull-to-flip/create pages, and shipped
vector-shape colour fills, layer thumbnails and the fill colour dialog. Update ROADMAP.md
as items are completed or added.

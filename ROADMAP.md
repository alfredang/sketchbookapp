# Sketchbook Studio — Roadmap & Follow-ups

Tracking known issues and planned work. Items are ordered by priority. Tackle the
**P0 multi-page data-loss bug** first, ideally in the **1.3** update (after 1.2 is
approved on the App Store).

## P0 — Known bugs

### Multi-page: page content is lost when navigating between pages
- **Symptom:** Draw on page 1, add/flip to page 2, return to page 1 → page 1 is blank.
  The stroke that was visible is gone. This is **data loss**.
- **Scope:** Pre-existing since **v1.1** (verified: the live 1.1 build and the committed
  HEAD both reproduce it). It is *not* caused by the 1.2 drawing fixes, and the 1.2 fixes
  do not address it.
- **Where:** [Sketchbook/Drawing/CanvasView.swift](Sketchbook/Drawing/CanvasView.swift),
  [Sketchbook/Features/Editor/EditorView.swift](Sketchbook/Features/Editor/EditorView.swift)
  (`layerView` / `ForEach(... id: \.element.id)`),
  [Sketchbook/Features/Editor/EditorViewModel.swift](Sketchbook/Features/Editor/EditorViewModel.swift)
  (`goToPage` / `flushActiveDrawing` / `activeDrawing`).
- **Likely cause (to confirm):** the active layer's live `PKCanvasView` drawing is not
  reliably committed back into the page model before the page switches, and/or the
  per-page `CanvasView` (keyed by layer id) is torn down/recreated without restoring the
  page's stored `PKDrawing`. Investigate the commit-vs-page-switch ordering and whether the
  canvas reloads the new page's drawing on switch.
- **Definition of done:**
  - Drawing on any page persists across navigation, save/reload, and app relaunch.
  - `testMultiPage` asserts **page content** (e.g. the stroke is present/absent), not just
    the page indicator label — the current test passes while content is lost.

## P1 — Quality / UX

- **Brush eraser follow-ups (1.11).** Erasing bakes the layer to raster and runs the PNG
  encode on the main thread (as Smudge and Alpha Lock do): measure on big canvases on a
  device. Erasing a vector shape flattens it, so its shape record (fill hit-testing) is
  dropped. Smudge with any brush is still to do (see Smudge follow-ups).

- **Smudge follow-ups (1.11).** Smudge uses a soft round tip only: add textured tips
  (smudge with any brush, as Procreate does), pressure → size, and mirrored dabs for
  Symmetry. The PNG encode on lift is synchronous (as Alpha Lock's is); measure it on
  large canvases on a device and move it off the main thread if it hitches.

- **Brush-size label is nominal.** The size slider value is mapped onto each brush's own
  size range (`BrushType.nativeSizeRange`, 1.8), so the `"NN pt"` label is not the literal
  point width.
  Either show the resolved width per brush or relabel the control (e.g. a 1–100% scale).
  See `BrushType.tool(color:width:)` in
  [Sketchbook/Models/BrushType.swift](Sketchbook/Models/BrushType.swift).
- **Undo memory.** Undo/redo stores full `SketchDocument` snapshots (capped at 30) in
  [EditorViewModel.swift](Sketchbook/Features/Editor/EditorViewModel.swift). For large
  multi-layer documents with raster data this can be heavy — consider per-layer or diff
  snapshots, or capping by total bytes.
- **System vs in-app undo.** The toolbar Undo now uses the document-level stack; the
  three-finger system-undo still drives PencilKit's own `undoManager`. Reconcile so both
  behave consistently.
- **Persist the default brush size** (currently a hard-coded `EditorViewModel.defaultBrushSize = 20`)
  as a Settings preference, alongside the existing default-brush / finger-drawing settings.

## P2 — Future features (ideas)

- ~~**Vector shapes**~~ — ✅ shipped: 1.3 (rect/circle/triangle/line) + 1.4 (diamond,
  star, pentagon, hexagon, arrow, heart).
- ~~**Fill vector shapes with color**~~ — ✅ shipped in 1.4: the fill tool hit-tests
  placed vector shapes (records kept per layer in `Layer.placedShapes`) and regenerates
  a crisp vector fill; taps elsewhere still raster flood-fill. Known limitation: the
  shape record survives even if the shape's strokes are later erased/lasso-deleted, so
  a tap there still "fills" the ghost shape.
- Stardust brush (1.4) is stamped via an overlay, so it doesn't work while zoomed
  (zoom is reset on select, like fill/shape modes) — consider mapping through
  PencilKit's zoomScale so overlay tools work zoomed-in.
- Adjustments (1.4) bake the active layer's strokes into a raster image on Apply
  (same as filters) — layer becomes non-editable ink afterwards.
- ~~Stroke stabilization / smoothing options~~ — shipped in 1.8 (Stroke Smoothing).
- Export to PDF (multi-page) and per-page PNG.
- ~~Selection transform (move/scale/rotate) beyond PencilKit's lasso~~ — shipped in 1.8.
- ~~Brush customization (opacity / texture) UI~~ — 1.8 Brush Settings (size range, opacity,
  smoothing, taper, particle spacing/scatter/jitter); textures still open.

---
_Last updated alongside the 1.2 (build 11) submission._

## 1.7 — Brush library, layers, Moonlit Night (in progress)

Shipped in this build (original implementations; no third-party brush assets):
- **Brush library**: ~170 brushes in 20 categories (Sparkles, Sketching, Inking, …,
  Touch-ups), data-driven in `BrushType`. Behaviour beyond PencilKit's 7 inks comes from
  `StrokeEffects` (glow, strands, sketchy, outline, shadow, dashed, rainbow, jagged,
  sprinkle trails) and `StampEngine` particle brushes (stars, hearts, glitter, spray,
  leaves, rain, snow, bubbles, …). Shipped brush ids are persisted — never rename them.
- **Layers**: 17 blend modes, opacity slider, clipping masks, Merge Down, Clear Layer
  (Layer Options sheet).
- **Adjustments**: Opacity, Curves, Perspective Blur, Glitch, Liquify, Gradient Map presets.
- **Moonlit Night** template + outline, and a seeded layered sample document.
- **Studio layout**: Gallery/Actions/Adjust/Select/Transform left; tools + colour right;
  size/opacity sidebar with undo/redo on the canvas edge.

Follow-ups:
- ~~**Alpha Lock** per layer~~ — shipped in 1.8.
- Particle (stamp) brushes reset zoom on select, like Stardust before them.
- Stroke effects are applied when the stroke ends (PencilKit appends the stroke after
  `canvasViewDidEndUsingTool`, hence `Coordinator.pendingToolStroke`) — the live stroke
  shows the plain ink until release.
- Particle strokes are built with distance-based `timeOffset`s (`StampEngine.solid`):
  PencilKit's pen thins ink for fast (1/240 s) point spacing, which made dots/stamps
  near-invisible. Keep that when adding shapes.
- Debug-only brush contact sheet: launch with `SIMCTL_CHILD_BRUSH_SHEET_PATH=<png>`.

## 1.11 build 27 — What you draw is what you get, layer groups (submitted 18 Dec 2026)

- [x] Strokes no longer change on lift: marker and watercolor brushes paint with
  PencilKit's opaque pen ink (Pencil pressure, nothing replaced on lift). Shape Snap now
  defaults off.
- [x] Hierarchical layer groups: nested groups, collapse, group visibility / opacity,
  grouping and reordering by drag and drop.
- [x] Gradient fill for shapes (shape tool Fill style; Fill tool gradient tap on a shape).
- [ ] Black fringe seen after erasing with the Acrylic eraser brush (18 Dec, Layer 2 of
  the sunset sketch): find how black paint got into the layer.
- [ ] Verify on iPad with Apple Pencil (pressure, lift) and the layer drag and drop.
- [x] Merged main ee0aaa5 (Codex): new colour disc and history kept; Solid Colour kept as an
  opt-in that draws opaque pen ink directly (no jump); Codex sublayers and ShapeGradient
  replaced by layer groups and the build 27 shape gradient.
- [x] Plain brushes no longer broaden past PencilKit's width (the broadened stroke was
  swapped in on lift: a jump at the top of the size slider). Largest plain-brush sizes
  are smaller as a result.
- [ ] Idea: a Metal raster brush engine (dabs stamped into the layer texture, like
  Procreate) would let large brushes and effects draw with no lift-time replacement.
- [ ] Marker / watercolor brushes are capped at the pen ink's widest (25.7): Wet Blend's
  default 30 draws ~15% narrower than before. A wider opaque ink without a lift-time
  replacement would need a different approach.
- [ ] iPhone simulator UI tests (BrushLibrary Magic Wand, Smudge, UndoRedraw, V14 five
  pages) fail on brightness thresholds: at iPhone fit zoom the strokes are thin. Same on
  f2e973a; they pass on iPad. Recalibrate for iPhone.

## 1.11 — Gradient fill, tutorials, undo fix (build 27 submitted 18 Dec 2026, replaced in review by build 28 with the main merge: Solid Colour, colour Disc)

- **Gradient fill** — Fill tool → tap again → Solid / Linear / Radial. Two colours (From /
  To, swap) or a Gradient Library gradient. Tap an area or shape to fill it (top → bottom,
  or from its centre); drag across it to aim the gradient. One undo step.
  `GradientFill`, `FillOptionsView`, `GradientFillUITests`.
- **Tutorials** — step-by-step lessons from the gallery (Cute Panda, 10 steps with colours).
- **Undo fix** — strokes removed by undo no longer come back with the next stroke.

Follow-ups:
- A gradient on an area covered by the layer's own strokes bakes that layer to raster
  (strokes no longer individually editable).
- The Shape tool's own "Fill shape" option is still solid only; Colour Drop is solid only.
- No live gradient preview while dragging, only the aim line.

## 1.10 — Live strokes, Pressure and Smoothing

- **Live stroke rendering** — `StrokeCaptureRecognizer` records raw touch samples; the editor's
  `LiveStrokePipeline` runs Pen Feel, StreamLine, brush dynamics and effects on them every
  frame into an overlay while PencilKit's ink is hidden; the lift commits that exact output.
  The DEBUG probe (`LiveStrokeUITests`) measures 0 changed pixels on lift (was up to 4,305).
- **Pen Feel** — pressure curve, Stabilization, Motion Filtering (+ Expression), Pressure
  Smoothing, touch undo gestures toggle (Actions → Pressure and Smoothing, Settings → Drawing).
- **Cast to Screen** (`Features/Cast`) — scan the QR (or type the code) shown by the Sketchbook
  Cast viewer (web: alfredang.github.io/sketchbook-cast; Mac/Windows Electron app, repo
  `desktop/sketchbook-cast`). `CastSession` writes to Firebase RTDB `cast/<CODE>` over REST
  (edtools-whiteboard-asia, rules in the whiteboard repo's `database.rules.json`): heartbeat,
  live stroke points at ~12 Hz from the capture recognizer, and a debounced JPEG of the page.
  `CastUITests` plays the screen (`TEST_RUNNER_CAST_CODE=<code>` joins a real viewer).
  Follow-ups: the Android sender, signed/notarised desktop installers, page-flip animation on
  the viewer, a laser-pointer mode.
- Follow-ups: a brush cursor outline, right-hand interface option, live preview of the mirror
  for pencil / crayon / watercolor with symmetry on, and an incremental overlay renderer if
  very long strokes lag on older iPads.

## 1.9 — Gradients, filters, sharing (build 24)

- **Stable textured strokes** — Shape Snap, Selection transforms and stroke effects rebuild
  points through `PKStroke.rebuilt(ink:points:…)`. For pencil / crayon / watercolor ink it
  compensates for the hidden texture state `PKStrokePoint(...)` drops (size × 1.4,
  opacity × 0.92, measured with the stroke probe), so a snapped 6B line no longer thins.
- **Gradient library** (`SketchGradient`, `GradientLibrary`; custom gradients in
  UserDefaults `customGradients.v1`) — 16 presets, gradient editor (add / drag / delete
  points, colour picker), used by Gradient Map and the new Gradient Fill
  (linear / radial / angular, artwork-only or whole layer).
- **Adjustments** (`AdjustmentEngine`) — mode pickers per adjustment; Noise types, Bloom,
  Glitch types, Halftone styles, Chromatic Aberration modes, Liquify modes, Clone, Colour
  Balance tone ranges, Curves channels. Each has a subtitle; hold the preview to compare.
  Debug contact sheet: `SIMCTL_CHILD_ADJUST_SHEET_PATH=<png>`.
- **Share** (`Features/Share`) — Instagram (save to Photos, open
  `instagram://library?LocalIdentifier=`; falls back to the share sheet), PNG, JPEG,
  PDF (all pages), time-lapse MP4 (30 s or full length) from the Replay timeline.
- **Sidebar** — titled Size / Opacity, drag bubble preview, Eyedropper button.
- **iPad top bar** — brush size dropdown replaces the duplicate Layers button.

Known limitations / follow-ups:
- With the iPad side panel open in **portrait**, the top bar scrolls and the colour
  button can sit off-screen (landscape fits).
- Liquify is a whole-canvas parametric warp, not brush-driven push/pull.
- Instagram hand-off opens Instagram's library picker; posting to Stories directly
  (pasteboard API with a Facebook App ID) is not implemented.
- Time-lapse length is driven by stroke count (Replay events), not real drawing time.

## 1.8 — Studio tools (build 23, submitted)

Shipped in this build (all original implementations; generic feature names):
- **Shape Snap** — hold the tool still for ~0.45 s before lifting and the finished stroke
  is replaced by a clean line, arc, circle, ellipse, triangle, rectangle, square or
  polygon in the same ink, colour and width (one undo step). `ShapeRecognizer` (fit) +
  `StrokeProcessing.snap/endHoldDuration`; toggle in the overflow menu.
- **Stroke Smoothing** — per-brush 0–100 % (binomial smoothing with pinned endpoints,
  pressure/width preserved) plus optional taper; category defaults (inking 45 %,
  calligraphy 55 %). `StrokeProcessing.smooth`.
- **Brush dynamics** (Procreate Brush Studio model) — every brush has its own size range
  (Max/Min Size) and Pressure → Size/Opacity, Speed → Size/Opacity, size/opacity Jitter,
  taper and StreamLine defaults (`BrushDynamics`, `BrushType+Dynamics.swift`), applied on
  lift by `BrushDynamicsEngine` after smoothing and before effects. Fixes the pens all
  looking alike (Studio / Gel / Brush Pen were the same `.pen` ink at the same width).
  Pencil grades 2H–6B use real point widths (2.5–9.5 pt; `.pencil` ink's minimum is
  2.4 pt) and darker graphite; previews render the real pencil ink on a paper chip.
  Pencil, crayon and watercolor strokes skip smoothing and dynamics
  (`PKInk.keepsNativePoints`): rebuilding their points through `PKStrokePoint(...)` drops
  PencilKit's hidden texture state and made a 6B line ~60% lighter after lift.
  Monoline, Technical Pen and Fineliner moved to `.pen` ink (`.monoline` renders faint
  grey at hairline widths and caps its width). Previews draw a pressure/speed-varying
  stroke through the same engine.
- **Brush Settings** sheet — size range, opacity, smoothing, taper, Pressure → Size /
  Opacity, Speed → Size, and spacing /
  scatter / size jitter for particle brushes; saved per brush id (`BrushSettingsStore`,
  UserDefaults `brushSettings.v1`), "Custom" badge, Reset.
- **Eyedropper** — touch-and-hold the canvas (when finger drawing is off) or long-press /
  menu on the sidebar modify square; loupe ring; samples the composited artwork via
  `LayerCompositor` (`ColorSampler`).
- **Colour panel** — Disc, Classic, Harmony (complementary / split / analogous /
  triadic / tetradic), Value (HSB, RGB, hex) and Palettes (built-in + user palettes in
  UserDefaults `userPalettes.v1`), recent colours row. `ColorPanel.swift`.
- **Colour Drop** — drag the colour button onto the canvas to flood-fill (own undo step).
- **Layers** — Alpha Lock, Fill Reference (layer used as the fill boundary), Duplicate.
- **Selection** — Freehand / Rectangle / Ellipse + Invert; move, scale, rotate;
  Transform modes Freeform / Uniform / Distort; Flip H/V; Rotate 45°.
- **Replay** (Actions → Replay) — progressive reveal by stroke creation time, play /
  pause, scrubber, 0.5–4× speed.
- **Text** (Actions → Add Text) — text layers stored as an image layer plus their
  editable source (`TextLayerInfo`): font, size, bold, colour, move.

Known limitations / follow-ups:
- Shape Snap replaces the stroke on lift; there is no live preview while holding.
- **Alpha Lock bakes the layer to raster** (painting is composited source-atop into the
  layer image), so the layer's vector strokes are no longer individually editable.
- Selection transforms drop the layer's `placedShapes` records, so tapping an earlier
  vector shape with Fill falls back to a raster flood fill.
- Selection replaces PencilKit's lasso (no system Cut/Copy callout).
- Raster distort uses `CIPerspectiveTransform`; stroke distort maps each point. The
  live Distort preview is a projected bitmap, so strokes look soft/thick until applied.
- Replay ignores clipping masks; raster content without a timestamp appears at the start.
- Layer groups remain the earlier name-based grouping (not expanded in 1.8).
- Text layers are full-canvas images; editing re-renders the image.
- Particle/stamp brushes are not smoothed or snapped.
- Brush dynamics apply on lift: while drawing, the live stroke is PencilKit's own ink
  (e.g. a Gel Pen line shows pressure variation until the Pencil lifts). No tilt → size
  mapping beyond what PencilKit's pencil/crayon inks do natively.
- The Size options popover (sidebar square) now stays a popover on iPhone
  (`presentationCompactAdaptation(.popover)`) instead of becoming a sheet.
- User palettes created by UI tests persist in the simulator's UserDefaults.
- Debug-only stroke lab: launch with `SIMCTL_CHILD_STROKE_LAB_PATH=<png>` to render the
  Shape Snap / smoothing sheet (UI tests can only verify the Line snap).

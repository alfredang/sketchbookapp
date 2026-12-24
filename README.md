# LahLah Sketch

A natural drawing studio for **iPad & iPhone** — sketch with pressure-sensitive brushes and Apple Pencil (or finger), work in **multi-page** sketchbooks and layers, trace reference photos, use symmetry and rulers, fill with color, apply filter effects, and bring your art into the real world with **AR**. Everything syncs to your personal **iCloud**.

![LahLah Sketch — editor with the iPad side panel](screenshot.png)

[![Platform](https://img.shields.io/badge/platform-iPadOS%20%7C%20iOS%2017%2B-blue.svg)](https://www.apple.com/ipados/)
[![Swift](https://img.shields.io/badge/Swift-5-orange.svg)](https://swift.org)
[![UI](https://img.shields.io/badge/UI-SwiftUI-brightgreen.svg)](https://developer.apple.com/xcode/swiftui/)
[![Drawing](https://img.shields.io/badge/engine-PencilKit-purple.svg)](https://developer.apple.com/documentation/pencilkit)
[![AR](https://img.shields.io/badge/AR-RealityKit-red.svg)](https://developer.apple.com/augmented-reality/realitykit/)
[![License](https://img.shields.io/badge/license-MIT-lightgrey.svg)](#license)

## Features

| Feature | How it works |
|---------|--------------|
| ✏️ **Brush library** | Search 344 presets by name or set. Classic has 155 brushes and Studio has 189 across 19 sets. Tap Brushes → Grunge for 14 textured brushes including Worn Linen and Screen Press. |
| 🖋️ **Brush dynamics** | Every brush has its own size range and response to **Apple Pencil pressure** and **stroke speed** (plus jitter, taper and StreamLine), so Studio Pen, Gel Pen, Brush Pen, Technical Pen, Monoline and Fountain Pen each draw a distinct line |
| 📺 **Cast to Screen** | Scan the QR code on a Mac or PC running Sketchbook Cast and every stroke shows on the big screen as you draw: made for trainers and classrooms. Get the screen app for [Mac](https://github.com/alfredang/sketchbook-cast/releases/latest/download/Sketchbook-Cast-mac.dmg) or [Windows](https://github.com/alfredang/sketchbook-cast/releases/latest/download/Sketchbook-Cast-Setup.exe), or use the [web viewer](https://alfredang.github.io/sketchbook-cast/) |
| ✍️ **Pressure and Smoothing** | Procreate-style Apple Pencil pressure curve (up to 6 points), Stabilization, Motion Filtering + Expression and Pressure Smoothing; strokes render live, so what you draw is what you keep |
| 🎛️ **Brush Studio** | Open Brushes → Brush Settings. The iPad layout keeps controls and an independent Drawing Pad side by side. Choose Done to save or Cancel to discard edits. Properties includes reset. About this brush includes named presets and JSON transfer. |
| 🖌️ **Stroke controls** | Spacing, spacing jitter, lateral and linear jitter, fall off, stabilisation, pressure, tilt, taper, tip, grain, flow, colour and speed. Wet Mix simulates transparency and paint depletion. Materials simulates metallic highlights in 2D. Particle and Solid Colour modes show their applicable controls. |
| **Smooth Circles** | Enabled by default in Actions → Prefs. Draw a circle or oval in one stroke, return to the start and lift. To constrain an oval to a perfect circle, hold the end until it snaps and touch the canvas with another finger. Undo removes the corrected stroke. Turn this off for freehand loops. |
| 🔵 **Shape Snap** | Off by default (Actions → Prefs). Hold at the end of a stroke and it snaps to a clean line, arc, circle, ellipse, rectangle, triangle or polygon |
| ✒️ **Pencil grades** | Graphite 2H · H · HB · 2B · 4B · 6B — from a fine grey line to a broad black one, with real-ink previews; pencil, crayon and watercolor strokes keep exactly the line you drew |
| 📄 **Multi-page sketchbooks** | Many pages per sketchbook — pull firmly past the top/bottom edge to flip (past the last page creates a new one), add before/after, clear or delete |
| 🗒️ **Pages sidebar** | On iPad choose Pages → Show Pages to see live thumbnails — tap to jump, drag to reorder, trash to delete |
| 🔷 **Vector shapes** | Rectangle, circle, triangle, line, diamond, star, pentagon, hexagon, arrow & heart — drag out, rotate/resize/flip with handles, optional solid or gradient fill |
| 📐 **Canvas sizes** | Procreate-style New Sketch sizes: Screen Size, print sizes at 300 DPI (A5–A3, Letter, Legal, Tabloid, photo, comic page), social (Instagram, Story, YouTube thumbnail, Pinterest), video (HD to 4K Cinema) and large canvases up to 5000 × 5000 px. **Custom Size** in px, in, cm or mm at any DPI, kept under My Sizes; portrait/landscape and paper colours |
| 🔍 **Pinch to zoom** | Two-finger pinch (1×–5×) — **all layers zoom & pan together**; use Fit to Canvas to reset |
| 🤌 **Quick gestures** | Two-finger tap = undo, three-finger tap = redo (Procreate-style) |
| **Actions** | Open the wrench for Add, Canvas, Share, Video, Prefs and Help. Cut and Copy use the selection or active layer. Copy Canvas combines visible artwork. Paste adds a new image layer. |
| 📱 **iPad workspace** | New iPad sketches default to iPad Workspace for a landscape fit. In landscape, Gallery, Actions, Adjustments, Share, Pages and Quick Tools are in the left panel above the size and opacity sliders, Undo and Redo; the painting tools, Layers, Colour, Select and Transform are in the right panel. Every dialog has the same design and opens beside its panel without resizing or moving the page. Tap the canvas to close it without marking the page. In portrait the tools are in a top bar, and the right rail offers Fit, Ruler and Quick Tools. The editor remembers the last drawing brush, grade, size and opacity across sketches. |
| 📏 **Size & opacity** | Size / Opacity sidebar on the canvas edge with a live size and opacity preview and an Eyedropper button; iPad size presets are in Actions → Prefs |
| 🎨 **Colour panel** | Disc (wide hue ring, previous / current colour, clearable History, palette strip), Classic, Harmony, Value (HSB / RGB / hex), 14 built-in palettes, custom palettes, recent colours, Colour Drop and an eyedropper with loupe. Each sketch uses an **sRGB or Display P3** colour profile (New Sketch or Colours → Value), and the Disc follows the Light / Dark / System appearance |
| **My Palettes** | Use **Import** for a .swatches file or image, or **From Photo** to extract up to 14 colours on device. Open **…** beside any palette to duplicate it, share a .swatches file or send hex codes. Imports work from Files and iCloud Drive (.swatches, a renamed ZIP, an extracted Swatches.json or its folder). Each swatch keeps its sRGB or Display P3 profile; empty slots and opacity are not retained. Deleting a palette or swatch asks first. |
| 🪣 **Color fill** | Tap-again colour dialog on the fill tool; vector-fills placed shapes, scanline flood-fill everywhere else (template lines never fence fills) |
| 🐼 **Tutorials** | Gallery → Tutorials offers Cute Panda and Panda Hugging Bamboo. Follow the dashed guides, tap the step preview for the finished reference and reopen your sketch to resume. |
| 🧽 **Eraser** | Hold Eraser to use the current drawing brush with independent eraser size and opacity. At 100% opacity every eraser brush clears ink and pixels with a solid round tip and flattens the active layer on contact with paint. Lower opacity for brush texture. Undo restores the editable layer. Tap the active eraser for Editable Ink Only or a textured library brush. |
| 👆 **Smudge** | Drag paint around like a wet finger, with adjustable size and strength (soft blend to full pull); one undo step per stroke |
| 🪢 **Selection & Transform** | Freehand / Rectangle / Ellipse selection with Invert; move, scale, rotate; Freeform / Uniform / Distort, flip, rotate 45° |
| ↩️ **Undo / Redo** | Unified document timeline — strokes, fills, shapes, adjustments, page & layer edits. Sidebar Undo and Redo on iPad, two-finger tap (or one-finger double-tap even with finger drawing on) to undo, three-finger tap to redo, and Apple Pencil double-tap to undo (or switch to the eraser) |
| 🎚️ **Adjustments** | Tap the wand beside Actions for a grouped menu. Hold the preview to compare and tap Apply to make one undoable change. Options include HSB, Colour Balance, Curves, Gradient Map, Gradient Fill, Gaussian / Motion / Perspective Blur, Noise (Grain / Clouds / Billows / Ridges), Sharpen, Bloom, Glitch, Halftone, Chromatic Aberration, Liquify (Twirl / Pinch / Expand / Crystals / Vortex), Clone and Opacity |
| 🌈 **Gradient library** | 16 built-in gradients plus your own: tap the bar to add colour points, drag to move them, save to the library; used by Gradient Map, Gradient Fill (linear / radial / angular) and gradient-filled shapes |
| 📤 **Share** | Post the artwork or a time-lapse video to **Instagram**, or share PNG, JPEG, a PDF of all pages, or a 30 s / full-length time-lapse MP4 |
| 🎨 **Filter effects** | Mono, Sepia, Vibrant, Invert, Comic, Soft Blur |
| 🖌️ **Painting styles** | Oil, Watercolor, Pointillism, Mosaic (Core Image) |
| 🗂️ **Layers** | New layers appear directly above the selected layer. The half-circle beside Search switches between artwork and black-and-white previews. White reveals and black hides. Live thumbnails, add / duplicate / reorder / lock / hide / rename, **17 blend modes**, opacity, clipping masks, **Alpha Lock**, Fill Reference, Merge Down, **nested layer groups** (drag a layer onto another to group, drag in or out to rearrange; collapse, hide or set a group's opacity) |
| 🔤 **Text** | Text layers with font, size, weight and colour — drag to place, edit later |
| ▶️ **Replay** | Play back how a page was drawn, stroke by stroke, at 0.5×–4× |
| 🖼️ **Insert images** | Add photos or files as artwork layers (Procreate-style Add) |
| 📐 **Drawing guides** | Ruler, 1/2/3-point **perspective**, isometric & grid overlays |
| 🔁 **Symmetry guides** | Vertical, Horizontal & 4-way (kaleidoscope) live mirroring |
| ✍️ **Pencil or finger** | iPad defaults to Apple Pencil drawing (fingers pan/zoom/undo) with a one-tap finger-drawing toggle; iPhone draws with fingers; palm rejection while stroking |
| 💾 **Autosave** | Saves seconds after every change and when the app backgrounds |
| 🔒 **Orientation lock** | Pin the current orientation so the canvas won't rotate while you draw |
| 📄 **Templates** | Blank, **Ring File**, Ruled, Grid, Dot Grid, Isometric, Storyboard, Music Staff, **Moonlit Night** (colour + outline) |
| 🖼️ **Learn by tracing** | Import a photo as an adjustable-opacity reference overlay |
| ⭐ **Favorites** | Star sketches; favorites sort to the top |
| ⚙️ **Settings** | Light / Dark / System theme, tool & new-sketch defaults |
| ☁️ **iCloud storage** | Sketches saved to your personal iCloud Documents container (local fallback) |
| 🪄 **Sketch → AR** | Place your flattened artwork onto a real surface with RealityKit |

## Tech Stack

- **SwiftUI** — app shell, gallery, editor UI, panels
- **PencilKit** — drawing canvas, ink/brush tools, eraser, ruler, palm rejection
- **Core Image** — filter effects
- **Core Graphics** — flood fill, page-template rendering, layer compositing
- **RealityKit + ARKit** — sketch-to-AR placement
- **iCloud Documents (FileManager ubiquity container)** — cross-device sync
- **PhotosUI** — reference-image import
- **XcodeGen** — project generation from `project.yml`

## Architecture

```
Sketchbook/
├── App/            SketchbookApp (entry), Info.plist, entitlements
├── Theme/          Brand tokens (Theme.swift), color-hex helpers
├── Models/         SketchDocument (multi-page), Page, Layer, BrushType (+Dynamics),
│                   BrushSettings, PenFeel, CanvasSpec (canvas sizes + limits), Template
├── Store/          DocumentStore — iCloud + local persistence
├── Drawing/        CanvasView (PencilKit), LiveStroke, BrushDynamics, StrokeProcessing,
│                   StrokeEffects, StampEngine, SmudgeEngine + SmudgeInput, ShapeRecognizer,
│                   SelectionEngine, SymmetryEngine, FloodFill, FilterEngine, AdjustmentEngine,
│                   TemplateRenderer, LayerCompositor, ColorSampler
├── AR/             ARSketchView / ARSketchScreen (RealityKit)
└── Features/
    ├── Gallery/    Browse, new-sketch sheet, duplicate, delete
    ├── Editor/     EditorView, EditorViewModel (+Selection, +Studio, +Smudge), toolbar panels,
    │               BrushSettingsView, ColorPanel, SelectionOverlay, ReplayView, TextLayerSheet
    ├── Share/      Share menu + exporter (PNG / JPEG / PDF / Instagram)
    ├── Cast/       Cast to Screen (live stream to the sketchbook-cast viewer)
    ├── Settings/   Settings, Pressure and Smoothing (Pen Feel)
    └── About/      About + Feedback tabs (Tertiary Infotech house style)
```

Each sketch is a JSON `.sketch` document — a sketchbook of one or more **pages**, each with its own
layer stack (layers store serialized `PKDrawing` data + optional raster images). The editor keeps
**one persistent `PKCanvasView`** for the active layer; inactive layers are composited to images and
stacked in z-order, mirroring the canvas's live zoom/offset so every layer stays in register at any
zoom. All `PKDrawing` rasterisation runs under light traits (Dark Mode inverts PencilKit ink).
Brushes are data-driven `BrushType`s. Plain brushes (pens, pencils, markers, charcoal, pastels)
draw directly with PencilKit's native ink, so pressure and tilt come from Apple Pencil and the
stroke is never replaced on lift. Effect brushes (glow, bristles, sparkle trails …) run the
stroke pipeline (Pen Feel pressure curve and stabilization, StreamLine smoothing, per-brush
dynamics, brush effects) on the raw touch samples every frame and show the result in a live
overlay; on lift the same result is committed in one undo step. Particle brushes are stamped by
`StampEngine`. The Smudge tool works on pixels: a stroke bakes the active layer to one image and
drags its paint with soft dabs (`SmudgeEngine`, vDSP), shown live in a tiled view inside the canvas.
Pencil, crayon and watercolor strokes are never rebuilt (PencilKit's hidden per-point texture
state would be lost and the line would thin), so they keep PencilKit's own pressure, tilt and grain.
Symmetry mirrors freshly drawn strokes on commit. Color fill vector-fills placed shapes or
flood-fills a rasterised artwork snapshot. Documents written before multi-page support migrate
automatically.

## Getting Started

Requirements: **Xcode 16+** (iOS 26 SDK), an iPad or iPad Simulator (iPadOS 17+), and
[XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```bash
git clone https://github.com/alfredang/lahlahsketchapp.git
cd lahlahsketchapp
xcodegen generate            # produces Sketchbook.xcodeproj from project.yml
open Sketchbook.xcodeproj     # then Run on an iPad / simulator
```

Or build from the command line:

```bash
xcodebuild -project Sketchbook.xcodeproj -scheme Sketchbook \
  -sdk iphonesimulator -destination 'platform=iOS Simulator,name=iPad Pro 11-inch (M5)' \
  build
```

> iCloud and AR require running on a real device with a signing team. In the Simulator the app
> automatically falls back to local on-device storage, and AR shows a camera-preview placement.

## Roadmap

- Animated/looping AR placement and export to USDZ
- Custom brush textures (shape / grain) and tilt dynamics
- Per-page export (PDF)
- Shared iCloud sketchbooks

See [CHANGELOG.md](CHANGELOG.md) for release notes and [ROADMAP.md](ROADMAP.md) for the tracked backlog.

## License

MIT © Tertiary Infotech Academy Pte Ltd

# Sketchbook Studio change requests

## Implemented, awaiting iPad testing

Tick each item after verifying it on the device.

- [ ] (#27) Add Redo immediately to the right of Undo in the iPad’s top toolbar. Keep both available when the brush toolbar is hidden. Verify that Redo restores the last undone action.

- [ ] (#28) Press and hold Eraser to start erasing immediately with the current drawing brush and its texture, skipping the extra menu tap. Keep single-tap activation and tap again for the brush library. Verify that size and opacity work consistently across strokes, fills and imported photos on the selected layer only. Keep the Standard Eraser available for editable strokes.

- [ ] (#29) Offer 180 original Studio presets across all 18 Procreate 5.4 brush categories alongside Classic. Verify that each set offers ten presets for drawing and erasing, with previews and saved selections. Compare stroke texture, size, opacity and Apple Pencil response on iPad.

- [ ] (#30) Add an Eyedropper beside the hex code in every Colour panel mode. Verify that sampling updates the swatch, hex code and recent colours, and that tapping the active button cancels sampling on iPad.

- [ ] (#31) Highlight the active base colour across Classic and Studio brushes. Check the current swatch, Recent, Harmony, palettes and fill swatches. Verify that opacity and multicolour effects leave the selected base colour highlighted.

- [ ] (#32) Increase the maximum nominal diameter by 25%, easing in over the top fifth of the full range. Compare Wet Blend at sizes 20, 48 and 60 at the same zoom and pressure.

- [ ] (#33) Offer Full ink opacity in Brush Settings for presets with reduced opacity. Check that Wet Blend keeps its original 60% multiplier by default and that enabling the option bypasses it while retaining texture and slider control.

- [ ] (#34) Scale the Brush Settings preview with size and opacity. Verify that the diameter label follows the current settings. Library thumbnails remain reference samples.

- [ ] (#35) Apply minimum and maximum size settings to all 77 stamp brushes. Check that setting both limits to the same value fixes the size across the slider.

- [ ] (#36) Use the same stamp diameter for the sidebar and the canvas. Check Studio stamps at different zoom levels. Individual particles can vary with jitter and scatter.

- [ ] (#38) Expand the built-in colour library from 7 to 14 palettes. Verify that the seven new palettes appear after Greys, tapping a swatch highlights it, and saved custom palettes remain available.

- [ ] (#39) Duplicate built-in and custom palettes into My Palettes. Verify that editing a copy leaves its source untouched.

- [ ] (#40) Import a Procreate .swatches file from Files. Test a palette with empty slots and one with repeated colours.

- [ ] (#41) Generate up to 14 colours from Photos or an image in Files. Verify that transparent backgrounds are ignored.

- [ ] (#42) Share a palette as a .swatches file or hex codes. Reimport the file on a second device and check the colour order.

- [ ] (#43) Update Disc with a wider hue ring, previous and current colours, clearable History, a selectable palette and bottom tabs. Check colour selection, history clearing and palette persistence on iPad.

- [ ] (#44) Add Solid Colour to Brush Settings. Verify that a lavender stroke covers peach on a Normal layer at full opacity, and turning the setting off restores the brush’s texture and previous opacity.

- [ ] (#45) [Merged as layer groups with drag and drop, 18 Dec 2026] Add nested sublayers from the layer menu. Verify separate painting, inherited visibility, stack reordering, moving to the top level, saving and reopening. Deleting a parent should preserve its children.

- [ ] (#46) [Kept OFF by default: user decision 18 Dec 2026; Solid Colour now draws directly with no change on lift] Enable Solid Colour by default for drawing. Verify that switching it off persists per brush and Reset Brush restores it.

- [ ] (#47) [Merged: the build 27 shape gradient, without direction / reverse options] Enable linear and radial fills for closed shapes. Check two-colour and library gradients, direction, reversal, transforms, undo and reopening on iPad.

- [ ] (#48) Fix palette import through Files. Test a .swatches file, a renamed ZIP, an extracted Swatches.json and its enclosing folder on iPad, including iCloud Drive. Check that From Photo still works.

- [ ] (#49) Confirm before deleting palettes, swatches, sketches, pages, layers, selections, gradients, gradient points and canvas presets or clearing artwork or colour history. Test Cancel and confirm from menus, trash buttons and layer swipes on iPad.

- [ ] (#50) Choose sRGB or Display P3 in New Sketch or Colours → Value. Reopen the sketch and check the selection. Older sketches default to sRGB.
- [ ] (#51) Lower colour opacity, enter #53A09E and tap Set. Verify full colour opacity and RGB 83, 160, 158. Brush and layer opacity remain independent.
- [ ] (#52) Compare solid fills in Sketchbook and Procreate using the same profile, Normal layers and full opacity. Export PNGs, check the embedded profiles and sample the centre of each fill in the same colour space. Check #53A09E, #6CAED2 and #FF0000. Allow one channel level for rounding. Record app versions and results.
- [ ] (#53) Import sRGB and Display P3 palettes from Procreate. Check the swatches after duplicating, editing, reopening and sharing back to Procreate.

- [ ] (#54) Switch Settings → Appearance between Light, Dark and System. Check the Disc panel, history, swatches and palette menu against the toolbar. Reopen the app and verify the theme persists and artwork colours stay unchanged.

## Mountain Cabin tutorial

- [ ] (#55) Test Pine Ridge with short vertical strokes and broken mountain edges.
- [ ] (#56) Test Forest Canopy with overlapping leaf clusters and adjust Spacing.
- [ ] (#57) Check Classic Clouds and Studio Cloud Bank for soft edges before and after lifting the Pencil.
- [ ] (#58) Compare Medium Hard Airbrush with Sky Haze at equal size and opacity.
- [ ] (#59) Compare stamp and effect brushes at 50% and 100% on standard and A4 canvases. Direct PencilKit tools and Solid Colour retain their native caps.
- [ ] (#60) Switch Gaussian Blur between pixels and percent without changing the preview. On A4, 50% should equal 124 px. This is Sketchbook's scale.
- [ ] (#61) Switch Palettes between seven and ten columns. Import a sparse palette again to check blank positions in ten-column mode. Older imports lack position data.
- [ ] (#62) Hold a brush to add or remove a favourite. Check Favourites and the 12 most recent choices after relaunching.
- [ ] (#63) Open Brushes → Studio → Landscape. Check the five brushes with Solid Colour off.
- [ ] (#64) Run the Mountain Cabin sRGB test, then compare exported samples against the [artist's palette](https://www.youtube.com/watch?v=fCVJcZpB6BQ) on iPad.

## Phase 1 — Brushes and painting

These changes need an iOS build and device checks.

- [ ] (#65) With Solid Colour off, compare Fine and Coarse grain on line brushes at different amounts. Check the pad, canvas and exported drawing.
- [ ] (#66) Select a brush, switch to Smudge and enable its texture. Compare a pencil, a bristle brush and a stamp against the default round smudge.
- [ ] (#67) Check 1%, 50% and 100% in the sidebar, size menu and custom slider for drawing, erasing and smudging. Each tool keeps its own diameter range.
- [ ] (#68) Check the optional hover ring at several zoom levels with a supported Pencil or pointer. The ring estimates diameter before pressure is applied.
- [ ] (#69) Try Wet Paint under Smudge. Test dilution, pickup, alpha lock, undo and sRGB and Display P3 documents. Wet Paint and texture default to off.
- [ ] (#70) First version. Save named variations of existing brushes under Brush Settings → My presets. Apply, relaunch and delete with confirmation. Creating new tip shapes is pending.
- [ ] (#71) Export a Sketchbook JSON preset, import on a second device and apply it under its base brush. Check duplicate names and invalid files. Third-party brush formats are unsupported.
- [ ] (#72) On a line brush, add a second tip, adjust its width and offset, and check that both paths undo together. Particle stamps keep their own controls.
- [ ] (#73) Draw on light and dark paper in Try brush. Check the scaled texture on lift, clear the pad and confirm the document and undo history are untouched.
- [ ] (#74) First pass. Preview caching is bounded and interior smudge dabs skip clearing overwritten pixels. Profile large canvases on device before claiming a speed improvement.

## Phase 2 — Layers and colours

- [ ] (#75) Open Layer Options → Mask and colour adjustment. Hide and reveal areas on the preview, apply, undo, redo and reopen. Disable the mask to check the original. Masks use canvas coordinates and do not follow individual selection transforms.
- [ ] (#76) First version. Adjust hue, saturation and brightness on one layer, toggle the adjustment, reset it and check an exported PNG. Separate adjustment layers affecting multiple layers remain open.
- [ ] (#77) Drag the colour button onto artwork. Pause for 0.4 seconds and drag left or right to adjust the threshold. Release on the canvas to fill at the anchored point. Release outside to cancel. Check Reset in solid Fill options.
- [ ] (#78) Enable Continue after ColourDrop under solid Fill. After dropping colour, tap additional regions and undo them separately. Select a drawing tool to finish.
- [ ] (#79) Existing feature. Open Add Image → Floating Reference. Move, resize and close the photo. Confirm it stays out of exports.
- [ ] (#80) Choose Palettes → Paste HEX colours. Check six-digit codes with or without #, repeated codes, mixed case, and invalid clipboard text.
- [ ] (#81) Hold a swatch in My Palettes to name it. Check its name in the context menu after duplication, removing an earlier swatch and reopening. Names are local to Sketchbook.
- [ ] (#82) Hold any swatch in the Palettes tab and choose Compare colours. Check Cancel preserves the original and Apply selects the candidate.
- [ ] (#83) Search Layers for a layer inside a collapsed group. Select it and clear the search. Check group state and stacking order.
- [ ] (#84) Isolate a visible layer, switch layers and use Show all. Check that fill boundaries and the eyedropper follow isolation, saved visibility stays unchanged and exports include the usual visible layers.

## Phase 3 — Editing and usability

- [ ] (#85) Open QuickMenu from Actions or press ⌘K. Edit all six slots, relaunch and verify the shortcuts. Check outside tap and Close.
- [ ] (#86) In Pressure and Smoothing → Gestures, assign finger taps, Pencil double-tap and squeeze. Verify an older installation keeps its existing settings. One-finger double-tap requires Finger Drawing off.
- [ ] (#87) Select strokes or transform a whole layer, then tap Mesh Warp before making any other transform. Drag the nine handles, reset, cancel and apply. Check undo, image edges and stroke alignment. Editable text, partially erased strokes and layers with masks are restricted to protect their contents.
- [ ] (#88) Turn on the target button in the selection bar and move a selection near canvas edges and centres. Check the orange guides at several zoom levels. This control applies to moves.
- [ ] (#89) Choose a drawing guide and enable Drawing Assist in Guides & Effects. Try line brushes, adjusted vanishing points, isometric and grid guides. Shape Snap pauses during assisted drawing. Particle stamps keep their own path.
- [ ] (#90) Choose 8-, 12- or 16-way radial symmetry on a rectangular canvas. Verify the total number of strokes including the original. Undo them as a group.
- [ ] (#91) Use a four-finger tap on the drawing canvas or Actions → Full screen. Check the exit button, zoom, panels and the floating reference after returning.
- [ ] (#92) Use Actions → Customise tools to reorder the six painting controls. Check both iPad and compact layouts after relaunch.
- [ ] (#93) Add letter and line spacing, then try positive and negative curves on a single-line title. Move, rotate, reopen and edit the text. Check accented characters, emoji and right-to-left text.
- [ ] (#94) Check the eight external keyboard shortcuts listed under Customise tools, including undo and redo while editing a text field.

## Phase 4 — Automatic recovery only

- [ ] (#101) In a disposable sketch, save a baseline, then add strokes on several layers without pausing for three seconds. After at least one local checkpoint, terminate the process from Xcode while drawing. Relaunch and check the Gallery notice, the unchanged original, and a separate “(Recovered)” copy with the latest checkpointed pages and layers. Relaunch again and check there is no duplicate.
- [ ] Verify that a normal save and a deliberate deletion leave no pending recovery for that session. Test a failed save and a subsequent retry with storage available. Check that corrupt recovery files do not block opening other sketches.

The local writer waits 350 ms before starting a batch. A crash can lose edits made since the last completed write, including strokes still in progress. The usual autosave and background save remain enabled.

## Natural Cloud

- [ ] (#105) In Brushes → Classic → Elements, select Natural Cloud. With Solid Colour off, paint overlapping light and firm strokes, then change Density and Softness in Brush Settings. Check for gradual buildup, irregular edges and consistent texture on lift. Verify undo, erasing and reopening the sketch.

## Device testing

- [ ] (#37) Use the [brush audit](Brush-audit.csv) to record Apple Pencil results for every preset. On a blank layer at constant zoom, draw at 1%, 50% and 100% (approximately the original sizes 1, 30 and 60) with steady pressure, then repeat with light and firm pressure. Compare the stroke during drawing and after lifting. For stamps, compare particle sizes and spacing. Record any unexpected thinning or fading with the preset, settings and device build. Pressure response depends on the brush.

The CSV records preset parameters and requested sizes before PencilKit limits. Rendered widths and pressure response require device measurements.

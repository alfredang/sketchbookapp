# Sketchbook Studio change requests

The 14 groups below cover all 26 original requests. Each has local source changes. Checkboxes track iPad verification, which is still pending. The two reported bugs need reproduction and regression testing in Xcode.

## Where to test

- In Actions, open Brush Toolbar or Add Image → Floating Reference. Under Guides & Effects, choose a perspective guide, drag its handles and tap Done.
- In Layers, open Transform Multiple Layers. Use the row menu for Arrange and Opacity → Custom. Tap the displayed percentage for exact input.
- In Colour → Value, tap a number for precise entry. In Palettes, tap the pencil beside a saved palette.
- Under Guides & Effects, tap a filter or painting style again to remove it. Reset to Original clears both sets on the selected layer. Adjustments, Distort & Blur and Merge Down still change the underlying pixels. Previously flattened effects cannot be recovered.
- In Share → Contact Sheet, choose three distinct pages or saved photos for the labelled PNG. The master stays editable.
- Run the UI tests `CanvasSizeUITests/testTypingDimensionsKeepsFocus` and `V14FeatureUITests/testFivePagesRetainDistinctInkAfterReopen` on an iPad simulator. Check brush pressure and tilt separately on an iPad with Apple Pencil.

## Editor controls

### 1. Clearer labels

- [ ] (#1) In Edit Gradient → Selected Point, change Colour to Edit Colour. The local edit is ready for verification.
- [ ] (#2) In Shapes → Outline, change Width to Stroke Width.

### 2. Toolbars that keep the canvas clear

- [ ] (#14) Let users collapse and reopen the Size and Opacity toolbar, choose the left or right edge, and retain those preferences between sessions.
- [ ] (#15) Place Selection and Transform controls below the main toolbar, outside the artwork. Check that zooming and rotating the device keep the drawing area clear.

### 3. Zoom for thumbnail reviews

- [ ] (#25) Allow zooming out below fit-to-screen size so students can judge a poster at thumbnail size and return to fit. Labs 11–12.

## Layers and effects

### 4. Layer order and opacity

- [ ] (#3) Add Send to Back, Bring to Front, Send Backward and Bring Forward to the layer menu. Verify the visible stacking order after each command.
- [ ] (#16) Keep the four opacity presets and add Custom with a live slider, exact 0–100% entry and a tick for the current value. Keep the N panel in sync. Test 55% and 80%.

### 5. Transform multiple layers

- [ ] (#24) Select several layers and move, resize or rotate them together without merging. Test moving six hills while preserving their relative positions. Lab 10.

### 6. Reversible filters and painting styles

- [ ] (#12) Preserve the original artwork so effects can be edited without permanently changing the source pixels.
- [ ] (#7) Allow multiple filters and painting styles to remain active together.
- [ ] (#5) Show a tick beside each active Filter Effect.
- [ ] (#6) Show a tick beside each active Painting Style.
- [ ] (#8) Untick any effect to remove it while retaining the others.
- [ ] (#9) Preserve the order in which effects were applied when recalculating the result.
- [ ] (#11) Keep each layer’s effect settings separate and restore them on reopening the sketch.
- [ ] (#10) Add Reset to Original to clear the selected layer’s effects while preserving other layers.

### 7. Film grain size

- [ ] (#4) Add a working Scale slider to Noise → Grain. Verify that changing Scale changes grain size in both the preview and the applied result.

## Drawing and colour

### 8. Brush sizing and preview

- [ ] (#17) Review all brush categories, increase usable maximum widths where needed and match the preview to the stroke. Compare sizes 5, 30 and 60 with Coloured Pencil and Soft Airbrush at the same zoom and pressure. Preserve Apple Pencil pressure and tilt response.

### 9. Custom palettes and colour values

- [ ] (#18) Allow users to rename saved palettes. Verify that Market, Sunset and Botanical retain their names and swatches after reopening. Labs 03, 06, 08 and 10.
- [ ] (#19) Support direct numerical HSB and RGB entry alongside sliders and HEX. Test a five-step brightness scale with hue and saturation held constant. Lab 03.

### 10. Floating reference photos

- [ ] (#20) Add a movable photo window for side-by-side drawing while retaining the tracing overlay. Keep the reference out of artwork exports. Labs 05 and 07.

### 11. Adjustable perspective guides

- [ ] (#22) Let users drag vanishing points, including both points in a two-point room sketch. Lab 09.
- [ ] (#23) Let users move the horizon and keep the relevant vanishing points aligned with it. Lab 09.

## Canvas setup and reliability

### 12. Custom Size keyboard focus

- [ ] (#13) Investigate the reported loss of focus while typing Width. Check Height, DPI and Maximum Layers as well. Verify that entering 2560 × 1440 and 2300 × 3000 works without reselecting a field mid-entry.

### 13. Multi-page content retention

- [ ] (#21) Check the earlier report of missing strokes before assuming it still occurs. Draw distinct marks on five pages, navigate back and forth, close and reopen the sketch, and verify every page. If content disappears, fix the cause and repeat the test. Lab 05.

## Export

### 14. Automatic contact sheets

- [ ] (#26) Generate a contact sheet containing the draft, annotated version and final poster in order while preserving the layered master. Lab 12.

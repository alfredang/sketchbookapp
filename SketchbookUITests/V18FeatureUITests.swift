import XCTest

/// 1.8 studio features: Shape Snap, Stroke Smoothing / Brush Settings,
/// eyedropper, colour panel, Colour Drop, layer Alpha Lock / Fill Reference /
/// Duplicate, selection modes + transforms, Replay and text layers. Content
/// changes are asserted through the document Undo button and accessibility
/// state; screenshots go to $SHOT_DIR when set.
final class V18FeatureUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    // MARK: - Helpers

    private func launchNewSketch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["UITEST_DISABLE_ORIENTATION_LOCK"] = "1"
        // Shape Snap is off by default since 1.12 (nothing changes on lift
        // unless asked for); these tests exercise it.
        app.launchArguments += ["-fingerDrawing", "YES", "-shapeSnap", "YES"]
        app.launch()
        let newButton = app.buttons["New Sketch"].firstMatch
        if newButton.waitForExistence(timeout: 8) { newButton.tap() } else { app.buttons["New"].firstMatch.tap() }
        let create = app.buttons["Create"]
        XCTAssertTrue(create.waitForExistence(timeout: 8))
        create.tap()
        XCTAssertTrue(app.buttons["Undo"].firstMatch.waitForExistence(timeout: 8))
        sleep(1)
        return app
    }

    private func canvas(_ app: XCUIApplication) -> XCUIElement {
        let c = app.descendants(matching: .any)["drawingCanvas"].firstMatch
        XCTAssertTrue(c.waitForExistence(timeout: 5))
        return c
    }

    private func point(_ app: XCUIApplication, _ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        canvas(app).coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
    }

    /// Straight drag on the canvas; `hold` keeps the finger still at the end.
    private func drag(_ app: XCUIApplication, from a: (CGFloat, CGFloat), to b: (CGFloat, CGFloat),
                      hold: TimeInterval = 0.05) {
        point(app, a.0, a.1).press(forDuration: 0.1, thenDragTo: point(app, b.0, b.1),
                                   withVelocity: 300, thenHoldForDuration: hold)
        sleep(1)
    }

    /// iPhone presents pickers as sheets with a Done button; iPad uses the side panel.
    private func closeSheetIfNeeded(_ app: XCUIApplication) {
        let done = app.navigationBars.buttons["Done"].firstMatch
        if done.waitForExistence(timeout: 1.5) { done.tap(); sleep(1) }
    }

    private func tapWhenHittable(_ app: XCUIApplication, _ e: XCUIElement, scrollIn container: XCUIElement? = nil) {
        // Form rows below the fold aren't created until scrolled to (iPhone).
        var scrolls = 0
        while !e.waitForExistence(timeout: scrolls == 0 ? 3 : 1) && scrolls < 6 {
            (container ?? app).swipeUp(velocity: .slow); scrolls += 1
        }
        XCTAssertTrue(e.exists, "missing \(e)")
        var tries = 0
        while !e.isHittable && tries < 6 {
            (container ?? app).swipeUp(velocity: .slow); tries += 1
        }
        e.tap()
    }

    /// Colour of the screen pixel under a canvas point, as (r, g, b) 0–255.
    private func pixel(_ app: XCUIApplication, _ x: CGFloat, _ y: CGFloat) -> (Int, Int, Int) {
        let shot = XCUIScreen.main.screenshot().image
        guard let cg = shot.cgImage else { return (-1, -1, -1) }
        let p = point(app, x, y).screenPoint
        let scale = CGFloat(cg.width) / shot.size.width
        let px = Int(p.x * scale), py = Int(p.y * scale)
        var data = [UInt8](repeating: 0, count: 4)
        guard let ctx = CGContext(data: &data, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return (-1, -1, -1) }
        ctx.draw(cg, in: CGRect(x: -px, y: py - cg.height + 1, width: cg.width, height: cg.height))
        return (Int(data[0]), Int(data[1]), Int(data[2]))
    }

    /// Scroll a sheet's form until `e` exists and is hittable.
    private func reveal(_ app: XCUIApplication, _ e: XCUIElement) {
        var tries = 0
        while !(e.exists && e.isHittable) && tries < 8 {
            app.swipeUp(velocity: .slow); tries += 1
            _ = e.waitForExistence(timeout: 0.5)
        }
    }

    private func undoEnabled(_ app: XCUIApplication) -> Bool { app.buttons["Undo"].firstMatch.isEnabled }

    private func colourValue(_ app: XCUIApplication) -> String {
        (app.buttons["Colour"].firstMatch.value as? String) ?? ""
    }

    private func openColourPanel(_ app: XCUIApplication, mode: String) {
        app.buttons["Colour"].firstMatch.tap()
        sleep(1)
        let m = app.buttons["\(mode) colour mode"].firstMatch
        XCTAssertTrue(m.waitForExistence(timeout: 5), "colour panel did not open")
        m.tap()
        sleep(1)
    }

    private func setColour(_ app: XCUIApplication, hex: String) {
        openColourPanel(app, mode: "Value")
        let field = app.textFields["hexField"].firstMatch
        tapWhenHittable(app, field)
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 10) + hex + "\n")
        sleep(1)
        closeSheetIfNeeded(app)
        XCTAssertEqual(colourValue(app), "#" + hex)
    }

    private func shot(_ name: String) {
        let s = XCUIScreen.main.screenshot()
        let a = XCTAttachment(screenshot: s)
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        if let dir = ProcessInfo.processInfo.environment["SHOT_DIR"] {
            let device = UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone"
            try? s.pngRepresentation.write(to: URL(fileURLWithPath: dir)
                .appendingPathComponent("\(device)-\(name).png"))
        }
    }

    private func toast(_ app: XCUIApplication) -> XCUIElement { app.staticTexts["toast"].firstMatch }

    // MARK: - 1. Shape Snap

    func testShapeSnapReplacesHeldStroke() {
        let app = launchNewSketch()
        // A quick stroke with no hold is left as drawn (no snap banner).
        drag(app, from: (0.20, 0.30), to: (0.55, 0.38))
        XCTAssertTrue(undoEnabled(app))
        XCTAssertFalse(toast(app).exists, "a stroke without a hold must not snap")

        // Hold still at the end → snapped to a clean line, one undo step.
        // (No settle sleep: the banner is transient.)
        point(app, 0.20, 0.55).press(forDuration: 0.1, thenDragTo: point(app, 0.60, 0.70),
                                     withVelocity: 300, thenHoldForDuration: 1.0)
        XCTAssertTrue(toast(app).waitForExistence(timeout: 2), "no Shape Snap banner")
        XCTAssertEqual(toast(app).label, "Shape Snap: Line")
        shot("01-shape-snap-line")

        // Undo twice → back to an empty page (snap = exactly one step).
        app.buttons["Undo"].firstMatch.tap(); sleep(1)
        XCTAssertTrue(undoEnabled(app))
        app.buttons["Undo"].firstMatch.tap(); sleep(1)
        XCTAssertFalse(undoEnabled(app))
    }

    // MARK: - 2 + 9. Brush Settings (saved per brush)

    func testBrushSettingsSavedPerBrush() {
        let app = launchNewSketch()
        app.buttons["Brushes"].firstMatch.tap()
        sleep(1)
        let settingsButton = app.buttons["Brush Settings"].firstMatch
        XCTAssertTrue(settingsButton.waitForExistence(timeout: 5))
        settingsButton.tap()
        sleep(1)
        let spacing = app.sliders["Spacing"].firstMatch
        XCTAssertTrue(spacing.waitForExistence(timeout: 5))
        for label in ["Spacing Jitter", "Jitter Lateral", "Jitter Linear", "Fall off"] {
            XCTAssertTrue(app.sliders[label].firstMatch.exists)
        }
        spacing.adjust(toNormalizedSliderPosition: 0.18)
        let pad = app.descendants(matching: .any)["studioDrawingPad"].firstMatch
        XCTAssertTrue(pad.waitForExistence(timeout: 4))
        let start = pad.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.25))
        start.press(forDuration: 0.15, thenDragTo: pad.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.6)))
        let clear = app.buttons["Clear"].firstMatch
        expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: clear)
        waitForExpectations(timeout: 5)
        let sample = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        sample.name = "brush-studio-pad"
        sample.lifetime = .keepAlways
        add(sample)
        app.buttons["Properties"].firstMatch.tap()
        let maxSize = app.sliders["Maximum size"].firstMatch
        XCTAssertTrue(maxSize.waitForExistence(timeout: 5))
        reveal(app, maxSize)
        maxSize.adjust(toNormalizedSliderPosition: 0.7)
        sleep(1)
        shot("02-brush-settings")
        app.navigationBars.buttons["Done"].firstMatch.tap()
        sleep(1)
        // Customised brush shows the badge in the library header.
        XCTAssertTrue(app.staticTexts["Custom"].firstMatch.waitForExistence(timeout: 3))
        // Re-open: values persisted, then Reset restores defaults.
        app.buttons["Brush Settings"].firstMatch.tap()
        sleep(1)
        app.buttons["Properties"].firstMatch.tap()
        reveal(app, app.sliders["Maximum size"].firstMatch)
        let v = (app.sliders["Maximum size"].firstMatch.value as? String) ?? ""
        XCTAssertTrue(v.hasPrefix("6") || v.hasPrefix("7"), "maximum size not persisted: \(v)")
        tapWhenHittable(app, app.buttons["Reset brush settings"].firstMatch)
        sleep(1)
        app.navigationBars.buttons["Done"].firstMatch.tap()
        sleep(1)
        XCTAssertFalse(app.staticTexts["Custom"].firstMatch.exists)
        closeSheetIfNeeded(app)
        drag(app, from: (0.25, 0.4), to: (0.6, 0.5))
        XCTAssertTrue(undoEnabled(app))
    }

    // MARK: - 4. Colour panel

    func testDuplicateBuiltInPalette() {
        let app = launchNewSketch()
        openColourPanel(app, mode: "Palettes")
        XCTAssertTrue(app.buttons["Import"].firstMatch.exists)
        XCTAssertTrue(app.buttons["From Photo"].firstMatch.exists)
        let copies = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Delete Essentials copy'"))
        let existing = Set(copies.allElementsBoundByIndex.map(\.label))
        let menu = app.buttons["More options for Essentials"].firstMatch
        reveal(app, menu)
        tapWhenHittable(app, menu)
        let duplicate = app.buttons["Duplicate"].firstMatch
        XCTAssertTrue(duplicate.waitForExistence(timeout: 3))
        duplicate.tap()
        let newCopy = copies.matching(NSPredicate(format: "NOT (label IN %@)", Array(existing))).firstMatch
        guard newCopy.waitForExistence(timeout: 3) else { return XCTFail("Missing new palette copy") }
        let trash = app.buttons[newCopy.label].firstMatch
        for _ in 0..<8 where !trash.isHittable { app.swipeDown(velocity: .slow) }
        tapWhenHittable(app, trash)
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 3))
        alert.buttons["Cancel"].tap()
        XCTAssertTrue(trash.exists)
        tapWhenHittable(app, trash)
        XCTAssertTrue(alert.waitForExistence(timeout: 3))
        alert.buttons["Delete"].tap()
        let removed = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: trash)
        wait(for: [removed], timeout: 3)
        XCTAssertTrue(menu.exists)
    }

    func testColourPanelModes() {
        let app = launchNewSketch()
        openColourPanel(app, mode: "Disc")
        shot("04-colour-disc")
        for mode in ["Classic", "Harmony", "Palettes"] {
            app.buttons["\(mode) colour mode"].firstMatch.tap()
            sleep(1)
            if mode == "Harmony" { XCTAssertTrue(app.buttons["Main colour"].firstMatch.isSelected) }
            shot("04-colour-\(mode.lowercased())")
        }
        // Palettes: create a palette, then pick a built-in swatch.
        tapWhenHittable(app, app.buttons["New palette"].firstMatch)
        sleep(1)
        XCTAssertTrue(app.staticTexts["Palette 1"].firstMatch.waitForExistence(timeout: 3) ||
                      app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Delete Palette'")).firstMatch.exists)
        let swatch = app.buttons["Swatch #43A047"].firstMatch
        reveal(app, swatch)
        tapWhenHittable(app, swatch)
        sleep(1)
        XCTAssertTrue(swatch.isSelected)
        shot("04-colour-swatch-picked")
        closeSheetIfNeeded(app)
        XCTAssertEqual(colourValue(app), "#43A047")
        // Value mode: hex entry.
        setColour(app, hex: "1E88E5")
        // Paint with it → appears in the recent colours row.
        drag(app, from: (0.25, 0.4), to: (0.6, 0.45))
        openColourPanel(app, mode: "Value")
        let blue = app.buttons["Recent colour #1E88E5"].firstMatch
        XCTAssertTrue(blue.waitForExistence(timeout: 3))
        XCTAssertTrue(blue.isSelected)
        shot("04-colour-value-recent")
        closeSheetIfNeeded(app)
    }

    // MARK: - 3. Eyedropper

    func testColourPanelEyedropper() {
        let app = launchNewSketch()
        setColour(app, hex: "1E88E5")
        let eye = app.buttons["colorPanelEyedropper"].firstMatch
        if eye.exists {
            app.buttons["Disc colour mode"].firstMatch.tap()
        } else {
            openColourPanel(app, mode: "Disc")
        }
        XCTAssertTrue(eye.waitForExistence(timeout: 3))
        eye.tap()
        sleep(1)
        if eye.isHittable {
            XCTAssertEqual(eye.value as? String, "On")
            eye.tap()
            XCTAssertEqual(eye.value as? String, "Off")
            eye.tap()
        }
        sleep(1)
        point(app, 0.5, 0.5).tap()
        sleep(1)
        XCTAssertEqual(colourValue(app), "#FFFFFF")
        if eye.exists {
            XCTAssertEqual(eye.value as? String, "Off")
            XCTAssertEqual(app.staticTexts["currentColorHex"].firstMatch.label, "#FFFFFF")
            XCTAssertTrue(app.buttons["Recent colour #FFFFFF"].firstMatch.isSelected)
        }
    }

    func testEyedropperSamplesCanvas() {
        let app = launchNewSketch()
        setColour(app, hex: "E53935")
        // A thick red stroke.
        app.buttons["Size options"].firstMatch.tap()
        sleep(1)
        let size = app.sliders["Brush size"].firstMatch
        if size.waitForExistence(timeout: 2) { size.adjust(toNormalizedSliderPosition: 1.0) }
        app.buttons["Size options"].firstMatch.tap()   // dismiss popover
        sleep(1)
        if app.sliders["Brush size"].firstMatch.exists {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.04)).tap()
            sleep(1)
        }
        for dy in stride(from: 0.46, through: 0.54, by: 0.02) {
            drag(app, from: (0.25, dy), to: (0.75, dy))
        }
        setColour(app, hex: "1E88E5")

        // Sidebar route: the Eyedropper button, then touch the canvas.
        let eye = app.buttons["sidebarEyedropper"].firstMatch
        XCTAssertTrue(eye.waitForExistence(timeout: 3))
        eye.tap()
        sleep(1)
        point(app, 0.5, 0.5).press(forDuration: 1.2)
        sleep(1)
        let sampled = colourValue(app)
        XCTAssertNotEqual(sampled, "#1E88E5", "eyedropper did not change the colour")
        XCTAssertTrue(sampled.hasPrefix("#E") || sampled.hasPrefix("#F") || sampled.hasPrefix("#D"),
                      "expected the red stroke colour, got \(sampled)")

        // Touch-and-hold route (finger drawing off): sample the white paper.
        app.buttons["Finger drawing"].firstMatch.tap()
        sleep(1)
        let hold = point(app, 0.5, 0.15)
        hold.press(forDuration: 0.7, thenDragTo: point(app, 0.5, 0.2), withVelocity: 60, thenHoldForDuration: 0.6)
        sleep(1)
        XCTAssertEqual(colourValue(app), "#FFFFFF", "touch-and-hold eyedropper did not sample the paper")
        shot("03-eyedropper-sampled")
        app.buttons["Finger drawing"].firstMatch.tap()
    }

    // MARK: - 5. Colour Drop

    func testColourDropFillsShape() {
        let app = launchNewSketch()
        app.buttons["Shapes"].firstMatch.tap()
        let rect = app.buttons["Rectangle"].firstMatch
        XCTAssertTrue(rect.waitForExistence(timeout: 5))
        rect.tap()
        closeSheetIfNeeded(app)
        sleep(1)
        drag(app, from: (0.3, 0.35), to: (0.6, 0.65))
        let add = app.buttons["Add"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        add.tap()
        sleep(1)
        setColour(app, hex: "FB8C00")
        // Drag the colour button onto the inside of the rectangle.
        app.buttons["Colour"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.2, thenDragTo: point(app, 0.45, 0.5),
                                               withVelocity: 400, thenHoldForDuration: 0.1)
        sleep(2)
        shot("05-colour-drop")
        // Two undo steps: the fill, then the rectangle.
        app.buttons["Undo"].firstMatch.tap(); sleep(1)
        XCTAssertTrue(undoEnabled(app), "colour drop should add its own undo step")
        app.buttons["Undo"].firstMatch.tap(); sleep(1)
        XCTAssertFalse(undoEnabled(app))
    }

    // MARK: - 6. Layers: Alpha Lock, Fill Reference, Duplicate

    func testLayerAlphaLockReferenceAndDuplicate() {
        let app = launchNewSketch()
        // Black horizontal band on Layer 1.
        drag(app, from: (0.2, 0.45), to: (0.8, 0.45))
        drag(app, from: (0.2, 0.48), to: (0.8, 0.48))
        // Alpha Lock via Layer Options.
        openLayers(app)
        sleep(1)
        let options = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Layer options'")).firstMatch
        XCTAssertTrue(options.waitForExistence(timeout: 5))
        options.tap()
        sleep(1)
        let alpha = app.switches["Alpha Lock"].firstMatch
        reveal(app, alpha)
        XCTAssertTrue(alpha.waitForExistence(timeout: 5), "no Alpha Lock switch")
        alpha.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        sleep(1)
        XCTAssertEqual(alpha.value as? String, "1")
        app.navigationBars.buttons["Done"].firstMatch.tap()
        sleep(1)
        XCTAssertTrue(app.staticTexts["Alpha Lock"].firstMatch.waitForExistence(timeout: 3) ||
                      app.descendants(matching: .any)["Alpha Lock"].firstMatch.exists)
        closeSheetIfNeeded(app)
        // Red vertical stroke across the band: only the band takes the colour.
        setColour(app, hex: "E53935")
        drag(app, from: (0.5, 0.25), to: (0.5, 0.7))
        XCTAssertTrue(undoEnabled(app))
        shot("06-alpha-lock")
        // Off the band the red stroke must not show (paper stays light).
        let off = pixel(app, 0.5, 0.33)
        XCTAssertTrue(off.0 > 200 && off.1 > 200 && off.2 > 200, "alpha-locked paint leaked: \(off)")

        // Duplicate the layer from its row menu, then mark the copy as Fill Reference.
        openLayers(app)
        sleep(1)
        let more = app.buttons["More for Layer 1"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 5))
        more.tap()
        let dup = app.buttons["Duplicate"].firstMatch
        XCTAssertTrue(dup.waitForExistence(timeout: 3))
        dup.tap()
        sleep(1)
        XCTAssertTrue(app.staticTexts["Layer 1 copy"].firstMatch.waitForExistence(timeout: 3), "duplicate missing")
        app.buttons["More for Layer 1 copy"].firstMatch.tap()
        let ref = app.buttons["Fill Reference"].firstMatch
        XCTAssertTrue(ref.waitForExistence(timeout: 3))
        ref.tap()
        sleep(1)
        XCTAssertTrue(app.staticTexts["Fill Ref"].firstMatch.waitForExistence(timeout: 3) ||
                      app.descendants(matching: .any)["Fill Ref"].firstMatch.exists)
        shot("06-layers-duplicate-fill-reference")
        closeSheetIfNeeded(app)
    }

    // MARK: - 7 + 8. Selection modes and transforms

    func testSelectionModesAndTransforms() {
        let app = launchNewSketch()
        drag(app, from: (0.25, 0.40), to: (0.45, 0.40))
        drag(app, from: (0.55, 0.70), to: (0.75, 0.70))
        app.buttons["Select"].firstMatch.tap()
        sleep(1)
        let status = app.staticTexts["selectionStatus"].firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 3))

        // Rectangle mode around the first stroke.
        app.buttons["Rectangle selection"].firstMatch.tap()
        drag(app, from: (0.20, 0.33), to: (0.50, 0.50))
        XCTAssertEqual(status.label, "1 selected")
        // Invert → the other stroke.
        app.buttons["Invert selection"].firstMatch.tap()
        sleep(1)
        XCTAssertEqual(status.label, "1 selected")
        // Ellipse mode around both.
        app.buttons["Ellipse selection"].firstMatch.tap()
        // (Start right of the left sidebar, which overlaps the canvas on iPhone.)
        drag(app, from: (0.15, 0.22), to: (0.95, 0.95))
        XCTAssertEqual(status.label, "2 selected")

        // Transforms on the selection.
        app.buttons["Rotate 45 degrees"].firstMatch.tap()
        app.buttons["Flip selection horizontally"].firstMatch.tap()
        app.buttons["Uniform"].firstMatch.tap()
        let h3 = app.descendants(matching: .any)["Transform handle 3"].firstMatch
        XCTAssertTrue(h3.waitForExistence(timeout: 3))
        sleep(1)
        shot("07-selection-rotated")
        app.buttons["Distort"].firstMatch.tap()
        let h2 = app.descendants(matching: .any)["Transform handle 2"].firstMatch
        h2.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: point(app, 0.9, 0.1))
        sleep(1)
        shot("08-selection-distorted")
        app.buttons["Apply transform"].firstMatch.tap()
        sleep(1)
        XCTAssertEqual(status.label, "Drag to select")
        XCTAssertTrue(undoEnabled(app))

        // Freehand mode: a loop around the top-left area.
        app.buttons["Freehand selection"].firstMatch.tap()
        drag(app, from: (0.05, 0.05), to: (0.95, 0.95))   // degenerate loop (straight line) selects nothing
        XCTAssertEqual(status.label, "Drag to select")

        // Transform menu → Freeform on the whole layer, then Rotate 45°.
        app.buttons["Transform"].firstMatch.tap()
        let freeform = app.buttons["Freeform"].firstMatch
        XCTAssertTrue(freeform.waitForExistence(timeout: 3))
        freeform.tap()
        sleep(1)
        XCTAssertEqual(status.label, "2 selected")
        let h1 = app.descendants(matching: .any)["Transform handle 1"].firstMatch
        h1.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: point(app, 0.3, 0.3))
        app.buttons["Apply transform"].firstMatch.tap()
        sleep(1)
        app.buttons["Transform"].firstMatch.tap()
        let rot = app.buttons["Rotate 45°"].firstMatch
        XCTAssertTrue(rot.waitForExistence(timeout: 3))
        rot.tap()
        sleep(1)
        shot("08-transform-whole-layer")
        // Undo the layer rotation, the freeform scale and the distort.
        app.buttons["Undo"].firstMatch.tap(); sleep(1)
        XCTAssertTrue(undoEnabled(app))
    }

    // MARK: - 10. Replay

    func testReplayPlaysPage() {
        let app = launchNewSketch()
        drag(app, from: (0.2, 0.3), to: (0.7, 0.35))
        drag(app, from: (0.2, 0.5), to: (0.7, 0.55))
        drag(app, from: (0.2, 0.7), to: (0.7, 0.75))
        app.buttons["More options"].firstMatch.tap()
        app.buttons["actions-Video"].firstMatch.tap()
        let replay = app.buttons["Replay"].firstMatch
        XCTAssertTrue(replay.waitForExistence(timeout: 3))
        replay.tap()
        let status = app.staticTexts["replayStatus"].firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        sleep(1)
        shot("10-replay-midway")
        let done = NSPredicate(format: "label == 'Stroke 3 of 3'")
        expectation(for: done, evaluatedWith: status)
        waitForExpectations(timeout: 10)
        XCTAssertTrue(app.buttons["Play"].firstMatch.waitForExistence(timeout: 3), "replay should stop at the end")
        // Replay again at 4×.
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Replay speed'")).firstMatch.tap()
        let fast = app.buttons["4×"].firstMatch
        XCTAssertTrue(fast.waitForExistence(timeout: 3))
        fast.tap()
        app.buttons["Restart replay"].firstMatch.tap()
        sleep(1)
        app.buttons["replayPlayPause"].firstMatch.tap()   // pause
        shot("10-replay-paused")
        app.navigationBars.buttons["Done"].firstMatch.tap()
        sleep(1)
        XCTAssertTrue(canvas(app).exists)
    }

    // MARK: - 11. Text tool

    func testAddEditAndMoveText() {
        let app = launchNewSketch()
        app.buttons["More options"].firstMatch.tap()
        let addText = app.buttons["Add Text"].firstMatch
        XCTAssertTrue(addText.waitForExistence(timeout: 3))
        addText.tap()
        let field = app.descendants(matching: .any)["textLayerField"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("Hello Studio")
        shot("11-text-sheet")
        app.buttons["Add text layer"].firstMatch.tap()
        sleep(1)
        // Move it: drag on the canvas, then Done.
        let doneMoving = app.buttons["Done moving text"].firstMatch
        XCTAssertTrue(doneMoving.waitForExistence(timeout: 5))
        drag(app, from: (0.5, 0.5), to: (0.45, 0.3))
        shot("11-text-moved")
        doneMoving.tap()
        sleep(1)
        XCTAssertTrue(undoEnabled(app))
        // Edit from the layers list.
        openLayers(app)
        sleep(1)
        let more = app.buttons["More for Text: Hello Studio"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 5), "text layer missing")
        more.tap()
        let edit = app.buttons["Edit Text…"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 3))
        edit.tap()
        let editField = app.descendants(matching: .any)["textLayerField"].firstMatch
        XCTAssertTrue(editField.waitForExistence(timeout: 5))
        editField.tap()
        editField.typeText("!")
        app.buttons["Save text"].firstMatch.tap()
        sleep(1)
        closeSheetIfNeeded(app)
        shot("11-text-edited")
    }

    // MARK: - iPhone portrait layout

    func testToolbarControlsOnScreen() {
        let app = launchNewSketch()
        // iPad swaps the top-bar Layers button for the brush-size dropdown
        // (Layers is a tab in the side panel there).
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        let labels = ["Back", "More options", "Share", "Adjustments", "Select", "Transform", "Grid",
                      "Brushes", "Eraser", "Shapes", "Fill", "Finger drawing",
                      isPad ? "Brush size" : "Layers", "Colour",
                      "Undo", "Redo", "Size options", "Eyedropper"]
        for l in labels {
            let e = app.buttons[l].firstMatch
            XCTAssertTrue(e.waitForExistence(timeout: 3), "missing toolbar control \(l)")
            XCTAssertTrue(e.isHittable, "toolbar control off screen: \(l)")
            let f = e.frame
            let screen = app.windows.firstMatch.frame
            XCTAssertTrue(screen.contains(CGPoint(x: f.midX, y: f.midY)), "\(l) outside the window: \(f)")
        }
        shot("12-toolbar-layout")
    }
}

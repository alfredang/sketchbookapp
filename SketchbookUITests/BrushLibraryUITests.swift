import XCTest

/// 1.7 smoke test: the Moonlit Night template, the Procreate-style editor
/// layout (left sidebar), the categorised brush library, particle brushes,
/// effect brushes (glow / bristles / sparkle trails) and Layer Options.
/// Each drawn brush must create an undoable change.
final class BrushLibraryUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testFloatingGrungeLibrary() throws { try checkWorkspace(standard: false) }
    func testStandardPageWorkspace() throws { try checkWorkspace(standard: true) }

    private func checkWorkspace(standard: Bool) throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        let app = XCUIApplication()
        app.launchEnvironment["STROKE_DIAG_DIR"] = ProcessInfo.processInfo.environment["STROKE_DIAG_DIR"] ?? "@temporary"
        app.launchArguments += ["-fingerDrawing", "YES"]
        app.launch()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let newSketch = app.buttons["New Sketch"].firstMatch
        if newSketch.waitForExistence(timeout: 5) { newSketch.tap() } else { app.buttons["New"].firstMatch.tap() }
        XCTAssertTrue(app.buttons["Create"].firstMatch.waitForExistence(timeout: 5))
        if standard { app.descendants(matching: .any)["canvas-standard"].firstMatch.tap() }
        app.buttons["Create"].firstMatch.tap()
        let canvas = app.descendants(matching: .any)["drawingCanvas"].firstMatch
        XCTAssertTrue(canvas.waitForExistence(timeout: 8))
        let window = app.windows.firstMatch
        expectation(for: NSPredicate { _, _ in window.frame.width > window.frame.height }, evaluatedWith: window)
        waitForExpectations(timeout: 6)
        let before = canvas.frame
        print("Canvas geometry", standard, before, window.frame)
        if window.frame.width >= 1170 && window.frame.width <= 1190 {
            XCTAssertGreaterThan(before.width, window.frame.width * 0.905)
            XCTAssertGreaterThan(before.height, window.frame.height - 46)
        } else {
            XCTAssertGreaterThan(before.width, window.frame.width * 0.88)
        }
        shot("canvas-expanded")
        app.buttons["Brushes"].firstMatch.tap()
        let grunge = app.buttons["Grunge brushes"].firstMatch
        XCTAssertTrue(grunge.waitForExistence(timeout: 4))
        grunge.tap()
        let linen = app.buttons["Worn Linen"].firstMatch
        XCTAssertTrue(linen.waitForExistence(timeout: 4))
        XCTAssertEqual(canvas.frame, before)
        shot("grunge-library")
        linen.tap()
        XCTAssertTrue(linen.waitForNonExistence(timeout: 4))
        XCTAssertEqual(canvas.frame, before)
        let start = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.45))
        let end = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.55))
        start.press(forDuration: 0.15, thenDragTo: end)
        let undo = app.buttons["Undo"].firstMatch
        expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: undo)
        waitForExpectations(timeout: 5)
        shot("grunge-stroke")
        if !standard {
            undo.tap()
            let redo = app.buttons["Redo"].firstMatch
            XCTAssertTrue(redo.isEnabled)
            redo.tap()
            XCTAssertTrue(undo.isEnabled)
            app.buttons["Show panel"].firstMatch.tap()
            XCTAssertTrue(app.staticTexts["Quick Tools"].waitForExistence(timeout: 3))
            XCTAssertFalse(app.buttons["Panel Brushes"].exists)
            XCTAssertEqual(canvas.frame, before)
            shot("quick-tools")
            app.buttons["Collapse panel"].firstMatch.tap()
            XCTAssertTrue(app.buttons["Show panel"].firstMatch.waitForExistence(timeout: 3))
            XCTAssertEqual(canvas.frame, before)
        }
    }

    func testBrushLibraryAndNightTemplate() {
        let app = XCUIApplication()
        app.launchEnvironment["UITEST_DISABLE_ORIENTATION_LOCK"] = "1"
        app.launchArguments += ["-fingerDrawing", "YES"]
        app.launch()

        let newButton = app.buttons["New Sketch"].firstMatch
        if newButton.waitForExistence(timeout: 8) { newButton.tap() } else { app.buttons["New"].firstMatch.tap() }
        XCTAssertTrue(app.buttons["Create"].waitForExistence(timeout: 5))
        let night = app.descendants(matching: .any)["template-moonlitNight"].firstMatch
        var tries = 0
        while !(night.exists && night.isHittable) && tries < 5 { app.swipeUp(); tries += 1 }
        XCTAssertTrue(night.exists, "Moonlit Night template chip missing")
        night.tap()
        app.buttons["Create"].firstMatch.tap()
        sleep(2)
        shot("01-editor-night-template")

        let undo = app.buttons["Undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        XCTAssertFalse(undo.isEnabled)

        app.buttons["Brushes"].firstMatch.tap()
        sleep(2)
        shot("02-brush-library-sparkles")

        draw(app, brush: "Fairy Dust", category: "Sparkles", from: (0.12, 0.40), to: (0.40, 0.42))
        draw(app, brush: "Magic Wand", category: "Sparkles", from: (0.12, 0.45), to: (0.40, 0.48))
        draw(app, brush: "Hearts", category: "Sparkles", from: (0.12, 0.51), to: (0.40, 0.53))
        draw(app, brush: "Neon", category: "Luminance", from: (0.12, 0.56), to: (0.40, 0.58))
        draw(app, brush: "Dry Brush", category: "Painting", from: (0.12, 0.61), to: (0.40, 0.62))
        draw(app, brush: "Grass", category: "Organic", from: (0.12, 0.66), to: (0.40, 0.66))
        XCTAssertTrue(undo.isEnabled, "brush strokes should be undoable")
        shot("03-drawn-brushes")

        openLayers(app)
        sleep(1)
        let options = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Layer options'")).firstMatch
        XCTAssertTrue(options.waitForExistence(timeout: 5))
        shot("04-layers")
        options.tap()
        sleep(1)
        shot("05-layer-options")
    }

    private func draw(_ app: XCUIApplication, brush: String, category: String?,
                      from: (CGFloat, CGFloat), to: (CGFloat, CGFloat)) {
        if !app.buttons["\(category ?? "Sparkles") brushes"].firstMatch.exists {
            app.buttons["Brushes"].firstMatch.tap()
            sleep(1)
        }
        if let category { app.buttons["\(category) brushes"].firstMatch.tap(); sleep(1) }
        let b = app.buttons[brush].firstMatch
        // The iPhone sheet shows fewer rows: scroll the brush column to it.
        var tries = 0
        while !(b.waitForExistence(timeout: 2) && b.isHittable) && tries < 6 {
            let col = app.scrollViews.element(boundBy: max(app.scrollViews.count - 1, 0))
            col.swipeUp(velocity: .slow); tries += 1
        }
        XCTAssertTrue(b.exists, "missing brush \(brush)")
        b.tap()
        sleep(1)
        // iPhone presents the picker as a sheet over the canvas: close it.
        let done = app.buttons["Done"].firstMatch
        if done.waitForExistence(timeout: 1) { done.tap(); sleep(1) }
        // Draw relative to the canvas (clear of the left sidebar), not the
        // screen, so the strokes land on the page on iPhone and iPad alike.
        let canvas = app.descendants(matching: .any)["drawingCanvas"].firstMatch
        let target: XCUIElement = canvas.exists ? canvas : app
        let a = target.coordinate(withNormalizedOffset: CGVector(dx: from.0 + 0.2, dy: from.1))
        let z = target.coordinate(withNormalizedOffset: CGVector(dx: to.0 + 0.2, dy: to.1))
        a.press(forDuration: 0.15, thenDragTo: z, withVelocity: 250, thenHoldForDuration: 0.1)
        sleep(1)
    }

    private func shot(_ name: String) {
        let s = XCUIScreen.main.screenshot()
        let a = XCTAttachment(screenshot: s)
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        if let dir = ProcessInfo.processInfo.environment["SHOT_DIR"] {
            try? s.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
        }
    }
}

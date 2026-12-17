import XCTest

/// 1.11: the New Sketch sheet's canvas sizes (Procreate-style presets by
/// category, Custom Size in px / in / cm / mm with DPI and Maximum Layers,
/// My Sizes).
final class CanvasSizeUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func openNewSketch(_ app: XCUIApplication) {
        let newButton = app.buttons["New Sketch"].firstMatch
        if newButton.waitForExistence(timeout: 8) { newButton.tap() } else { app.buttons["New"].firstMatch.tap() }
        XCTAssertTrue(app.buttons["Create"].waitForExistence(timeout: 8))
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["UITEST_DISABLE_ORIENTATION_LOCK"] = "1"
        app.launchArguments += ["-fingerDrawing", "YES"]
        app.launch()
        return app
    }

    /// With `TEST_RUNNER_SHOT_DIR=<dir>`, saves a screenshot for review.
    private func shot(_ name: String) {
        guard let dir = ProcessInfo.processInfo.environment["SHOT_DIR"] else { return }
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }

    func testTypingDimensionsKeepsFocus() {
        let app = launch()
        openNewSketch(app)
        element(app, "customCanvas").tap()
        for (id, digits) in [("customWidth", "2560"), ("customHeight", "1440"),
                             ("customWidth", "2300"), ("customHeight", "3000")] {
            let field = element(app, id)
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            field.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 10))
            for digit in digits {
                field.typeText(String(digit))
                usleep(150_000)
            }
            XCTAssertEqual(field.value as? String, digits)
        }
        commit(app)
        XCTAssertTrue(element(app, "customSummary").label.contains("2300 × 3000"))
    }

    /// Commits the number being typed (the keyboard's Done button).
    private func commit(_ app: XCUIApplication) {
        let done = app.buttons["customKeyboardDone"].firstMatch
        if done.waitForExistence(timeout: 2) { done.tap() }
    }

    /// Whether a label containing `text` shows.
    private func shows(_ app: XCUIApplication, _ text: String) -> Bool {
        let label = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        return label.waitForExistence(timeout: 3)
    }

    /// The biggest preset (5000 × 5000, 25 MP): draw, bucket-fill and undo
    /// without the app being killed for memory.
    func testBigSquareDrawAndFill() {
        let app = launch()
        openNewSketch(app)
        shot("canvas-1-popular")
        element(app, "canvasCategory-print").tap()
        shot("canvas-2-print")
        element(app, "canvasCategory-large").tap()
        let big = element(app, "canvas-square5000")
        XCTAssertTrue(big.waitForExistence(timeout: 5))
        big.tap()
        shot("canvas-3-large")
        app.buttons["Create"].firstMatch.tap()
        sleep(2)

        let undo = app.buttons["Undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        let a = app.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.4))
        let b = app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.6))
        a.press(forDuration: 0.1, thenDragTo: b)
        sleep(1)
        XCTAssertTrue(undo.isEnabled, "stroke on the big canvas should be undoable")

        app.buttons["Fill"].firstMatch.tap()
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.7)).tap()
        sleep(4)
        XCTAssertEqual(app.state, .runningForeground, "app must survive a fill on a 25 MP canvas")
        undo.tap()
        sleep(1)
        XCTAssertTrue(undo.isEnabled, "undoing the fill keeps the stroke")
    }

    /// Custom Size: A3 in millimetres at 300 DPI converts to pixels, an
    /// oversized canvas is refused, and a created size is kept in My Sizes.
    func testCustomSizeUnitsLimitsAndMySizes() {
        let app = launch()
        openNewSketch(app)
        element(app, "customCanvas").tap()
        let width = element(app, "customWidth"), height = element(app, "customHeight")
        XCTAssertTrue(width.waitForExistence(timeout: 5))

        func set(_ field: XCUIElement, _ text: String) {
            // The numbers are right-aligned: tap the end so delete clears them.
            field.coordinate(withNormalizedOffset: CGVector(dx: 0.99, dy: 0.5)).tap()
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 12) + text)
        }

        let name = element(app, "customName")
        name.coordinate(withNormalizedOffset: CGVector(dx: 0.99, dy: 0.5)).tap()
        name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 20) + "Poster Test")

        app.buttons["mm"].firstMatch.tap()
        set(width, "297")
        set(height, "420")
        commit(app)
        XCTAssertTrue(shows(app, "3508 × 4961 px"), "A3 at 300 DPI is 3508 × 4961 px")

        app.buttons["px"].firstMatch.tap()
        set(width, "9000")
        commit(app)
        XCTAssertTrue(shows(app, "At most"), "9000 px wide must be refused")
        XCTAssertFalse(app.buttons["customCreate"].firstMatch.isEnabled)

        set(width, "2400")
        set(height, "1600")
        commit(app)
        XCTAssertTrue(shows(app, "2400 × 1600 px"))
        shot("canvas-4-custom")
        XCTAssertTrue(app.buttons["customCreate"].firstMatch.isEnabled)
        app.buttons["customCreate"].firstMatch.tap()
        sleep(2)
        XCTAssertTrue(app.buttons["Undo"].firstMatch.waitForExistence(timeout: 5), "the editor should open")

        // Back in the gallery, the size is listed under My Sizes.
        app.buttons["Back"].firstMatch.tap()
        sleep(1)
        openNewSketch(app)
        element(app, "canvasCategory-mine").tap()
        XCTAssertTrue(app.staticTexts["Poster Test"].firstMatch.waitForExistence(timeout: 3))
    }

    /// Custom Size like Procreate: width, height, DPI and Maximum Layers. The
    /// DPI sets the print size, and the layer cap holds in the editor.
    func testCustomDPIAndMaximumLayers() {
        let app = launch()
        openNewSketch(app)
        element(app, "customCanvas").tap()
        let width = element(app, "customWidth"), height = element(app, "customHeight")
        XCTAssertTrue(width.waitForExistence(timeout: 5))

        func set(_ field: XCUIElement, _ text: String) {
            field.coordinate(withNormalizedOffset: CGVector(dx: 0.99, dy: 0.5)).tap()
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 12) + text)
        }

        set(width, "2300")
        set(height, "3000")
        commit(app)
        set(element(app, "customDPI"), "150")
        commit(app)
        let layers = element(app, "customMaxLayers")
        XCTAssertTrue(layers.exists)
        set(layers, "2")
        commit(app)
        shot("canvas-5-custom-dpi-layers")
        XCTAssertTrue(shows(app, "2300 × 3000 px"))
        XCTAssertTrue(shows(app, "15.33 × 20 in"), "2300 × 3000 px at 150 DPI prints 15.33 × 20 in")
        shot("canvas-5b-custom-summary")
        app.buttons["customCreate"].firstMatch.tap()
        sleep(2)
        XCTAssertTrue(app.buttons["Undo"].firstMatch.waitForExistence(timeout: 5), "the editor should open")

        // Layer 1 + one more = the cap of 2; the third is refused.
        openLayers(app)
        let add = app.buttons["Add Layer"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        add.tap()
        XCTAssertTrue(shows(app, "2 of 2 layers"))
        XCTAssertFalse(add.isEnabled, "Add Layer is off at the Maximum Layers")
        shot("canvas-6-layer-limit")
    }
}

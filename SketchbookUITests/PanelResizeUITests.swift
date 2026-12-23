import XCTest

/// Floating inspectors must preserve canvas alignment and pull-to-flip.
final class PanelResizeUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testCanvasStaysFittedWithFloatingLayers() throws {
        let app = XCUIApplication()
        app.launchEnvironment["UITEST_DISABLE_ORIENTATION_LOCK"] = "1"
        app.launchArguments += ["-fingerDrawing", "YES"]
        app.launch()

        let newButton = app.buttons["New Sketch"].firstMatch
        if newButton.waitForExistence(timeout: 8) { newButton.tap() }
        else { app.buttons["New"].firstMatch.tap() }
        let create = app.buttons["Create"]
        XCTAssertTrue(create.waitForExistence(timeout: 8))
        create.tap()
        sleep(1)

        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        let canvas = app.descendants(matching: .any)["drawingCanvas"].firstMatch
        XCTAssertTrue(canvas.waitForExistence(timeout: 5))
        let before = canvas.frame

        // Draw something so misregistration would be visible.
        let a = app.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.35))
        let b = app.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.60))
        a.press(forDuration: 0.2, thenDragTo: b, withVelocity: 120, thenHoldForDuration: 0.2)
        sleep(1)
        snapshot("panel-01-drawn-collapsed")

        // Fingers must pan (not draw) for the pull-to-flip gesture below.
        app.buttons["More options"].firstMatch.tap()
        app.buttons["actions-Prefs"].firstMatch.tap()
        app.buttons["Finger Drawing: On"].firstMatch.tap()
        openLayers(app)
        XCTAssertTrue(app.buttons["Close Layers"].firstMatch.waitForExistence(timeout: 4))
        XCTAssertEqual(before, canvas.frame)
        snapshot("panel-02-expanded")
        app.buttons["Close Layers"].firstMatch.tap()
        let indicator = app.buttons["pagesMenu"].firstMatch
        XCTAssertEqual(indicator.value as? String, "Page 1 / 1")
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.40, dy: 0.60))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.40, dy: 0.12))
        start.press(forDuration: 0.15, thenDragTo: end, withVelocity: 250, thenHoldForDuration: 0.3)
        sleep(2)
        snapshot("panel-03-after-pull")
        XCTAssertEqual(indicator.value as? String, "Page 2 / 2")
    }

    private func snapshot(_ name: String) {
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        // Also write to disk for inspection outside the .xcresult bundle.
        if let dir = ProcessInfo.processInfo.environment["SNAPSHOT_DIR"] {
            try? shot.pngRepresentation.write(to: URL(fileURLWithPath: dir)
                .appendingPathComponent("\(name).png"))
        }
    }
}

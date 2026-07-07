import XCTest

/// Regression: expanding the iPad right side panel shrinks the canvas area,
/// and the canvas must re-fit to the new size. Before the fix the canvas kept
/// the old (full-width) zoom scale, so the artwork rendered oversized/clipped
/// under the panel and the pull-to-flip page gesture (gated on being at the
/// fit scale) stopped working.
final class PanelResizeUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testCanvasRefitsWhenSidePanelExpands() throws {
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

        // The docked panel only exists on iPad / regular width.
        let expandPanel = app.buttons["Show panel"].firstMatch
        guard expandPanel.waitForExistence(timeout: 3) else {
            throw XCTSkip("No docked side panel on this device (compact width)")
        }

        // Draw something so misregistration would be visible.
        let a = app.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.35))
        let b = app.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.60))
        a.press(forDuration: 0.2, thenDragTo: b, withVelocity: 120, thenHoldForDuration: 0.2)
        sleep(1)
        snapshot("panel-01-drawn-collapsed")

        // Fingers must pan (not draw) for the pull-to-flip gesture below.
        app.buttons["Finger drawing"].firstMatch.tap()

        // Expand the right panel → canvas area shrinks → must re-fit.
        expandPanel.tap()
        sleep(2)
        snapshot("panel-02-expanded")

        // The pull-past-the-bottom-edge page gesture only fires at the fit
        // scale (zoomScale ≤ minimumZoomScale × 1.02). If the resize left the
        // canvas at the stale full-width zoom, this pull is silently ignored.
        let indicator = app.staticTexts["pageIndicator"]
        XCTAssertTrue(indicator.waitForExistence(timeout: 5))
        XCTAssertTrue(indicator.label.contains("1 / 1"))
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.40, dy: 0.60))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.40, dy: 0.12))
        start.press(forDuration: 0.15, thenDragTo: end, withVelocity: 250, thenHoldForDuration: 0.3)
        sleep(2)
        snapshot("panel-03-after-pull")
        XCTAssertTrue(indicator.label.contains("2 / 2"),
                      "pull-to-flip must still work after the panel resize (canvas re-fit to the new area)")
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

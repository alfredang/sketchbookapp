import XCTest

/// 1.11 gradient fill: the Fill tool's Linear style fills a shape (tap) and
/// an area (drag to aim) with a gradient; one undo step each. Finger input;
/// pixels are read with the self-calibrating sampler in UITestHelpers.
final class GradientFillUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func point(_ app: XCUIApplication, _ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        let c = app.descendants(matching: .any)["drawingCanvas"].firstMatch
        XCTAssertTrue(c.waitForExistence(timeout: 5))
        return c.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
    }

    private func shot(_ name: String) {
        let s = XCUIScreen.main.screenshot()
        let a = XCTAttachment(screenshot: s)
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        if let dir = ProcessInfo.processInfo.environment["SHOT_DIR"] {
            try? s.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
    }

    func testGradientFillsShapeAndArea() {
        let app = XCUIApplication()
        app.launchEnvironment["UITEST_DISABLE_ORIENTATION_LOCK"] = "1"
        app.launchArguments += ["-fingerDrawing", "YES"]
        app.launch()
        let newButton = app.buttons["New Sketch"].firstMatch
        if newButton.waitForExistence(timeout: 8) { newButton.tap() } else { app.buttons["New"].firstMatch.tap() }
        let create = app.buttons["Create"]
        XCTAssertTrue(create.waitForExistence(timeout: 8))
        create.tap()
        let undo = app.buttons["Undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 8))
        sleep(1)

        // A rectangle shape in the middle of the page.
        app.buttons["Shapes"].firstMatch.tap()
        let rectangle = app.buttons["Rectangle"].firstMatch
        if rectangle.waitForExistence(timeout: 3) { rectangle.tap() }
        let done = app.buttons["Done"].firstMatch
        if done.waitForExistence(timeout: 2) { done.tap() }
        sleep(1)
        point(app, 0.35, 0.25).press(forDuration: 0.1, thenDragTo: point(app, 0.70, 0.65),
                                     withVelocity: 200, thenHoldForDuration: 0.1)
        let add = app.buttons["Add"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        add.tap()
        sleep(1)

        // Solid fill first (a vector fill in the current, dark colour).
        let fill = app.buttons["Fill"].firstMatch
        fill.tap()
        sleep(1)
        point(app, 0.52, 0.45).tap()
        sleep(2)
        calibrateCanvasSampling(app, darkAt: 0.52, 0.45)
        XCTAssertLessThan(canvasBrightness(app, 0.52, 0.60), 90, "solid fill covers the shape")
        shot("gradient-1-solid")

        // Fill again → the dialog → Linear. The tap that closes the dialog
        // must not fill.
        fill.tap()
        let linear = app.buttons["Linear"].firstMatch
        XCTAssertTrue(linear.waitForExistence(timeout: 5), "the Fill dialog should offer Linear")
        linear.tap()
        sleep(1)
        shot("gradient-2-dialog")
        // Bottom left of the page: clear of the dialog on iPhone and iPad.
        point(app, 0.30, 0.95).tap()
        XCTAssertTrue(linear.waitForNonExistence(timeout: 4), "a tap on the page should close the dialog")

        // Tap inside the filled shape: dark at the top → light at the bottom.
        point(app, 0.52, 0.45).tap()
        sleep(2)
        let top = canvasBrightness(app, 0.52, 0.29), bottom = canvasBrightness(app, 0.52, 0.61)
        let paper = canvasBrightness(app, 0.52, 0.85)
        print("shape gradient top \(top) bottom \(bottom) paper \(paper)")
        XCTAssertLessThan(top, 90, "the gradient starts dark at the top of the shape")
        XCTAssertGreaterThan(bottom, 170, "and ends light at the bottom")
        XCTAssertGreaterThan(paper, 200, "the paper outside the shape is untouched")
        shot("gradient-3-shape")

        // Drag across the paper below the shape: the gradient follows the drag.
        point(app, 0.30, 0.85).press(forDuration: 0.1, thenDragTo: point(app, 0.80, 0.85),
                                     withVelocity: 200, thenHoldForDuration: 0.1)
        sleep(2)
        let left = canvasBrightness(app, 0.30, 0.85), right = canvasBrightness(app, 0.80, 0.85)
        let mid = canvasBrightness(app, 0.55, 0.85)
        print("area gradient left \(left) mid \(mid) right \(right)")
        XCTAssertLessThan(left, 90, "the drag start is the first colour")
        XCTAssertGreaterThan(right, 190, "the drag end is the second colour")
        XCTAssertTrue(mid > left + 30 && mid < right - 30, "and it blends in between")
        XCTAssertLessThan(canvasBrightness(app, 0.52, 0.29), 90, "the shape's gradient stays")
        shot("gradient-4-area")

        // One undo step per fill.
        undo.tap()
        sleep(1)
        XCTAssertGreaterThan(canvasBrightness(app, 0.30, 0.85), 200, "undo removes the area gradient")
        XCTAssertGreaterThan(canvasBrightness(app, 0.52, 0.61), 170, "and keeps the shape's gradient")
        undo.tap()
        sleep(1)
        XCTAssertLessThan(canvasBrightness(app, 0.52, 0.61), 90, "the next undo brings back the solid fill")
    }
}

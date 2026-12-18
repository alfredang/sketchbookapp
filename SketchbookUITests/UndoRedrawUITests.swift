import XCTest

/// Undo, then draw again: the undone line must stay gone (the "undone line
/// comes back with the next stroke" report), and redo must still work
/// until a new stroke is drawn.
final class UndoRedrawUITests: XCTestCase {

    override func setUp() { continueAfterFailure = true }

    func testUndoneStrokeStaysGoneAfterNextStroke() {
        let app = XCUIApplication()
        app.launchEnvironment["UITEST_DISABLE_ORIENTATION_LOCK"] = "1"
        app.launchArguments += ["-fingerDrawing", "YES"]
        app.launch()
        let newButton = app.buttons["New Sketch"].firstMatch
        if newButton.waitForExistence(timeout: 8) { newButton.tap() } else { app.buttons["New"].firstMatch.tap() }
        XCTAssertTrue(app.buttons["Create"].waitForExistence(timeout: 5))
        app.buttons["Create"].firstMatch.tap()
        sleep(2)

        let canvas = app.descendants(matching: .any)["drawingCanvas"].firstMatch
        XCTAssertTrue(canvas.waitForExistence(timeout: 5))
        func line(_ y: CGFloat) {
            let a = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: y))
            let z = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: y))
            a.press(forDuration: 0.05, thenDragTo: z, withVelocity: 400, thenHoldForDuration: 0)
            sleep(1)
        }
        func dark(_ y: CGFloat) -> Bool {
            // Darkest block on a short vertical scan across the line.
            let f = canvas.frame
            var best = 255.0
            var dy: CGFloat = -4
            while dy <= 4 {
                best = min(best, canvasBrightness(app, 0.5, y + dy / f.height))
                dy += 2
            }
            return best < 215
        }
        let undo = app.buttons["Undo"].firstMatch
        let redo = app.buttons["Redo"].firstMatch

        line(0.30)
        calibrateCanvasSampling(app, darkAt: 0.5, 0.30)
        line(0.45)
        line(0.60)
        XCTAssertTrue(dark(0.30) && dark(0.45) && dark(0.60), "the three lines should be drawn")

        // Undo two lines, redo one, undo it again.
        undo.tap(); sleep(1)
        undo.tap(); sleep(1)
        XCTAssertFalse(dark(0.45), "undo should remove line 2")
        XCTAssertFalse(dark(0.60), "undo should remove line 3")
        redo.tap(); sleep(1)
        XCTAssertTrue(dark(0.45), "redo should bring line 2 back")
        undo.tap(); sleep(1)
        XCTAssertFalse(dark(0.45), "undo should remove line 2 again")

        // New strokes: the undone lines must not come back.
        line(0.75)
        sleep(1)
        XCTAssertTrue(dark(0.75), "the new line should be drawn")
        XCTAssertFalse(dark(0.45), "undone line 2 came back with the next stroke")
        XCTAssertFalse(dark(0.60), "undone line 3 came back with the next stroke")
        line(0.85)
        sleep(1)
        XCTAssertFalse(dark(0.45), "undone line 2 came back")
        XCTAssertFalse(dark(0.60), "undone line 3 came back")
        XCTAssertTrue(dark(0.30) && dark(0.75) && dark(0.85))

        // Undo steps back one stroke at a time.
        undo.tap(); sleep(1)
        XCTAssertFalse(dark(0.85))
        XCTAssertTrue(dark(0.75) && dark(0.30))
    }
}

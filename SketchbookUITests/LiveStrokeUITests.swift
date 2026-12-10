import XCTest

/// 1.10: a stroke must look the same while it is drawn and after the tool
/// lifts (the "line changes when I lift the pen" report). Draws one brush of
/// each PencilKit ink type. With `TEST_RUNNER_STROKE_DIAG_DIR=<dir>` the app's
/// DEBUG probe writes, per stroke, what the canvas showed at tool-up and a
/// second later (`canvas.txt`: dark pixels and the pixels that changed).
final class LiveStrokeUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testStrokesKeepTheirLookOnLift() throws {
        let app = XCUIApplication()
        app.launchEnvironment["UITEST_DISABLE_ORIENTATION_LOCK"] = "1"
        let diag = ProcessInfo.processInfo.environment["STROKE_DIAG_DIR"]
        if let diag { app.launchEnvironment["STROKE_DIAG_DIR"] = diag }
        app.launchArguments += ["-fingerDrawing", "YES"]
        app.launch()

        let newButton = app.buttons["New Sketch"].firstMatch
        if newButton.waitForExistence(timeout: 8) { newButton.tap() } else { app.buttons["New"].firstMatch.tap() }
        XCTAssertTrue(app.buttons["Create"].waitForExistence(timeout: 5))
        app.buttons["Create"].firstMatch.tap()
        sleep(2)

        let brushes: [(String, String)] = [
            ("Studio Pen", "Inking"),        // .pen
            ("Brush Pen", "Inking"),         // .pen, strong pressure → size
            ("Fountain Pen", "Inking"),      // .fountainPen
            ("Dry Ink", "Inking"),           // .pen + strands effect
            ("Felt Tip", "Drawing"),         // .marker
            ("Neon", "Luminance"),           // .monoline + glow effect
        ]
        for (i, (brush, category)) in brushes.enumerated() {
            let y = 0.18 + CGFloat(i) * 0.1
            draw(app, brush: brush, category: category, from: (0.05, y), to: (0.45, y + 0.04))
        }
        XCTAssertTrue(app.buttons["Undo"].firstMatch.isEnabled, "strokes should be undoable")

        guard let diag else { return }
        sleep(2)
        // Each stroke: pixels that changed between tool-up and settled must
        // be a small fraction of the stroke's own pixels.
        let log = try String(contentsOfFile: diag + "/canvas.txt", encoding: .utf8)
        for line in log.split(separator: "\n") where line.contains("changed=") {
            let fields = Dictionary(uniqueKeysWithValues: line.split(separator: " ").compactMap { f -> (String, Int)? in
                let kv = f.split(separator: "=")
                guard kv.count == 2, let v = Int(kv[1]) else { return nil }
                return (String(kv[0]), v)
            })
            let ink = max(fields["darkPixels"] ?? 1, 1), changed = fields["changed"] ?? 0
            XCTAssertLessThan(Double(changed) / Double(ink), 0.08, "stroke changed on lift: \(line)")
        }
    }

    /// Every ink brush in turn (DEBUG sweep): one stroke each, measured by the
    /// canvas probe. Runs only with `TEST_RUNNER_BRUSH_SWEEP=<count>` and
    /// `TEST_RUNNER_STROKE_DIAG_DIR=<dir>`; read `canvas.txt` afterwards.
    func testEveryBrushOnLift() throws {
        let env = ProcessInfo.processInfo.environment
        guard let count = env["BRUSH_SWEEP"].flatMap(Int.init), let diag = env["STROKE_DIAG_DIR"] else {
            throw XCTSkip("set BRUSH_SWEEP and STROKE_DIAG_DIR")
        }
        let app = XCUIApplication()
        app.launchEnvironment["UITEST_DISABLE_ORIENTATION_LOCK"] = "1"
        app.launchEnvironment["STROKE_DIAG_DIR"] = diag
        app.launchEnvironment["BRUSH_SWEEP"] = "1"
        app.launchArguments += ["-fingerDrawing", "YES"]
        app.launch()
        let newButton = app.buttons["New Sketch"].firstMatch
        if newButton.waitForExistence(timeout: 8) { newButton.tap() } else { app.buttons["New"].firstMatch.tap() }
        XCTAssertTrue(app.buttons["Create"].waitForExistence(timeout: 5))
        app.buttons["Create"].firstMatch.tap()
        sleep(2)
        let canvas = app.descendants(matching: .any)["drawingCanvas"].firstMatch
        for i in 0..<count {
            let row = CGFloat(i % 9), col = CGFloat((i / 9) % 2)
            let y = 0.12 + row * 0.09
            let x = 0.08 + col * 0.46
            canvas.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
                .press(forDuration: 0.1, thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: x + 0.36, dy: y + 0.04)),
                       withVelocity: 300, thenHoldForDuration: 0.05)
            sleep(i % 18 == 17 ? 4 : 2)   // the sweep opens a new page every 18
        }
    }

    /// iPad: the top bar's Undo button, and a one-finger double-tap on the
    /// canvas undoes while fingers don't draw.
    func testTopBarUndoAndDoubleTapUndo() throws {
        let app = XCUIApplication()
        app.launchEnvironment["UITEST_DISABLE_ORIENTATION_LOCK"] = "1"
        app.launchArguments += ["-fingerDrawing", "YES"]
        app.launch()
        let newButton = app.buttons["New Sketch"].firstMatch
        if newButton.waitForExistence(timeout: 8) { newButton.tap() } else { app.buttons["New"].firstMatch.tap() }
        XCTAssertTrue(app.buttons["Create"].waitForExistence(timeout: 5))
        app.buttons["Create"].firstMatch.tap()
        sleep(2)
        let undo = app.buttons["topUndo"].firstMatch
        guard undo.waitForExistence(timeout: 3) else { throw XCTSkip("the top-bar Undo is iPad only") }
        XCTAssertFalse(undo.isEnabled)

        let canvas = app.descendants(matching: .any)["drawingCanvas"].firstMatch
        for y in [0.35, 0.55] {
            canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: y))
                .press(forDuration: 0.1, thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: y + 0.05)),
                       withVelocity: 300, thenHoldForDuration: 0.05)
            sleep(1)
        }
        XCTAssertTrue(undo.isEnabled)
        undo.tap()
        sleep(1)
        XCTAssertTrue(undo.isEnabled, "one stroke should be left")

        // Fingers stop drawing → a one-finger double-tap undoes.
        app.buttons["More options"].firstMatch.tap()
        let finger = app.buttons["Finger Drawing: On"].firstMatch
        XCTAssertTrue(finger.waitForExistence(timeout: 3))
        finger.tap()
        sleep(1)
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8)).doubleTap()
        sleep(1)
        XCTAssertFalse(undo.isEnabled, "double-tap should undo the last stroke")
    }

    /// Actions → Pressure and Smoothing: the curve editor takes a new point
    /// and resets; the sliders and the gesture toggle are there.
    func testPressureAndSmoothingSettings() {
        let app = XCUIApplication()
        app.launchEnvironment["UITEST_DISABLE_ORIENTATION_LOCK"] = "1"
        app.launchArguments += ["-fingerDrawing", "YES"]
        app.launch()
        let newButton = app.buttons["New Sketch"].firstMatch
        if newButton.waitForExistence(timeout: 8) { newButton.tap() } else { app.buttons["New"].firstMatch.tap() }
        XCTAssertTrue(app.buttons["Create"].waitForExistence(timeout: 5))
        app.buttons["Create"].firstMatch.tap()
        sleep(2)

        app.buttons["More options"].firstMatch.tap()
        let item = app.buttons["Pressure and Smoothing"].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 3))
        item.tap()
        let curve = app.descendants(matching: .any)["pressureCurve"].firstMatch
        XCTAssertTrue(curve.waitForExistence(timeout: 3))
        // Settings persist between runs: start from the linear curve.
        if curve.value as? String != "Linear" { app.buttons["Reset Curve"].firstMatch.tap() }
        XCTAssertEqual(curve.value as? String, "Linear")
        // Drag the middle of the curve upwards: a lighter touch.
        let mid = curve.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        mid.press(forDuration: 0.05, thenDragTo: curve.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.25)))
        XCTAssertNotEqual(curve.value as? String, "Linear", "dragging the curve should add a point")
        app.buttons["Reset Curve"].firstMatch.tap()
        XCTAssertEqual(curve.value as? String, "Linear")
        // Form rows below the fold only exist once scrolled to (iPhone).
        for name in ["Stabilization", "Motion Filtering", "Pressure Smoothing"] {
            var tries = 0
            while !app.sliders[name].exists && tries < 4 { app.swipeUp(velocity: .slow); tries += 1 }
            XCTAssertTrue(app.sliders[name].exists, "missing slider \(name)")
        }
        var tries = 0
        let pencilTap = app.descendants(matching: .any)["pencilDoubleTap"].firstMatch
        while !pencilTap.exists && tries < 4 { app.swipeUp(velocity: .slow); tries += 1 }
        XCTAssertTrue(pencilTap.exists, "missing the Apple Pencil double-tap setting")
        app.buttons["Done"].firstMatch.tap()
    }

    private func draw(_ app: XCUIApplication, brush: String, category: String,
                      from: (CGFloat, CGFloat), to: (CGFloat, CGFloat)) {
        if !app.buttons["\(category) brushes"].firstMatch.exists {
            app.buttons["Brushes"].firstMatch.tap()
            sleep(1)
        }
        app.buttons["\(category) brushes"].firstMatch.tap()
        sleep(1)
        let b = app.buttons[brush].firstMatch
        var tries = 0
        while !(b.waitForExistence(timeout: 2) && b.isHittable) && tries < 6 {
            let col = app.scrollViews.element(boundBy: max(app.scrollViews.count - 1, 0))
            col.swipeUp(velocity: .slow); tries += 1
        }
        XCTAssertTrue(b.exists, "missing brush \(brush)")
        b.tap()
        sleep(1)
        let done = app.buttons["Done"].firstMatch
        if done.waitForExistence(timeout: 1) { done.tap(); sleep(1) }
        let canvas = app.descendants(matching: .any)["drawingCanvas"].firstMatch
        let target: XCUIElement = canvas.exists ? canvas : app
        let a = target.coordinate(withNormalizedOffset: CGVector(dx: from.0 + 0.2, dy: from.1))
        let z = target.coordinate(withNormalizedOffset: CGVector(dx: to.0 + 0.2, dy: to.1))
        a.press(forDuration: 0.1, thenDragTo: z, withVelocity: 300, thenHoldForDuration: 0.05)
        sleep(2)
    }
}

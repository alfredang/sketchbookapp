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
        if let diag {
            try? FileManager.default.removeItem(atPath: diag + "/canvas.txt")
            app.launchEnvironment["STROKE_DIAG_DIR"] = diag
        }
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
            // 1.11: plain brushes draw directly with PencilKit (never replaced).
            ("Soft Graphite", "Sketching"),  // .pencil
            ("Charcoal", "Charcoals"),       // .pencil
            ("Soft Pastel", "Artistic"),     // .crayon
            ("Wet Blend", "Painting"),       // .watercolor → pen (1.12)
            // 1.12: marker ink paints as opaque pen (OpaqueInk); this one
            // crosses the strokes above, where marker ink used to multiply
            // with the paint beneath on lift.
            ("Acrylic", "Painting"),         // .marker → pen tool
        ]
        for (i, (brush, category)) in brushes.enumerated() {
            if brush == "Acrylic" {
                draw(app, brush: brush, category: category, from: (0.12, 0.12), to: (0.20, 0.80))
                continue
            }
            let y = 0.14 + CGFloat(i) * 0.075
            draw(app, brush: brush, category: category, from: (0.05, y), to: (0.45, y + 0.04))
        }
        XCTAssertTrue(app.buttons["Undo"].firstMatch.isEnabled, "strokes should be undoable")

        guard let diag else { return }
        sleep(2)
        // Each stroke: pixels that changed between tool-up and settled, as a
        // fraction of the canvas ink. One "settled" line per stroke, in the
        // order drawn (the blank first page has no ink).
        let log = try String(contentsOfFile: diag + "/canvas.txt", encoding: .utf8)
        var seen = Set<String>()
        var results: [(Int, Int)] = []
        for line in log.split(separator: "\n") where line.contains("changed=") {
            let fields = Dictionary(uniqueKeysWithValues: line.split(separator: " ").compactMap { f -> (String, Int)? in
                let kv = f.split(separator: "=")
                guard kv.count == 2, let v = Int(kv[1]) else { return nil }
                return (String(kv[0]), v)
            })
            let id = String(line.split(separator: ":")[0])
            guard (fields["darkPixels"] ?? 0) > 0, seen.insert(id).inserted else { continue }
            results.append((fields["darkPixels"] ?? 1, fields["changed"] ?? 0))
        }
        XCTAssertEqual(results.count, brushes.count, "one measurement per stroke")
        for ((brush, _), (ink, changed)) in zip(brushes, results) {
            let ratio = Double(changed) / Double(max(ink, 1))
            // Brushes the app draws itself commit exactly what was shown.
            // Plain brushes draw directly with PencilKit and are never
            // replaced; PencilKit's own live ink differs slightly from its
            // finished render (Fountain Pen edge, watercolor tip), which the
            // app cannot change.
            // 1.12: marker / watercolor brushes (Felt Tip, Acrylic, Wet Blend) paint
            // with PencilKit's opaque pen ink directly; held to the strict limit.
            let direct = !["Dry Ink", "Neon", "Felt Tip", "Acrylic", "Wet Blend"].contains(brush)
            XCTAssertLessThan(ratio, direct ? 0.12 : 0.02, "\(brush) changed on lift: \(changed) of \(ink) px")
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

    /// The sidebar Undo button and a one-finger double-tap on the
    /// canvas undoes while fingers don't draw.
    func testSidebarUndoAndDoubleTapUndo() throws {
        let app = XCUIApplication()
        app.launchEnvironment["UITEST_DISABLE_ORIENTATION_LOCK"] = "1"
        app.launchArguments += ["-fingerDrawing", "YES"]
        app.launch()
        let newButton = app.buttons["New Sketch"].firstMatch
        if newButton.waitForExistence(timeout: 8) { newButton.tap() } else { app.buttons["New"].firstMatch.tap() }
        XCTAssertTrue(app.buttons["Create"].waitForExistence(timeout: 5))
        app.buttons["Create"].firstMatch.tap()
        sleep(2)
        let undo = app.buttons["Undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 4))
        XCTAssertFalse(undo.isEnabled)

        let canvas = app.descendants(matching: .any)["drawingCanvas"].firstMatch
        if UIDevice.current.userInterfaceIdiom == .pad {
            let frame = canvas.frame
            openLayers(app)
            let close = app.buttons["Close Layers"].firstMatch
            XCTAssertTrue(close.waitForExistence(timeout: 4))
            canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.6)).tap()
            XCTAssertTrue(close.waitForNonExistence(timeout: 3))
            XCTAssertEqual(canvas.frame, frame)
            XCTAssertFalse(undo.isEnabled, "The dismissal must not leave a dot")
            app.buttons["Show panel"].firstMatch.tap()
            let quick = app.staticTexts["Quick Tools"].firstMatch
            XCTAssertTrue(quick.waitForExistence(timeout: 4))
            canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5)).tap()
            XCTAssertTrue(quick.waitForNonExistence(timeout: 3))
            XCTAssertFalse(undo.isEnabled)
        }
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

        // A double-tap must not create two dots or consume extra undo steps.
        let target = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
        target.doubleTap()
        sleep(1)
        XCTAssertFalse(undo.isEnabled, "Finger Drawing double-tap must undo without dots")
        let redo = app.buttons["Redo"].firstMatch
        XCTAssertTrue(redo.isEnabled)
        redo.tap()
        sleep(1)
        XCTAssertTrue(undo.isEnabled)
        XCTAssertTrue(redo.isEnabled, "The earlier sidebar Undo must still be redoable")
        redo.tap()
        sleep(1)
        XCTAssertFalse(redo.isEnabled, "Only the two original strokes should be redoable")
        undo.tap()
        sleep(1)
        XCTAssertTrue(undo.isEnabled, "One stroke should remain for Pencil-only mode")
        // Fingers stop drawing → a one-finger double-tap undoes.
        app.buttons["More options"].firstMatch.tap()
        app.buttons["actions-Prefs"].firstMatch.tap()
        let finger = app.buttons["Finger Drawing: On"].firstMatch
        XCTAssertTrue(finger.waitForExistence(timeout: 3))
        finger.tap()
        sleep(1)
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8)).doubleTap()
        sleep(1)
        XCTAssertFalse(undo.isEnabled, "double-tap should undo the last stroke")
        XCTAssertTrue(app.buttons["Redo"].firstMatch.isEnabled)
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
        app.buttons["actions-Prefs"].firstMatch.tap()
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

    /// Strokes drawn in quick succession: each one is committed exactly
    /// once (the "extra / duplicated lines" report), none is lost, and none
    /// is left with its hidden live ink. Needs `TEST_RUNNER_STROKE_DIAG_DIR`
    /// for the stroke count; without it, checks only that drawing works.
    func testQuickStrokesCommitOnceEach() throws {
        let app = XCUIApplication()
        app.launchEnvironment["UITEST_DISABLE_ORIENTATION_LOCK"] = "1"
        let diag = ProcessInfo.processInfo.environment["STROKE_DIAG_DIR"]
        if let diag {
            try? FileManager.default.removeItem(atPath: diag + "/canvas.txt")
            app.launchEnvironment["STROKE_DIAG_DIR"] = diag
        }
        app.launchArguments += ["-fingerDrawing", "YES"]
        app.launch()
        let newButton = app.buttons["New Sketch"].firstMatch
        if newButton.waitForExistence(timeout: 8) { newButton.tap() } else { app.buttons["New"].firstMatch.tap() }
        XCTAssertTrue(app.buttons["Create"].waitForExistence(timeout: 5))
        app.buttons["Create"].firstMatch.tap()
        sleep(2)

        var drawn = 0
        for (brush, category) in [("Studio Pen", "Inking"), ("Neon", "Luminance")] {
            pickBrush(app, brush: brush, category: category)
            let canvas = app.descendants(matching: .any)["drawingCanvas"].firstMatch
            let target: XCUIElement = canvas.exists ? canvas : app
            // A zigzag of short strokes with no pause between them.
            for i in 0..<6 {
                let x = 0.2 + CGFloat(i) * 0.1, y: CGFloat = brush == "Neon" ? 0.6 : 0.3
                let a = target.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
                let z = target.coordinate(withNormalizedOffset: CGVector(dx: x + 0.07, dy: y + (i.isMultiple(of: 2) ? 0.12 : -0.12)))
                a.press(forDuration: 0.02, thenDragTo: z, withVelocity: 900, thenHoldForDuration: 0)
            }
            drawn += brush == "Neon" ? 0 : 6
            sleep(2)
        }
        XCTAssertTrue(app.buttons["Undo"].firstMatch.isEnabled, "strokes should be undoable")

        guard let diag else { return }
        sleep(2)
        let log = try String(contentsOfFile: diag + "/canvas.txt", encoding: .utf8)
        let settled = log.split(separator: "\n").filter { $0.contains("-settled") && $0.contains("strokes=") }
        let last = try XCTUnwrap(settled.last, "no settled probe line")
        func field(_ name: String, in line: Substring) -> Int? {
            line.split(separator: " ").first { $0.hasPrefix(name + "=") }.flatMap { Int($0.dropFirst(name.count + 1)) }
        }
        XCTAssertEqual(field("hidden", in: last), 0, "a stroke kept its hidden live ink: \(last)")
        // Studio Pen: one stroke per touch. Neon (glow): each touch commits
        // its glow layers, the same number every time.
        let total = try XCTUnwrap(field("strokes", in: last))
        XCTAssertEqual((total - drawn) % 6, 0, "Neon strokes committed unevenly: \(last)")
        XCTAssertGreaterThan(total, drawn, "Neon strokes missing: \(last)")
        let afterPen = settled.first { field("strokes", in: $0) == drawn }
        XCTAssertNotNil(afterPen, "Studio Pen did not commit exactly \(drawn) strokes:\n\(settled.joined(separator: "\n"))")
    }

    private func pickBrush(_ app: XCUIApplication, brush: String, category: String) {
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
    }

    /// Solid Colour (Brush Settings): opaque pen ink drawn directly by
    /// PencilKit, so a solid stroke must not change at all when the tool lifts
    /// (Codex's first version redrew it on lift: the "jump"). Includes an
    /// effect brush (Dry Ink), whose effects Solid Colour turns off.
    func testSolidColourDoesNotChangeOnLift() throws {
        let diag = try XCTUnwrap(ProcessInfo.processInfo.environment["STROKE_DIAG_DIR"],
                                 "set TEST_RUNNER_STROKE_DIAG_DIR")
        let app = XCUIApplication()
        app.launchEnvironment["UITEST_DISABLE_ORIENTATION_LOCK"] = "1"
        try? FileManager.default.removeItem(atPath: diag + "/canvas.txt")
        app.launchEnvironment["STROKE_DIAG_DIR"] = diag
        app.launchArguments += ["-fingerDrawing", "YES"]
        app.launch()
        let newButton = app.buttons["New Sketch"].firstMatch
        if newButton.waitForExistence(timeout: 8) { newButton.tap() } else { app.buttons["New"].firstMatch.tap() }
        XCTAssertTrue(app.buttons["Create"].waitForExistence(timeout: 5))
        app.buttons["Create"].firstMatch.tap()
        sleep(2)

        let brushes = [("Felt Tip", "Drawing"), ("Studio Pen", "Inking"), ("Dry Ink", "Inking")]
        for (i, (brush, category)) in brushes.enumerated() {
            if !app.buttons["\(category) brushes"].firstMatch.exists {
                app.buttons["Brushes"].firstMatch.tap(); sleep(1)
            }
            app.buttons["\(category) brushes"].firstMatch.tap(); sleep(1)
            let b = app.buttons[brush].firstMatch
            XCTAssertTrue(b.waitForExistence(timeout: 5), "missing brush \(brush)")
            b.tap(); sleep(1)
            app.buttons["Brush Settings"].firstMatch.tap(); sleep(1)
            let solid = app.switches["Solid Colour"].firstMatch
            XCTAssertTrue(solid.waitForExistence(timeout: 5), "no Solid Colour switch")
            if (solid.value as? String) != "1" { solid.tap(); sleep(1) }
            if (solid.value as? String) != "1" {
                // The switch itself sits at the trailing edge of the row.
                solid.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap(); sleep(1)
            }
            XCTAssertEqual(solid.value as? String, "1", "Solid Colour should be on for \(brush)")
            app.navigationBars.buttons["Done"].firstMatch.tap(); sleep(1)
            let done = app.buttons["Done"].firstMatch
            if done.waitForExistence(timeout: 1) { done.tap(); sleep(1) }
            let canvas = app.descendants(matching: .any)["drawingCanvas"].firstMatch
            let target: XCUIElement = canvas.exists ? canvas : app
            let y = 0.25 + CGFloat(i) * 0.15
            target.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: y))
                .press(forDuration: 0.1, thenDragTo: target.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: y + 0.04)),
                       withVelocity: 300, thenHoldForDuration: 0.05)
            sleep(2)
        }
        sleep(2)
        let log = try String(contentsOfFile: diag + "/canvas.txt", encoding: .utf8)
        var seen = Set<String>()
        var results: [(Int, Int)] = []
        for line in log.split(separator: "\n") where line.contains("changed=") {
            let fields = Dictionary(uniqueKeysWithValues: line.split(separator: " ").compactMap { f -> (String, Int)? in
                let kv = f.split(separator: "=")
                guard kv.count == 2, let v = Int(kv[1]) else { return nil }
                return (String(kv[0]), v)
            })
            let id = String(line.split(separator: ":")[0])
            guard (fields["darkPixels"] ?? 0) > 0, seen.insert(id).inserted else { continue }
            results.append((fields["darkPixels"] ?? 1, fields["changed"] ?? 0))
        }
        XCTAssertEqual(results.count, brushes.count, "one measurement per stroke")
        for ((brush, _), (ink, changed)) in zip(brushes, results) {
            let ratio = Double(changed) / Double(max(ink, 1))
            print("solid \(brush): changed \(changed) of \(ink) px")
            XCTAssertLessThan(ratio, 0.02, "solid \(brush) changed on lift: \(changed) of \(ink) px")
        }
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

import XCTest

/// iPad landscape: document tools on the left, painting tools on the right, and
/// everything they open appears beside its panel without moving the canvas.
final class SidePanelUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func testPanelsOpenFromTheSides() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        let app = XCUIApplication()
        app.launchArguments += ["-fingerDrawing", "YES"]
        app.launch()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let newSketch = app.buttons["New Sketch"].firstMatch
        if newSketch.waitForExistence(timeout: 8) { newSketch.tap() } else { app.buttons["New"].firstMatch.tap() }
        XCTAssertTrue(app.buttons["Create"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["Create"].firstMatch.tap()
        let canvas = app.descendants(matching: .any)["drawingCanvas"].firstMatch
        XCTAssertTrue(canvas.waitForExistence(timeout: 8))
        let window = app.windows.firstMatch
        expectation(for: NSPredicate { _, _ in window.frame.width > window.frame.height }, evaluatedWith: window)
        waitForExpectations(timeout: 6)
        sleep(1)
        let page = canvas.frame, middle = window.frame.midX

        for label in ["Back", "More options", "Adjustments", "shareMenu", "pagesMenu", "Show panel", "Undo", "Redo"] {
            let b = app.buttons[label].firstMatch
            XCTAssertTrue(b.exists && b.isHittable, "\(label) should be on screen")
            XCTAssertLessThan(b.frame.maxX, page.minX + 2, "\(label) belongs in the left panel")
            XCTAssertTrue(window.frame.contains(b.frame), "\(label) is cut off")
        }
        for label in ["Brushes", "Smudge", "Eraser", "Shapes", "Fill", "Layers", "Colour", "Select", "Transform"] {
            let b = app.buttons[label].firstMatch
            XCTAssertTrue(b.exists && b.isHittable, "\(label) should be on screen")
            XCTAssertGreaterThan(b.frame.minX, page.maxX - 2, "\(label) belongs in the right panel")
        }
        shot("1-panels")

        // Something to select later.
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.4))
            .press(forDuration: 0.1, thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: 0.6)),
                   withVelocity: 400, thenHoldForDuration: 0.05)
        sleep(1)

        // Select: a dialog on the right; the page does not move.
        let status = app.staticTexts["selectionStatus"].firstMatch
        app.buttons["Select"].firstMatch.tap()
        XCTAssertTrue(status.waitForExistence(timeout: 3))
        sleep(1)
        shot("2-select")
        XCTAssertGreaterThan(status.frame.minX, middle)
        XCTAssertEqual(canvas.frame, page, "Select must not move the page")
        app.buttons["Rectangle selection"].firstMatch.tap()
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.3))
            .press(forDuration: 0.1, thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.7)),
                   withVelocity: 400, thenHoldForDuration: 0.05)
        let apply = app.buttons["Apply transform"].firstMatch
        XCTAssertTrue(apply.waitForExistence(timeout: 4), "nothing was selected")
        sleep(1)
        shot("2b-selected")
        XCTAssertTrue(apply.isHittable && window.frame.contains(apply.frame), "the dialog is cut off")
        XCTAssertEqual(canvas.frame, page)
        apply.tap()
        app.buttons["Close Select"].firstMatch.tap()
        XCTAssertTrue(status.waitForNonExistence(timeout: 3))
        app.buttons["Select"].firstMatch.tap()
        XCTAssertTrue(status.waitForExistence(timeout: 3), "tapping Select again brings the dialog back")
        app.buttons["Brushes"].firstMatch.tap()
        XCTAssertTrue(status.waitForNonExistence(timeout: 3))
        app.buttons["Close Brushes"].firstMatch.tap()

        // Fill and Smudge options open on the right.
        app.buttons["Fill"].firstMatch.tap()
        app.buttons["Fill"].firstMatch.tap()
        sleep(1)
        shot("3-fill")
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).tap()
        sleep(1)
        app.buttons["Smudge"].firstMatch.tap()
        app.buttons["Smudge"].firstMatch.tap()
        let wet = app.switches["Wet Paint"].firstMatch
        XCTAssertTrue(wet.waitForExistence(timeout: 3))
        sleep(1)
        shot("4-smudge")
        XCTAssertGreaterThan(wet.frame.minX, middle)
        XCTAssertLessThan(wet.frame.maxX, page.maxX + 2, "Smudge options run off the screen")
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).tap()
        sleep(1)

        // Left panel: Actions, Adjustments and Quick Tools open on the left.
        for (button, title) in [("More options", "Actions"), ("Adjustments", "Adjustments")] {
            app.buttons[button].firstMatch.tap()
            let close = app.buttons["Close \(title)"].firstMatch
            XCTAssertTrue(close.waitForExistence(timeout: 3))
            sleep(1)
            shot("5-\(title)")
            XCTAssertLessThan(close.frame.maxX, middle, "\(title) should open on the left")
            XCTAssertGreaterThan(app.staticTexts[title].firstMatch.frame.minX, page.minX - 2)
            close.tap()
            XCTAssertTrue(close.waitForNonExistence(timeout: 3))
        }
        app.buttons["Show panel"].firstMatch.tap()
        let quick = app.staticTexts["Quick Tools"].firstMatch
        XCTAssertTrue(quick.waitForExistence(timeout: 3))
        shot("6-quick-tools")
        XCTAssertLessThan(quick.frame.maxX, middle)
        app.buttons["Close Quick Tools"].firstMatch.tap()
        XCTAssertEqual(canvas.frame, page)
    }

    /// Every dialog has the same header in the same place, on its own side,
    /// fully on screen, and never moves the page.
    func testDialogsShareOneDesign() throws { try checkDialogs(dark: false) }
    func testDialogsShareOneDesignInDark() throws { try checkDialogs(dark: true) }

    private func checkDialogs(dark: Bool) throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        let app = XCUIApplication()
        app.launchArguments += ["-fingerDrawing", "YES", "-theme", dark ? "dark" : "light"]
        app.launch()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let newSketch = app.buttons["New Sketch"].firstMatch
        if newSketch.waitForExistence(timeout: 8) { newSketch.tap() } else { app.buttons["New"].firstMatch.tap() }
        XCTAssertTrue(app.buttons["Create"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["Create"].firstMatch.tap()
        let canvas = app.descendants(matching: .any)["drawingCanvas"].firstMatch
        XCTAssertTrue(canvas.waitForExistence(timeout: 8))
        let window = app.windows.firstMatch
        expectation(for: NSPredicate { _, _ in window.frame.width > window.frame.height }, evaluatedWith: window)
        waitForExpectations(timeout: 6)
        sleep(1)
        let page = canvas.frame, middle = window.frame.midX

        // Buttons to tap, the title of the dialog, and a row near its end.
        let left: [([String], String, String)] = [
            (["More options"], "Actions", "Paste"), (["Adjustments"], "Adjustments", "Curves"),
            (["shareMenu"], "Share", "Time-lapse Video (30 s)"), (["pagesMenu"], "Pages", "Delete All Pages"),
            (["Show panel"], "Quick Tools", "Replay"), (["Size options"], "Brush Size", "Eyedropper"),
        ]
        let right: [([String], String, String)] = [
            (["Brushes"], "Brushes", "Brush Settings"), (["Shapes"], "Shapes", "Rectangle"),
            (["Layers"], "Layers", "Add Layer"), (["Colour"], "Colour", "colorPanelEyedropper"),
            (["Transform"], "Transform", "Fit to Canvas"), (["Smudge", "Smudge"], "Smudge", "Eyedropper"),
            (["Fill", "Fill"], "Fill", "Reset Threshold"),
        ]
        var top: CGFloat?
        for (onLeft, list) in [(true, left), (false, right)] {
            for (n, (buttons, title, row)) in list.enumerated() {
                for b in buttons { app.buttons[b].firstMatch.tap(); usleep(400_000) }
                let close = app.buttons["Close \(title)"].firstMatch
                XCTAssertTrue(close.waitForExistence(timeout: 4), "\(title) did not open")
                sleep(1)
                shot("\(dark ? "d" : "l")-\(onLeft ? "a" : "b")\(n)-\(title)")
                XCTAssertTrue(app.buttons[row].firstMatch.exists, "\(row) is missing from \(title)")
                let f = close.frame
                XCTAssertTrue(window.frame.contains(f), "\(title) is cut off")
                XCTAssertTrue(onLeft ? f.maxX < middle : f.maxX > middle && f.maxX < page.maxX + 2, "\(title) is on the wrong side")
                XCTAssertEqual(f.height, 44, accuracy: 1)
                top = top ?? f.minY
                XCTAssertEqual(f.minY, top ?? 0, accuracy: 1, "\(title) starts at another height")
                XCTAssertEqual(canvas.frame, page, "\(title) must not move the page")
                close.tap()
                XCTAssertTrue(close.waitForNonExistence(timeout: 3), "\(title) did not close")
            }
        }

        // The rows work: a page is added, and the thumbnails open on the left.
        app.buttons["pagesMenu"].firstMatch.tap()
        app.buttons["Add Page After"].firstMatch.tap()
        XCTAssertEqual(app.buttons["pagesMenu"].firstMatch.value as? String, "Page 2 / 2")
        app.buttons["pagesMenu"].firstMatch.tap()
        app.buttons["Show Pages"].firstMatch.tap()
        let hide = app.buttons["Hide pages"].firstMatch
        XCTAssertTrue(hide.waitForExistence(timeout: 3))
        sleep(1)
        shot("\(dark ? "d" : "l")-z1-pages")
        hide.tap()
        app.buttons["Adjustments"].firstMatch.tap()
        app.buttons["Curves"].firstMatch.tap()
        XCTAssertTrue(app.buttons["All Adjustments"].firstMatch.waitForExistence(timeout: 4))
        sleep(1)
        shot("\(dark ? "d" : "l")-z2-curves")
    }

    /// iPhone and portrait iPad have no side panels: the same dialogs open as
    /// popovers or sheets and must fit the screen.
    func testPopoversFitWithoutSidePanels() {
        let app = XCUIApplication()
        app.launchArguments += ["-fingerDrawing", "YES"]
        app.launchEnvironment["UITEST_DISABLE_ORIENTATION_LOCK"] = "1"
        app.launch()
        let newSketch = app.buttons["New Sketch"].firstMatch
        if newSketch.waitForExistence(timeout: 8) { newSketch.tap() } else { app.buttons["New"].firstMatch.tap() }
        XCTAssertTrue(app.buttons["Create"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["Create"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["drawingCanvas"].firstMatch.waitForExistence(timeout: 8))
        let window = app.windows.firstMatch.frame
        for (n, (buttons, title, row)) in [
            (["Size options"], "Brush Size", "Eyedropper"), (["Fill", "Fill"], "Fill", "Reset Threshold"),
            (["More options"], "Actions", "actions-Prefs"), (["Adjustments"], "Adjustments", "Curves"),
        ].enumerated() {
            for b in buttons { app.buttons[b].firstMatch.tap(); usleep(500_000) }
            let close = app.buttons["Close \(title)"].firstMatch
            XCTAssertTrue(close.waitForExistence(timeout: 4), "\(title) did not open")
            let last = app.buttons[row].firstMatch
            XCTAssertTrue(last.exists, "\(row) is missing from \(title)")
            if title == "Actions" { last.tap() }
            if title == "Adjustments" { last.tap(); sleep(1) }
            sleep(1)
            shot("p\(n)-\(title)")
            XCTAssertTrue(window.contains(close.frame), "\(title) is cut off")
            close.tap()
            XCTAssertTrue(close.waitForNonExistence(timeout: 4), "\(title) did not close")
        }
    }

    func testTutorialKeepsTheSidePanels() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        let app = XCUIApplication()
        app.launch()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        XCTAssertTrue(app.buttons["Tutorials"].firstMatch.waitForExistence(timeout: 8))
        app.buttons["Tutorials"].firstMatch.tap()
        app.buttons["tutorial-panda"].firstMatch.tap()
        let canvas = app.descendants(matching: .any)["drawingCanvas"].firstMatch
        XCTAssertTrue(canvas.waitForExistence(timeout: 8))
        sleep(3)
        shot("8-tutorial")
        // The tutorial card has a Back button too: Gallery is the one in the panel.
        let back = app.buttons.matching(identifier: "Back").allElementsBoundByIndex
        XCTAssertTrue(back.contains { $0.frame.maxX < canvas.frame.minX + 2 }, "Gallery belongs in the left panel")
        XCTAssertGreaterThan(app.buttons["Brushes"].firstMatch.frame.minX, canvas.frame.maxX - 2)
    }
}

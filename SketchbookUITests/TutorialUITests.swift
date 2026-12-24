import XCTest

/// The Cute Panda tutorial: start it from the gallery, step through with the
/// guide on the canvas, draw and fill a step, and finish.
final class TutorialUITests: XCTestCase {

    override func setUp() { continueAfterFailure = true }

    func testBrushCanvasDismissal() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        let app = XCUIApplication()
        app.launchArguments += ["-fingerDrawing", "YES"]
        app.launch()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        XCTAssertTrue(app.buttons["Tutorials"].firstMatch.waitForExistence(timeout: 8))
        app.buttons["Tutorials"].firstMatch.tap()
        app.buttons["tutorial-panda"].firstMatch.tap()
        let canvas = app.descendants(matching: .any)["drawingCanvas"].firstMatch
        XCTAssertTrue(canvas.waitForExistence(timeout: 8))
        let undo = app.buttons["Undo"].firstMatch
        let brushes = app.buttons["Brushes"].firstMatch
        let close = app.buttons["Close Brushes"].firstMatch
        let start = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.24, dy: 0.5))
        let end = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.6))
        let frame = canvas.frame
        XCTAssertFalse(undo.isEnabled)
        for moving in [false, true] {
            brushes.tap()
            XCTAssertTrue(close.waitForExistence(timeout: 4))
            if moving {
                start.press(forDuration: 0.1, thenDragTo: end)
            } else {
                start.tap()
            }
            XCTAssertTrue(close.waitForNonExistence(timeout: 3))
            XCTAssertEqual(canvas.frame, frame)
            XCTAssertFalse(undo.isEnabled, "Closing Brushes must leave the page untouched")
        }
        start.press(forDuration: 0.1, thenDragTo: end)
        expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: undo)
        waitForExpectations(timeout: 5)
    }

    func testLayerStack() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        let app = XCUIApplication()
        app.launch()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        XCTAssertTrue(app.buttons["Tutorials"].firstMatch.waitForExistence(timeout: 8))
        app.buttons["Tutorials"].firstMatch.tap()
        app.buttons["tutorial-panda"].firstMatch.tap()
        let layers = app.buttons["Layers"].firstMatch
        XCTAssertTrue(layers.waitForExistence(timeout: 8))
        layers.tap()
        let add = app.buttons["Add Layer"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 4))
        add.tap()
        let first = app.staticTexts["Layer 1"].firstMatch
        let second = app.staticTexts["Layer 2"].firstMatch
        XCTAssertTrue(second.waitForExistence(timeout: 3))
        XCTAssertLessThan(second.frame.midY, first.frame.midY)
        first.tap()
        add.tap()
        let third = app.staticTexts["Layer 3"].firstMatch
        XCTAssertTrue(third.waitForExistence(timeout: 3))
        XCTAssertLessThan(second.frame.midY, third.frame.midY)
        XCTAssertLessThan(third.frame.midY, first.frame.midY)
        attach(app, "stack")
        app.buttons["Show layer masks"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Show layer artwork"].firstMatch.waitForExistence(timeout: 3))
        attach(app, "masks")
    }

    func testTutorialWorkspaceAndActions() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        let app = XCUIApplication()
        app.launchArguments += ["-tutorialCardCollapsed", "NO", "-brushBar.right", "YES", "-brushBar.hidden", "YES"]
        app.launch()
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        XCTAssertTrue(app.buttons["Tutorials"].firstMatch.waitForExistence(timeout: 8))
        app.buttons["Tutorials"].firstMatch.tap()
        app.buttons["tutorial-panda"].firstMatch.tap()
        let canvas = app.descendants(matching: .any)["drawingCanvas"].firstMatch
        XCTAssertTrue(canvas.waitForExistence(timeout: 8))
        sleep(1)
        let frame = canvas.frame
        let undo = app.buttons["Undo"].firstMatch
        let redo = app.buttons["Redo"].firstMatch
        // Legacy preferences must no longer hide or relocate the left ribbon.
        XCTAssertFalse(app.buttons["Hide brush controls"].exists)
        XCTAssertFalse(app.buttons["Show brush controls"].exists)
        XCTAssertTrue(app.buttons["sidebarEyedropper"].exists)
        XCTAssertTrue(undo.exists && redo.exists)
        XCTAssertLessThan(undo.frame.midX, frame.minX)
        XCTAssertGreaterThan(redo.frame.midY, undo.frame.midY)
        // The painting tools sit in the right panel, beside the page.
        XCTAssertGreaterThan(app.buttons["Layers"].firstMatch.frame.midX, frame.maxX)
        attach(app, "tutorial-workspace")
        app.buttons["Adjustments"].firstMatch.tap()
        let list = app.scrollViews["adjustmentList"].firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 4))
        attach(app, "adjustments")
        let names = ["Hue, Saturation, Brightness", "Colour Balance", "Curves", "Gradient Map",
                     "Gaussian Blur", "Motion Blur", "Perspective Blur", "Noise", "Sharpen",
                     "Bloom", "Glitch", "Halftone", "Chromatic Aberration", "Liquify", "Clone",
                     "Opacity", "Gradient Fill"]
        XCTAssertEqual(list.buttons.allElementsBoundByIndex.map { $0.label }, names)
        list.buttons["Hue, Saturation, Brightness"].firstMatch.tap()
        XCTAssertTrue(app.buttons["applyAdjustment"].firstMatch.waitForExistence(timeout: 4))
        app.buttons["All Adjustments"].firstMatch.tap()
        app.buttons["Close Adjustments"].firstMatch.tap()
        app.buttons["More options"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Insert a File"].firstMatch.waitForExistence(timeout: 4))
        attach(app, "actions-add")
        for item in ["Insert a Photo", "Take a Photo", "Add Text", "Cut", "Copy", "Copy Canvas", "Paste"] {
            XCTAssertTrue(app.buttons[item].firstMatch.exists, item)
        }
        for section in ["Canvas", "Share", "Video", "Prefs", "Help", "Add"] {
            app.buttons["actions-" + section].firstMatch.tap()
            XCTAssertTrue(app.buttons["actions-" + section].firstMatch.isSelected)
        }
        app.buttons["Add Text"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["textLayerField"].firstMatch.waitForExistence(timeout: 5))
    }

    func testBambooPanda() {
        let app = XCUIApplication()
        app.launchArguments += ["-tutorialCardCollapsed", "NO"]
        app.launch()
        let list = app.buttons["Tutorials"].firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 8))
        list.tap()
        let panda = app.buttons["tutorial-bamboo-panda"].firstMatch
        XCTAssertTrue(panda.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["tutorial-panda"].exists)
        attach(app, "both-pandas")
        panda.tap()
        let title = app.staticTexts["tutorialStepTitle"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 8))
        XCTAssertEqual(title.label, "Tilt the head")
        for name in ["Round ears", "Eye patches", "A shy smile", "Seated body",
                     "Bamboo and leaves", "Hug the stalk", "Little feet", "Blush and hearts"] {
            app.buttons["tutorialNext"].firstMatch.tap()
            XCTAssertEqual(title.label, name)
        }
        attach(app, "panda-hearts")
        app.buttons["tutorialFinish"].firstMatch.tap()
        XCTAssertTrue(title.waitForNonExistence(timeout: 4))
    }

    func testPandaTutorial() {
        let app = XCUIApplication()
        app.launchEnvironment["UITEST_DISABLE_ORIENTATION_LOCK"] = "1"
        app.launchArguments += ["-fingerDrawing", "YES", "-tutorialCardCollapsed", "NO"]
        app.launch()

        let tutorials = app.buttons["Tutorials"].firstMatch
        XCTAssertTrue(tutorials.waitForExistence(timeout: 8))
        tutorials.tap()
        let panda = app.buttons["tutorial-panda"].firstMatch
        XCTAssertTrue(panda.waitForExistence(timeout: 5))
        attach(app, "tutorial-01-list")
        panda.tap()

        let title = app.staticTexts["tutorialStepTitle"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 8))
        XCTAssertEqual(title.label, "Head")
        sleep(1)
        attach(app, "tutorial-02-head")

        // Draw the head roughly along the guide: it becomes an undo step.
        let canvas = app.descendants(matching: .any)["drawingCanvas"].firstMatch
        let a = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.25))
        let b = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.25))
        a.press(forDuration: 0.05, thenDragTo: b, withVelocity: 400, thenHoldForDuration: 0)
        sleep(1)
        XCTAssertTrue(app.buttons["Undo"].firstMatch.isEnabled)

        let next = app.buttons["tutorialNext"].firstMatch
        let names = ["Ears", "Eye patches", "Shiny eyes", "Nose and smile", "Rosy cheeks",
                     "Body", "Arms and feet", "Bamboo snack", "Background"]
        for (i, name) in names.enumerated() {
            next.tap()
            XCTAssertEqual(title.label, name)
            if i == 0 {
                // Undo removes the stroke but keeps the tutorial on this step.
                app.buttons["Undo"].firstMatch.tap()
                sleep(1)
                XCTAssertEqual(title.label, "Ears", "undo must not step the tutorial back")
            }
            if name == "Bamboo snack" { sleep(1); attach(app, "tutorial-03-bamboo") }
        }
        app.buttons["tutorialBack"].firstMatch.tap()
        XCTAssertEqual(title.label, "Bamboo snack")
        next.tap()
        sleep(1)
        attach(app, "tutorial-04-background")

        let finish = app.buttons["tutorialFinish"].firstMatch
        XCTAssertTrue(finish.waitForExistence(timeout: 3))
        finish.tap()
        sleep(1)
        XCTAssertFalse(title.exists, "the card should close on Finish")
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
        if let dir = ProcessInfo.processInfo.environment["SHOT_DIR"] {
            try? XCUIScreen.main.screenshot().pngRepresentation
                .write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
        }
    }
}

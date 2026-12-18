import XCTest

/// The Cute Panda tutorial: start it from the gallery, step through with the
/// guide on the canvas, draw and fill a step, and finish.
final class TutorialUITests: XCTestCase {

    override func setUp() { continueAfterFailure = true }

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

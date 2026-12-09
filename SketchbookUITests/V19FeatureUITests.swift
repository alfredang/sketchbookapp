import XCTest

/// 1.9: social sharing (Instagram, image / PDF / time-lapse video), the
/// Gradient Library and Procreate filter modes, the labelled left sidebar
/// and the iPad top-bar size dropdown. Screenshots go to $SHOT_DIR when set.
final class V19FeatureUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func launchNewSketch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["UITEST_DISABLE_ORIENTATION_LOCK"] = "1"
        app.launchArguments += ["-fingerDrawing", "YES"]
        app.launch()
        let newButton = app.buttons["New Sketch"].firstMatch
        if newButton.waitForExistence(timeout: 8) { newButton.tap() } else { app.buttons["New"].firstMatch.tap() }
        let create = app.buttons["Create"]
        XCTAssertTrue(create.waitForExistence(timeout: 8))
        create.tap()
        XCTAssertTrue(app.buttons["Undo"].firstMatch.waitForExistence(timeout: 8))
        sleep(1)
        return app
    }

    private func drawSomething(_ app: XCUIApplication) {
        let c = app.descendants(matching: .any)["drawingCanvas"].firstMatch
        XCTAssertTrue(c.waitForExistence(timeout: 5))
        for i in 0..<4 {
            let y = 0.3 + CGFloat(i) * 0.1
            c.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: y))
                .press(forDuration: 0.1, thenDragTo: c.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: y + 0.05)),
                       withVelocity: 400, thenHoldForDuration: 0.05)
            sleep(1)
        }
    }

    private func shot(_ name: String) {
        let s = XCUIScreen.main.screenshot()
        let a = XCTAttachment(screenshot: s)
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        if let dir = ProcessInfo.processInfo.environment["SHOT_DIR"] {
            let device = UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone"
            try? s.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("v19-\(device)-\(name).png"))
        }
    }

    /// Share → Time-lapse (30 s) builds an MP4 and opens the share sheet.
    func testShareTimelapseVideo() {
        let app = launchNewSketch()
        drawSomething(app)
        app.buttons["Share"].firstMatch.tap()
        shot("01-share-menu")
        let video = app.buttons["Time-lapse Video (30 s)"].firstMatch
        XCTAssertTrue(video.waitForExistence(timeout: 3))
        video.tap()
        // The activity sheet appears once the video is written.
        let sheet = app.otherElements["ActivityListView"].firstMatch
        let copy = app.buttons["Copy"].firstMatch
        let save = app.buttons["Save Video"].firstMatch
        let deadline = Date().addingTimeInterval(90)
        while Date() < deadline && !(sheet.exists || copy.exists || save.exists) { sleep(1) }
        XCTAssertTrue(sheet.exists || copy.exists || save.exists, "share sheet never appeared for the time-lapse")
        shot("02-timelapse-share-sheet")
    }

    /// Share → PDF opens the share sheet.
    func testSharePDF() {
        let app = launchNewSketch()
        drawSomething(app)
        app.buttons["Share"].firstMatch.tap()
        let pdf = app.buttons["PDF (All Pages)"].firstMatch
        XCTAssertTrue(pdf.waitForExistence(timeout: 3))
        pdf.tap()
        let sheet = app.otherElements["ActivityListView"].firstMatch
        let copy = app.buttons["Copy"].firstMatch
        let deadline = Date().addingTimeInterval(30)
        while Date() < deadline && !(sheet.exists || copy.exists) { sleep(1) }
        XCTAssertTrue(sheet.exists || copy.exists, "share sheet never appeared for the PDF")
        shot("03-pdf-share-sheet")
    }

    /// Gradient Map: pick a library gradient and apply (undoable).
    func testGradientMapLibrary() {
        let app = launchNewSketch()
        drawSomething(app)
        app.buttons["Adjustments"].firstMatch.tap()
        let gm = app.buttons["Gradient Map"].firstMatch
        XCTAssertTrue(gm.waitForExistence(timeout: 5))
        gm.tap()
        let neon = app.buttons["Gradient Neon"].firstMatch
        XCTAssertTrue(neon.waitForExistence(timeout: 5), "gradient library missing")
        if !neon.isHittable { app.scrollViews.element(boundBy: max(app.scrollViews.count - 1, 0)).swipeLeft() }
        neon.tap()
        sleep(1)
        shot("04-gradient-map")
        let apply = app.buttons["applyAdjustment"].firstMatch
        XCTAssertTrue(apply.waitForExistence(timeout: 3))
        apply.tap()
        sleep(1)
        XCTAssertTrue(app.buttons["Undo"].firstMatch.isEnabled)
    }

    /// Noise has Procreate's four types as a mode picker.
    func testNoiseModes() {
        let app = launchNewSketch()
        drawSomething(app)
        app.buttons["Adjustments"].firstMatch.tap()
        let noise = app.buttons["Noise"].firstMatch
        // iPhone: Noise sits below the fold of the Adjustments list.
        var tries = 0
        while !(noise.exists && noise.isHittable) && tries < 6 {
            let list = app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app.scrollViews.firstMatch
            list.swipeUp()
            tries += 1
        }
        XCTAssertTrue(noise.waitForExistence(timeout: 5))
        noise.tap()
        let ridges = app.buttons["Ridges"].firstMatch
        XCTAssertTrue(ridges.waitForExistence(timeout: 5), "noise type picker missing")
        ridges.tap()
        sleep(1)
        shot("05-noise-ridges")
    }

    /// Sidebar: titled sliders with values, eyedropper; iPad size dropdown.
    func testSidebarAndSizeMenu() {
        let app = launchNewSketch()
        XCTAssertTrue(app.buttons["Size options"].firstMatch.exists)
        XCTAssertTrue(app.buttons["Eyedropper"].firstMatch.exists)
        shot("06-sidebar")
        if UIDevice.current.userInterfaceIdiom == .pad {
            let size = app.buttons["Brush size"].firstMatch
            XCTAssertTrue(size.waitForExistence(timeout: 3), "no size dropdown in the top bar")
            size.tap()
            let p24 = app.buttons["24 pt"].firstMatch
            XCTAssertTrue(p24.waitForExistence(timeout: 3))
            shot("07-size-menu")
            p24.tap()
            sleep(1)
            XCTAssertEqual(app.buttons["Size options"].firstMatch.value as? String, "24 points")
        }
    }
}

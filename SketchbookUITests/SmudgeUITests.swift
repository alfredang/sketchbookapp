import XCTest

/// 1.11 Smudge tool: dragging over paint pulls it into the paper, one undo
/// step per stroke, and the brush draws again afterwards (PencilKit's
/// drawing gesture is switched back on). Pixels are read from screenshots;
/// screenshots go to $SHOT_DIR when set (TEST_RUNNER_SHOT_DIR via xcodebuild).
final class SmudgeUITests: XCTestCase {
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

    private func point(_ app: XCUIApplication, _ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        let c = app.descendants(matching: .any)["drawingCanvas"].firstMatch
        XCTAssertTrue(c.waitForExistence(timeout: 5))
        return c.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
    }

    private func drag(_ app: XCUIApplication, from a: (CGFloat, CGFloat), to b: (CGFloat, CGFloat)) {
        point(app, a.0, a.1).press(forDuration: 0.05, thenDragTo: point(app, b.0, b.1),
                                   withVelocity: 250, thenHoldForDuration: 0.05)
        usleep(250_000)
    }

    /// Mean brightness (0–255) of a 5×5 pt block under a canvas point.
    /// Drawn through UIImage, which applies the screenshot's orientation (the
    /// raw CGImage of a landscape simulator screen is portrait).
    private func brightness(_ app: XCUIApplication, _ x: CGFloat, _ y: CGFloat) -> Double {
        let shot = XCUIScreen.main.screenshot().image
        // From the element frame: on a landscape simulator `screenPoint`
        // comes back in portrait coordinates, the frame does not.
        let f = app.descendants(matching: .any)["drawingCanvas"].firstMatch.frame
        let p = CGPoint(x: f.minX + f.width * x, y: f.minY + f.height * y)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let block = UIGraphicsImageRenderer(size: CGSize(width: 5, height: 5), format: format).image { _ in
            shot.draw(at: CGPoint(x: -p.x + 2.5, y: -p.y + 2.5))
        }
        guard let cg = block.cgImage else { return -1 }
        var data = [UInt8](repeating: 0, count: 5 * 5 * 4)
        guard let ctx = CGContext(data: &data, width: 5, height: 5, bitsPerComponent: 8, bytesPerRow: 20,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return -1 }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 5, height: 5))
        var sum = 0
        for i in stride(from: 0, to: data.count, by: 4) { sum += Int(data[i]) + Int(data[i + 1]) + Int(data[i + 2]) }
        return Double(sum) / Double(25 * 3)
    }

    private func shot(_ name: String) {
        let s = XCUIScreen.main.screenshot()
        let a = XCTAttachment(screenshot: s)
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        if let dir = ProcessInfo.processInfo.environment["SHOT_DIR"] {
            let device = UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone"
            try? s.pngRepresentation.write(to: URL(fileURLWithPath: dir)
                .appendingPathComponent("\(device)-smudge-\(name).png"))
        }
    }

    func testSmudgePullsPaintAndUndoes() {
        let app = launchNewSketch()
        // A dark block of closely spaced vertical strokes (the default pen
        // is a fine line whatever the size).
        for x in stride(from: 0.27, through: 0.34, by: 0.0025) {
            drag(app, from: (CGFloat(x), 0.30), to: (CGFloat(x), 0.70))
        }
        shot("1-drawn")
        let paper = brightness(app, 0.40, 0.50)
        XCTAssertGreaterThan(paper, 200, "the paper right of the block should be light")

        let smudge = app.buttons["Smudge"].firstMatch
        XCTAssertTrue(smudge.waitForExistence(timeout: 5))
        smudge.tap()
        sleep(1)
        // Pull paint out of the block to the right, twice (the second
        // stroke starts from the first one's result).
        drag(app, from: (0.30, 0.45), to: (0.60, 0.45))
        drag(app, from: (0.30, 0.55), to: (0.60, 0.55))
        shot("2-smudged")
        let smeared = brightness(app, 0.40, 0.45)
        XCTAssertLessThan(smeared, paper - 25, "smudging should drag paint onto the paper (\(smeared) vs \(paper))")
        XCTAssertLessThan(brightness(app, 0.40, 0.55), paper - 25)
        // Away from the strokes nothing changed.
        XCTAssertGreaterThan(brightness(app, 0.40, 0.80), 200)

        // One undo removes the second smudge only; a second undo the first.
        app.buttons["Undo"].firstMatch.tap()
        sleep(1)
        XCTAssertGreaterThan(brightness(app, 0.40, 0.55), paper - 10, "undo should remove the last smudge")
        XCTAssertLessThan(brightness(app, 0.40, 0.45), paper - 25, "the first smudge stays")
        app.buttons["Undo"].firstMatch.tap()
        sleep(1)
        XCTAssertGreaterThan(brightness(app, 0.40, 0.45), paper - 10)
        shot("3-undone")

        // Back to the brush: PencilKit draws again.
        app.buttons["Brushes"].firstMatch.tap()
        sleep(1)
        let done = app.navigationBars.buttons["Done"].firstMatch
        if done.waitForExistence(timeout: 1.5) { done.tap(); sleep(1) }
        drag(app, from: (0.70, 0.30), to: (0.70, 0.70))
        shot("4-brush-again")
        // The default pen is a fine line: a 5×5 sample only part-covers it.
        XCTAssertLessThan(brightness(app, 0.70, 0.50), paper - 30, "the brush should draw after smudging")
    }
}

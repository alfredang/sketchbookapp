import XCTest

/// 1.12 brush eraser: the eraser paints with a library brush and the stroke
/// is cut out of the layer (strokes and raster alike), one undo step per
/// stroke. Finger drags; pixels are read from screenshots with the
/// self-calibrating sampler in UITestHelpers (works on a real iPad too).
final class EraserBrushUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func launchNewSketch(_ args: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["UITEST_DISABLE_ORIENTATION_LOCK"] = "1"
        app.launchArguments += ["-fingerDrawing", "YES"] + args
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
        usleep(400_000)
    }

    func testEraseActualPencilAndDot() throws {
        let app = launchNewSketch(["-editor.lastBrush.v1", "none", "-defaultBrush", "pencil",
                                   "-defaultPencilGrade", "hb", "-eraserBrush", "studio.grunge.worn-linen"])
        let canvas = app.descendants(matching: .any)["drawingCanvas"].firstMatch
        func darkest() throws -> UInt8 {
            let image = try XCTUnwrap(canvas.screenshot().image.cgImage)
            let w = image.width / 2, h = image.height / 4
            let crop = try XCTUnwrap(image.cropping(to: CGRect(x: w / 2, y: (image.height - h) / 2,
                                                               width: w, height: h)))
            var pixels = [UInt8](repeating: 0, count: w * h)
            return try pixels.withUnsafeMutableBytes { raw in
                let context = try XCTUnwrap(CGContext(data: raw.baseAddress, width: w, height: h,
                    bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0))
                context.draw(crop, in: CGRect(x: 0, y: 0, width: w, height: h))
                return raw.min() ?? 0
            }
        }
        let blank = try darkest()
        drag(app, from: (0.32, 0.45), to: (0.68, 0.55))
        point(app, 0.4, 0.57).tap()
        sleep(1)
        XCTAssertLessThan(try darkest(), blank)
        app.buttons["Eraser"].firstMatch.tap()
        drag(app, from: (0.32, 0.45), to: (0.68, 0.55))
        point(app, 0.4, 0.57).tap()
        sleep(1)
        shot("pencil-and-dot-cleared")
        XCTAssertEqual(try darkest(), blank)
    }

    func testStandardEraseSurvivesLiftUndoAndRedo() {
        let app = launchNewSketch()
        app.buttons["Fill"].firstMatch.tap()
        point(app, 0.5, 0.5).tap()
        sleep(1)
        // Sample the canvas crop directly. In windowed iPadOS the app
        // window and the full-screen screenshot have different origins.
        let canvas = app.descendants(matching: .any)["drawingCanvas"].firstMatch
        func brightness(_ y: CGFloat) -> Double {
            guard let image = canvas.screenshot().image.cgImage,
                  let center = image.cropping(to: CGRect(x: image.width / 2 - 2,
                    y: Int(CGFloat(image.height) * y) - 1, width: 4, height: 2)) else { return -1 }
            var pixel = [UInt8](repeating: 0, count: 4)
            guard let context = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8,
                bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return -1 }
            context.draw(center, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return Double(pixel[0])
        }
        let band = { brightness(0.5) }
        XCTAssertLessThan(band(), 80)
        let eraser = app.buttons["Eraser"].firstMatch
        eraser.tap()
        eraser.tap()
        app.buttons["Standard Eraser"].firstMatch.tap()
        drag(app, from: (0.3, 0.5), to: (0.7, 0.5))
        sleep(1)
        shot("clean-erase")
        XCTAssertGreaterThan(band(), 245)
        XCTAssertLessThan(brightness(0.7), 80)
        app.buttons["Undo"].firstMatch.tap()
        XCTAssertLessThan(band(), 80)
        app.buttons["Redo"].firstMatch.tap()
        XCTAssertGreaterThan(band(), 245)
    }

    func testStudioBrushHistoryAndHoldToErase() throws {
        let app = launchNewSketch()
        let undo = app.buttons["topUndo"].firstMatch
        guard undo.waitForExistence(timeout: 3) else {
            throw XCTSkip("Requires the regular-width iPad toolbar")
        }
        let redo = app.buttons["topRedo"].firstMatch
        XCTAssertTrue(redo.exists)
        XCTAssertGreaterThan(redo.frame.midX, undo.frame.midX)
        let studio = app.segmentedControls.buttons["Studio"].firstMatch
        if !studio.exists { app.buttons["Brushes"].firstMatch.tap() }
        XCTAssertTrue(studio.waitForExistence(timeout: 3))
        studio.tap()
        app.buttons["Pencils brushes"].firstMatch.tap()
        app.buttons["Lead Whisper"].firstMatch.tap()
        drag(app, from: (0.3, 0.5), to: (0.7, 0.5))
        XCTAssertTrue(undo.isEnabled)
        undo.tap()
        XCTAssertTrue(redo.isEnabled)
        redo.tap()
        XCTAssertTrue(undo.isEnabled)
        XCTAssertFalse(redo.isEnabled)
        let eraser = app.buttons["Eraser"].firstMatch
        eraser.press(forDuration: 0.8)
        XCTAssertEqual(eraser.value as? String, "Lead Whisper")
        eraser.tap()
        XCTAssertTrue(app.buttons["Standard Eraser"].firstMatch.waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Lead Whisper"].firstMatch.exists)
    }

    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    /// Eraser → tap again → the eraser's brush library → pick a brush.
    private func chooseEraserBrush(_ app: XCUIApplication, category: String, brush: String) {
        let eraser = app.buttons["Eraser"].firstMatch
        XCTAssertTrue(eraser.waitForExistence(timeout: 5))
        eraser.tap()
        sleep(1)
        eraser.tap()   // already the tool: opens its brush library
        sleep(1)
        XCTAssertTrue(app.buttons["Standard Eraser"].firstMatch.waitForExistence(timeout: 5),
                      "the eraser's library should offer the Standard eraser")
        // The library opens on the saved eraser brush's set (Studio after Lead Whisper).
        let classic = app.buttons["Classic"].firstMatch
        if classic.exists && !classic.isSelected { classic.tap(); sleep(1) }
        let cat = app.buttons["\(category) brushes"].firstMatch
        XCTAssertTrue(cat.waitForExistence(timeout: 5))
        cat.tap()
        let row = app.buttons[brush].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "no \(brush) in \(category)")
        row.tap()
        sleep(1)
        let done = app.navigationBars.buttons["Done"].firstMatch
        if done.waitForExistence(timeout: 1.5) { done.tap(); sleep(1) }
        // Grain and scatter are deliberately active only below 100%.
        let opacity = app.descendants(matching: .any)["Eraser opacity"].firstMatch
        XCTAssertTrue(opacity.waitForExistence(timeout: 4))
        opacity.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap()
        XCTAssertNotEqual(opacity.value as? String, "100%")
    }

    /// Strokes: an opaque Acrylic eraser cuts a band through a block of ink; the
    /// rest of the block stays; undo brings the band back, stroke by stroke.
    /// (A brush erases at its own opacity: Hard Airbrush, 0.65, takes about half.)
    /// 1.12: Acrylic paints with opaque pen ink, which follows pressure, and
    /// synthetic touches draw it as a hairline, so each band is a few close strokes.
    func testBrushEraserCutsStrokesAndUndoes() {
        let app = launchNewSketch()
        for x in stride(from: 0.27, through: 0.34, by: 0.0025) {
            drag(app, from: (CGFloat(x), 0.30), to: (CGFloat(x), 0.70))
        }
        calibrateCanvasSampling(app, darkAt: 0.305, 0.50)
        let paper = canvasBrightness(app, 0.45, 0.50)
        let ink = canvasBrightness(app, 0.305, 0.50)
        print("paper \(paper) ink \(ink)")
        XCTAssertGreaterThan(paper, 200, "the paper beside the block should be light")
        XCTAssertLessThan(ink, paper - 80, "the block should be dark")
        shot("1-drawn")

        chooseEraserBrush(app, category: "Painting", brush: "Acrylic")
        let offsets: [CGFloat] = [-0.012, -0.008, -0.004, 0, 0.004, 0.008, 0.012]
        let eraseBand = { (y: CGFloat) in
            for d in offsets { self.drag(app, from: (0.20, y + d), to: (0.42, y + d)) }
            sleep(1)
        }
        let undoBand = {
            for _ in offsets { app.buttons["Undo"].firstMatch.tap(); usleep(400_000) }
            sleep(1)
        }
        eraseBand(0.50)
        shot("2-erased")
        let band = { (y: CGFloat) in self.canvasPeakBrightness(app, x: 0.305, yFrom: y - 0.02, yTo: y + 0.02) }
        let inkPeak = canvasPeakBrightness(app, x: 0.305, yFrom: 0.40, yTo: 0.44)
        let erased = band(0.50)
        let untouched = canvasBrightness(app, 0.305, 0.38)
        print("erased \(erased) inkPeak \(inkPeak) untouched \(untouched)")
        XCTAssertGreaterThan(erased, inkPeak + 50, "the eraser brush should remove the ink (\(erased) vs \(inkPeak))")
        XCTAssertLessThan(untouched, paper - 80, "ink away from the eraser stroke stays")

        // A second band elsewhere, then undoing its strokes removes only that one.
        eraseBand(0.62)
        XCTAssertGreaterThan(band(0.62), inkPeak + 50)
        undoBand()
        XCTAssertLessThan(band(0.62), inkPeak + 20, "undo restores the last erase")
        XCTAssertGreaterThan(band(0.50), inkPeak + 50, "the first erase stays")
        undoBand()
        XCTAssertLessThan(band(0.50), inkPeak + 20, "undo restores the first erase")
        shot("3-undone")
    }

    /// Raster: a fill is erased by a
    /// particle (Spray Can) eraser: speckled, so partly.
    func testParticleEraserErasesAFill() {
        let app = launchNewSketch()
        app.buttons["Fill"].firstMatch.tap()
        sleep(1)
        point(app, 0.5, 0.5).tap()
        sleep(2)
        calibrateCanvasSampling(app, darkAt: 0.5, 0.5)
        let filled = canvasBrightness(app, 0.5, 0.5)
        print("filled \(filled)")
        XCTAssertLessThan(filled, 80, "the fill should cover the paper")
        shot("1-filled")

        chooseEraserBrush(app, category: "Spray Paints", brush: "Spray Can")
        for y in stride(from: 0.46, through: 0.54, by: 0.02) {
            drag(app, from: (0.30, CGFloat(y)), to: (0.70, CGFloat(y)))
        }
        sleep(1)
        shot("2-sprayed")
        let sprayed = canvasBrightFraction(app, x0: 0.40, y0: 0.47, x1: 0.60, y1: 0.53)
        let away = canvasBrightFraction(app, x0: 0.40, y0: 0.77, x1: 0.60, y1: 0.83)
        print("sprayed \(sprayed) away \(away)")
        XCTAssertGreaterThan(sprayed, 0.005, "the spray eraser should speckle the fill away")
        XCTAssertLessThan(away, 0.002, "the fill away from the spray stays")
    }
}

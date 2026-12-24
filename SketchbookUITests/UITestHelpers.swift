import XCTest

extension XCTestCase {
    /// Open the Layers panel. iPhone: the top-bar Layers button. iPad: the
    /// Layers tab in the side panel (expanding the panel first if needed).
    func openLayers(_ app: XCUIApplication) {
        let layers = app.buttons["Layers"].firstMatch
        if !layers.exists {
            let show = app.buttons["Show panel"].firstMatch
            if show.waitForExistence(timeout: 2) { show.tap() }
        }
        XCTAssertTrue(layers.waitForExistence(timeout: 3), "no Layers control")
        layers.tap()
    }

    /// In the open brush library, show a category and scroll its list until
    /// the brush can be tapped. Both columns are dragged from the search
    /// field's position: "the last scroll view" can be the canvas.
    func showBrush(_ app: XCUIApplication, _ brush: String, category: String?) -> XCUIElement {
        let search = app.textFields["Search brushes and sets"].firstMatch
        func scroll(column dx: CGFloat) {
            let top = search.coordinate(withNormalizedOffset: CGVector(dx: dx, dy: 1))
            top.withOffset(CGVector(dx: 0, dy: 260))
                .press(forDuration: 0.05, thenDragTo: top.withOffset(CGVector(dx: 0, dy: 80)))
        }
        func find(_ e: XCUIElement, column dx: CGFloat) {
            var tries = 0
            while !(e.waitForExistence(timeout: 1) && e.isHittable) && tries < 10 { scroll(column: dx); tries += 1 }
        }
        if let category {
            let row = app.buttons["\(category) brushes"].firstMatch
            find(row, column: 0.15)
            XCTAssertTrue(row.exists, "missing category \(category)")
            row.tap()
            sleep(1)
        }
        let b = app.buttons[brush].firstMatch
        find(b, column: 0.7)
        XCTAssertTrue(b.exists, "missing brush \(brush)")
        return b
    }
}

// MARK: - Reading canvas pixels from screenshots

/// How a screenshot's raw pixels map to screen points. A landscape
/// simulator and a landscape iPad both hand back a PORTRAIT raw image, and
/// not rotated the same way (an iPad Air in landscape: raw = (width − y, x)),
/// so `calibrateCanvasSampling` picks the mapping from a known-dark spot.
enum ScreenshotMapping: CaseIterable {
    case asIs, rotatedA, rotatedB
}

enum CanvasSampling {
    static var mapping: ScreenshotMapping?
}

extension XCTestCase {
    /// Mean brightness (0–255) of a 5×5 pt block under a normalised canvas
    /// point, read from the raw screenshot pixels.
    func canvasBrightness(_ app: XCUIApplication, _ x: CGFloat, _ y: CGFloat,
                          mapping: ScreenshotMapping? = nil) -> Double {
        let canvas = app.descendants(matching: .any)["drawingCanvas"].firstMatch
        XCTAssertTrue(canvas.waitForExistence(timeout: 5))
        let f = canvas.frame
        let p = CGPoint(x: f.minX + f.width * x, y: f.minY + f.height * y)
        let screen = app.windows.firstMatch.frame.size
        guard let cg = XCUIScreen.main.screenshot().image.cgImage else { return -1 }
        return Self.sample(cg, at: p, screen: screen,
                           mapping: mapping ?? CanvasSampling.mapping ?? Self.defaultMapping(cg, screen))
    }

    /// Choose the screenshot mapping under which `darkAt` (a canvas point
    /// known to hold dark paint) reads darkest. Call once after drawing.
    func calibrateCanvasSampling(_ app: XCUIApplication, darkAt x: CGFloat, _ y: CGFloat) {
        let canvas = app.descendants(matching: .any)["drawingCanvas"].firstMatch
        let f = canvas.frame
        let p = CGPoint(x: f.minX + f.width * x, y: f.minY + f.height * y)
        let screen = app.windows.firstMatch.frame.size
        guard let cg = XCUIScreen.main.screenshot().image.cgImage else { return }
        let rawLandscape = cg.width > cg.height, screenLandscape = screen.width > screen.height
        let candidates: [ScreenshotMapping] = rawLandscape == screenLandscape ? [.asIs] : [.rotatedA, .rotatedB]
        let best = candidates.min { Self.sample(cg, at: p, screen: screen, mapping: $0)
            < Self.sample(cg, at: p, screen: screen, mapping: $1) } ?? .asIs
        CanvasSampling.mapping = best
        print("canvas sampling mapping: \(best) (raw \(cg.width)×\(cg.height), screen \(screen))")
    }

    /// Brightest `side`-pt block on a vertical scan at canvas x from yFrom to
    /// yTo (1 pt steps, one screenshot): finds a thin erased band without
    /// knowing exactly where its centre landed.
    func canvasPeakBrightness(_ app: XCUIApplication, x: CGFloat, yFrom: CGFloat, yTo: CGFloat,
                              side: CGFloat = 4) -> Double {
        let canvas = app.descendants(matching: .any)["drawingCanvas"].firstMatch
        XCTAssertTrue(canvas.waitForExistence(timeout: 5))
        let f = canvas.frame
        let screen = app.windows.firstMatch.frame.size
        guard let cg = XCUIScreen.main.screenshot().image.cgImage else { return -1 }
        let mapping = CanvasSampling.mapping ?? Self.defaultMapping(cg, screen)
        var best = -1.0
        var y = f.minY + f.height * yFrom
        while y <= f.minY + f.height * yTo {
            let p = CGPoint(x: f.minX + f.width * x, y: y)
            best = max(best, Self.sample(cg, at: p, screen: screen, mapping: mapping, side: side))
            y += 1
        }
        return best
    }

    /// Share of pixels brighter than `threshold` in a normalised canvas rect
    /// (one screenshot, every raw pixel): measures sparse speckles.
    func canvasBrightFraction(_ app: XCUIApplication, x0: CGFloat, y0: CGFloat, x1: CGFloat, y1: CGFloat,
                              threshold: Double = 60) -> Double {
        let canvas = app.descendants(matching: .any)["drawingCanvas"].firstMatch
        XCTAssertTrue(canvas.waitForExistence(timeout: 5))
        let f = canvas.frame
        let screen = app.windows.firstMatch.frame.size
        guard let cg = XCUIScreen.main.screenshot().image.cgImage else { return -1 }
        let mapping = CanvasSampling.mapping ?? Self.defaultMapping(cg, screen)
        let corners = [CGPoint(x: f.minX + f.width * x0, y: f.minY + f.height * y0),
                       CGPoint(x: f.minX + f.width * x1, y: f.minY + f.height * y1)]
            .map { Self.rawPoint($0, cg, screen, mapping) }
        let rect = CGRect(x: min(corners[0].x, corners[1].x), y: min(corners[0].y, corners[1].y),
                          width: abs(corners[0].x - corners[1].x), height: abs(corners[0].y - corners[1].y))
            .integral.intersection(CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        guard !rect.isNull, let crop = cg.cropping(to: rect) else { return -1 }
        let w = crop.width, h = crop.height
        var data = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return -1 }
        ctx.draw(crop, in: CGRect(x: 0, y: 0, width: w, height: h))
        var bright = 0
        for i in stride(from: 0, to: data.count, by: 4)
        where Double(Int(data[i]) + Int(data[i + 1]) + Int(data[i + 2])) / 3 > threshold { bright += 1 }
        return Double(bright) / Double(max(w * h, 1))
    }

    private static func rawPoint(_ p: CGPoint, _ cg: CGImage, _ screen: CGSize, _ mapping: ScreenshotMapping) -> CGPoint {
        let rawW = CGFloat(cg.width), rawH = CGFloat(cg.height)
        let s = max(rawW, rawH) / max(screen.width, screen.height, 1)
        switch mapping {
        case .asIs: return CGPoint(x: p.x * s, y: p.y * s)
        case .rotatedA: return CGPoint(x: rawW - p.y * s, y: p.x * s)
        case .rotatedB: return CGPoint(x: p.y * s, y: rawH - p.x * s)
        }
    }

    private static func defaultMapping(_ cg: CGImage, _ screen: CGSize) -> ScreenshotMapping {
        (cg.width > cg.height) == (screen.width > screen.height) ? .asIs : .rotatedA
    }

    private static func sample(_ cg: CGImage, at p: CGPoint, screen: CGSize, mapping: ScreenshotMapping,
                               side sidePt: CGFloat = 5) -> Double {
        let rawW = CGFloat(cg.width), rawH = CGFloat(cg.height)
        let s = max(rawW, rawH) / max(screen.width, screen.height, 1)
        let c = rawPoint(p, cg, screen, mapping)
        let side = max(Int((sidePt * s).rounded()), 1)
        let rect = CGRect(x: Int(c.x) - side / 2, y: Int(c.y) - side / 2, width: side, height: side)
            .intersection(CGRect(x: 0, y: 0, width: rawW, height: rawH))
        guard !rect.isNull, let crop = cg.cropping(to: rect) else { return -1 }
        let w = crop.width, h = crop.height
        var data = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return -1 }
        ctx.draw(crop, in: CGRect(x: 0, y: 0, width: w, height: h))
        var sum = 0
        for i in stride(from: 0, to: data.count, by: 4) { sum += Int(data[i]) + Int(data[i + 1]) + Int(data[i + 2]) }
        return Double(sum) / Double(w * h * 3)
    }
}

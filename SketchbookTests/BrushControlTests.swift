import XCTest
import UIKit
import PencilKit
@testable import Sketchbook

final class BrushControlTests: XCTestCase {
    @MainActor
    func testBrushRecallAndPencilLift() throws {
        let defaults = UserDefaults.standard
        let original = defaults.data(forKey: SettingsKey.lastBrush)
        defer { defaults.set(original, forKey: SettingsKey.lastBrush) }
        let vm = EditorViewModel(document: SketchDocument())
        vm.selectPencilGrade(.b4)
        let graphite = EditorViewModel(document: SketchDocument())
        XCTAssertEqual(graphite.pencilGrade, .b4)
        XCTAssertEqual(graphite.width, PencilGrade.b4.width)
        let linen = try XCTUnwrap(BrushType(rawValue: "studio.grunge.worn-linen"))
        vm.width = 28
        vm.brushOpacity = 0.65
        vm.selectBrush(linen)
        vm.toolMode = .erase
        let restored = EditorViewModel(document: SketchDocument())
        XCTAssertEqual(restored.brush, linen)
        XCTAssertNil(restored.pencilGrade)
        XCTAssertEqual(restored.width, 28)
        XCTAssertEqual(restored.brushOpacity, 0.65)
        restored.brushSettings = .defaults(for: linen)
        let pipeline = try XCTUnwrap(restored.livePipeline)
        var samples: [StrokeSample] = []
        for i in 0..<40 {
            samples.append(StrokeSample(location: CGPoint(x: 10 + i * 3, y: 50 + i),
                                        time: Double(i) / 120, force: 1.3, maximumForce: 4,
                                        altitude: 1, azimuth: 0, isPencil: true))
        }
        var release = samples.last!
        XCTAssertFalse(LiveStrokeBuilder.isReleaseOnly(release, ending: true))
        release.force = 0
        XCTAssertTrue(LiveStrokeBuilder.isReleaseOnly(release, ending: true))
        release.isPencil = false
        XCTAssertFalse(LiveStrokeBuilder.isReleaseOnly(release, ending: true))
        let date = Date()
        let preview = pipeline.build(samples, 0.33, date, false)
        let live = preview.strokes
        release.isPencil = true
        release.location = CGPoint(x: 150, y: 135)
        release.time = 0.36
        let commit = pipeline.committedFrame(preview, samples: samples + [release], now: 1.2, date: date)
        XCTAssertTrue(PKDrawing(strokes: live).hasSameContent(as: PKDrawing(strokes: commit.strokes)))
        let rect = CGRect(x: 0, y: 0, width: 200, height: 160)
        let before = LayerCompositor.renderDrawing(PKDrawing(strokes: live), rect: rect, scale: 2)
        let after = LayerCompositor.renderDrawing(PKDrawing(strokes: commit.strokes), rect: rect, scale: 2)
        XCTAssertEqual(try XCTUnwrap(before.pngData()), try XCTUnwrap(after.pngData()))
        let lifted = pipeline.build(samples, 0.34, date, true).strokes
        XCTAssertFalse(live.isEmpty)
        XCTAssertEqual(live.count, lifted.count)
        for (a, b) in zip(live, lifted) {
            if a.ink.keepsNativePoints { XCTAssertEqual(a.randomSeed, b.randomSeed) }
            XCTAssertEqual(a.path.map(\.location), b.path.map(\.location))
        }
    }

    func testStudioOptionsAndPreset() throws {
        var s = BrushSettings.defaults(for: .pen)
        XCTAssertFalse(s.studioActive(for: .pen))
        for key in StudioControl.allCases { s[key] = 0.42 }
        XCTAssertTrue(s.studioActive(for: .pen))
        let data = try JSONEncoder().encode(BrushPreset(name: "Studio", brush: .pen, settings: s))
        XCTAssertEqual(try BrushPreset.decode(data).settings, s)
        let raw = StampEngine.solid(points: [CGPoint(x: 10, y: 20), CGPoint(x: 120, y: 20)], color: .blue, width: 12)
        let out = BrushStudioEngine.paint(raw, brush: .pen, settings: s, absolute: true)
        XCTAssertFalse(out.isEmpty)
        XCTAssertNotEqual(out.first?.path.first?.location, raw.path.first?.location)
        s.studio = ["spacing": -1]
        let invalid = try JSONEncoder().encode(BrushPreset(name: "Invalid", brush: .pen, settings: s))
        XCTAssertThrowsError(try BrushPreset.decode(invalid))
    }

    func testAirLandscapeFit() {
        let air = CGSize(width: 1180, height: 820)
        let preset = CanvasWorkspace.preset(screen: air, scale: 2).size(landscape: true)
        XCTAssertFalse(CanvasWorkspace.usesSideTools(in: air, page: preset))
        XCTAssertTrue(CanvasWorkspace.usesSideTools(in: air, page: SketchDocument.defaultSize))
        for page in [preset, SketchDocument.defaultSize] {
            let height = CanvasWorkspace.usesSideTools(in: air, page: page) ? air.height : air.height - CanvasWorkspace.barHeight
            let fit = min((air.width - 2 * CanvasWorkspace.gutter) / page.width, height / page.height)
            XCTAssertGreaterThan(page.width * fit / air.width, 1449.0 / 1600)
            XCTAssertGreaterThanOrEqual(page.height * fit, air.height - 45)
        }
    }

    func testGrainAndSecondTipAreOptIn() throws {
        let path = [CGPoint(x: 5, y: 20), CGPoint(x: 50, y: 20), CGPoint(x: 95, y: 20)]
        let stroke = StampEngine.solid(points: path, color: .blue, width: 10)
        var settings = BrushSettings()
        XCTAssertFalse(settings.hasTexture)
        settings.grain = .coarse
        settings.grainAmount = 0.75
        settings.secondTip = .pencil
        settings.tipOffset = -0.5
        let result = StrokeEffects.apply([.texture(settings)], to: [stroke])
        XCTAssertEqual(result.count, 3)
        XCTAssertEqual(result.last?.ink.inkType, .pencil)
        XCTAssertEqual(result.dropFirst().first?.ink.inkType, .crayon)
        XCTAssertLessThan(try XCTUnwrap(result.last?.path.first?.location.y), 20)
        let preset = BrushPreset(name: "Test combo", brush: .pen, settings: settings)
        XCTAssertEqual(try BrushPreset.decode(JSONEncoder().encode(preset)).settings, settings)
        settings.tipOffset = 1000
        let invalid = BrushPreset(name: "Bad offset", brush: .pen, settings: settings)
        XCTAssertThrowsError(try BrushPreset.decode(JSONEncoder().encode(invalid)))
    }

    func testPresetRoundTripAndValidation() throws {
        for brush in BrushType.allCases {
            let preset = BrushPreset(name: "My test", brush: brush, settings: .defaults(for: brush))
            let decoded = try BrushPreset.decode(JSONEncoder().encode(preset))
            XCTAssertEqual(decoded.settings, preset.settings)
            XCTAssertEqual(decoded.brushID, brush.id)
            XCTAssertNotEqual(decoded.id, preset.id)
        }
        var invalid = BrushSettings()
        invalid.spacing = 0
        let bad = BrushPreset(name: "Bad", brush: .pen, settings: invalid)
        XCTAssertThrowsError(try BrushPreset.decode(JSONEncoder().encode(bad)))
        XCTAssertThrowsError(try BrushPreset.decode(Data(count: BrushPreset.maxBytes + 1)))
        XCTAssertThrowsError(try BrushPreset.decode(Data("{}".utf8)))
    }

    @MainActor
    func testPlainBrushesExpandAtLargeSizesAndKeepWidthOnLift() throws {
        let vm = EditorViewModel(document: SketchDocument())
        vm.shapeSnapEnabled = false
        // Smooth Circles adds an observe-only pipeline to plain brushes.
        let roundLoops = vm.autoRoundEnabled
        defer { vm.autoRoundEnabled = roundLoops }
        vm.autoRoundEnabled = false
        let samples = (0...5).map { i in
            StrokeSample(location: CGPoint(x: i * 30, y: 100), time: Double(i) / 60,
                         force: 1, maximumForce: 1, altitude: .pi / 2, azimuth: 0, isPencil: true)
        }
        let date = Date()
        func measuredWidth(_ size: CGFloat) throws -> CGFloat {
            vm.width = size
            let pipeline = try XCTUnwrap(vm.livePipeline, vm.brush.id)
            XCTAssertTrue(pipeline.hidesInk)
            let live = pipeline.build(samples, 0.1, date, false)
            let final = pipeline.build(samples, 0.1, date, true)
            XCTAssertTrue(final.replacesLine)
            let preview = try XCTUnwrap(live.strokes.first?.path.first)
            let committed = try XCTUnwrap(final.strokes.first?.path.first)
            XCTAssertEqual(preview.size.width, committed.size.width, accuracy: 0.01)
            let tool = try XCTUnwrap(vm.currentTool as? PKInkingTool)
            let base = LiveStrokeBuilder.baseWidth(ink: tool.inkType, toolWidth: tool.width)
            XCTAssertGreaterThan(committed.size.width, base, vm.brush.id)
            return committed.size.width
        }
        for brush in BrushType.allCases where brush.drawsDirect {
            vm.brush = brush
            vm.brushSettings = .defaults(for: brush)
            vm.width = 30
            XCTAssertNil(vm.livePipeline, brush.id)
            let large = try measuredWidth(52)
            let maximum = try measuredWidth(60)
            XCTAssertGreaterThan(maximum, large, brush.id)
            vm.brushSettings.sizeMax = 0.5
            XCTAssertNil(vm.livePipeline, brush.id)
        }
    }

    @MainActor
    func testSmoothCirclesLeavesPlainInkAloneAndAssistReplacesIt() throws {
        let vm = EditorViewModel(document: SketchDocument())
        let roundLoops = vm.autoRoundEnabled, snap = vm.shapeSnapEnabled
        defer { vm.autoRoundEnabled = roundLoops; vm.shapeSnapEnabled = snap }
        vm.shapeSnapEnabled = false
        vm.autoRoundEnabled = true
        let brush = try XCTUnwrap(BrushType.allCases.first { $0.drawsDirect })
        vm.brush = brush
        vm.brushSettings = .defaults(for: brush)
        vm.width = 20
        // A mostly horizontal stroke with a wobble.
        let samples = (0...8).map { i in
            StrokeSample(location: CGPoint(x: i * 30, y: 100 + (i % 2) * 6), time: Double(i) / 60,
                         force: 1, maximumForce: 1, altitude: .pi / 2, azimuth: 0, isPencil: true)
        }
        let plain = try XCTUnwrap(vm.livePipeline)
        XCTAssertFalse(plain.hidesInk)
        let untouched = plain.build(samples, 0.2, Date(), true)
        XCTAssertFalse(untouched.replacesLine)
        XCTAssertTrue(untouched.strokes.isEmpty)

        vm.perspective = .grid
        vm.drawingAssistEnabled = true
        let assisted = try XCTUnwrap(vm.livePipeline)
        XCTAssertTrue(assisted.hidesInk)
        XCTAssertNil(assisted.closeLoop)
        let output = assisted.build(samples, 0.2, Date(), true)
        XCTAssertTrue(output.replacesLine)
        let ys = try XCTUnwrap(output.strokes.first).path.map(\.location.y)
        XCTAssertEqual(try XCTUnwrap(ys.max()), try XCTUnwrap(ys.min()), accuracy: 0.01)
    }

    func testBroadScaleAcrossBothLibraries() {
        for brush in BrushType.allCases {
            let settings = BrushSettings.defaults(for: brush)
            let scale = (1...60).map { brush.broadScale(CGFloat($0), settings: settings) }
            XCTAssertEqual(scale[29], 1, brush.id)
            XCTAssertEqual(scale, scale.sorted(), brush.id)
            if brush.isStamp {
                XCTAssertEqual(scale[59], 1, brush.id)
                XCTAssertGreaterThan(brush.stampDiameter(60, settings: settings),
                                     brush.stampDiameter(52, settings: settings), brush.id)
            } else {
                XCTAssertGreaterThan(scale[51], 1, brush.id)
                XCTAssertGreaterThan(scale[59], scale[51], brush.id)
            }
        }
    }

    func testSizeRoundTripAndLimits() {
        for range in [BrushType.sizeRange, 4...120, SmudgeSettings.sizeRange] {
            XCTAssertEqual(BrushSizeScale.size(-1, in: range), range.lowerBound)
            XCTAssertEqual(BrushSizeScale.size(101, in: range), range.upperBound)
            for i in 1...100 {
                let size = BrushSizeScale.size(Double(i), in: range)
                XCTAssertEqual(BrushSizeScale.percent(size, in: range), Double(i), accuracy: 0.0001)
            }
        }
    }

    private func stroke(wet: Bool, dilution: Double = 0, pickup: Double = 0,
                        locked: Bool = false, tip: CGImage? = nil) throws -> [UInt8] {
        let size = CGSize(width: 64, height: 32)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let blank = UIGraphicsImageRenderer(size: size, format: format).image { _ in }
        var settings = SmudgeSettings()
        settings.size = 14
        settings.strength = 1
        settings.wetPaint = wet
        settings.dilution = dilution
        settings.paintPickup = pickup
        let session = try XCTUnwrap(SmudgeSession(image: XCTUnwrap(blank.cgImage), canvasSize: size,
            layerID: UUID(), settings: settings, alphaLocked: locked, profile: .displayP3,
            tip: tip, paint: .red))
        session.begin(at: CGPoint(x: 0, y: 16), pressure: 1)
        XCTAssertFalse(session.changed)
        session.move(to: CGPoint(x: 64, y: 16), pressure: 1)
        XCTAssertTrue(session.changed)
        let tile = try XCTUnwrap(session.tileImage(0))
        XCTAssertEqual(tile.colorSpace?.name as String?, CGColorSpace.displayP3 as String)
        let data = try XCTUnwrap(tile.dataProvider?.data)
        return Array(data as Data)
    }

    func testWetPaintIsOptInAndRespectsAlphaLock() throws {
        let blank = try stroke(wet: false)
        XCTAssertTrue(blank.allSatisfy { $0 == 0 })
        XCTAssertEqual(try stroke(wet: true, locked: true), blank)
        XCTAssertEqual(try stroke(wet: true, dilution: 1), blank)
        let wet = try stroke(wet: true)
        let faded = try stroke(wet: true, dilution: 0.7)
        let pickup = try stroke(wet: true, pickup: 1)
        let alpha = (16 * 64 + 32) * 4 + 3
        XCTAssertGreaterThan(wet[alpha], faded[alpha])
        XCTAssertGreaterThan(faded[alpha], pickup[alpha])
        XCTAssertEqual(wet[3], 0)
    }

    func testTexturedTipLimitsCoverage() throws {
        let half = UIGraphicsImageRenderer(size: CGSize(width: 16, height: 16)).image { ctx in
            ctx.cgContext.fill(CGRect(x: 0, y: 0, width: 16, height: 8))
        }
        let textured = try stroke(wet: true, tip: XCTUnwrap(half.cgImage))
        let round = try stroke(wet: true)
        XCTAssertGreaterThan(textured.filter { $0 != 0 }.count, 0)
        XCTAssertLessThan(textured.filter { $0 != 0 }.count, round.filter { $0 != 0 }.count)
    }
}

extension BrushControlTests {
    @MainActor
    func testCleanEraseMatchesPreviewAfterReloadAndUndo() throws {
        let size = CGSize(width: 600, height: 112)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            UIColor.black.setFill()
            ctx.fill(CGRect(x: 20, y: 10, width: 560, height: 90))
        }
        var doc = SketchDocument(size: size)
        let i = doc.activeLayerIndex
        doc.layers[i].imageData = image.pngData()
        let vm = EditorViewModel(document: doc)
        let old = UserDefaults.standard.string(forKey: "eraserBrush")
        defer { UserDefaults.standard.set(old, forKey: "eraserBrush") }
        vm.selectEraserBrush(nil)
        vm.eraseWidth = 20
        let hooks = try XCTUnwrap(vm.smudgeHooks)
        let session = try XCTUnwrap(hooks.begin())
        session.begin(at: CGPoint(x: 6, y: 28), pressure: 0.01)
        XCTAssertFalse(session.changed)
        session.move(to: CGPoint(x: 594, y: 28), pressure: 0.05)
        XCTAssertTrue(session.changed)
        XCTAssertEqual(session.takeDirtyTiles(), Set([0,1,2]))
        func checkBand(_ session: SmudgeSession) throws {
            for tile in 0...2 {
                let cg = try XCTUnwrap(session.tileImage(tile))
                let bytes = Array(try XCTUnwrap(cg.dataProvider?.data) as Data)
                for y in 20...35 {
                    let start = y * cg.bytesPerRow
                    XCTAssertTrue(bytes[start..<(start + cg.bytesPerRow)].allSatisfy { $0 == 0 })
                }
                XCTAssertEqual(bytes[80 * cg.bytesPerRow + 40 * 4 + 3], 255)
            }
        }
        try checkBand(session)
        hooks.commit(session)
        hooks.finish()
        let result = vm.document.layers[i].imageData
        XCTAssertNotEqual(result, doc.layers[i].imageData)
        vm.undo()
        XCTAssertEqual(vm.document.layers[i].imageData, doc.layers[i].imageData)
        vm.redo()
        XCTAssertEqual(vm.document.layers[i].imageData, result)
        let reopened = try JSONDecoder().decode(SketchDocument.self, from: JSONEncoder().encode(vm.document))
        let restored = EditorViewModel(document: reopened)
        restored.selectEraserBrush(nil)
        try checkBand(XCTUnwrap(restored.beginSmudge()))
    }
}

extension BrushControlTests {
    func testHardEraseClearsDiagonalHairlinesDotsAndTileEdges() throws {
        let size = CGSize(width: 600, height: 360)
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: fmt).image { r in
            let cg = r.cgContext
            cg.setLineWidth(0.65)
            for offset in [-10, -3, 0, 10] {
                cg.move(to: CGPoint(x: 12, y: 18 + offset))
                cg.addLine(to: CGPoint(x: 588, y: 306 + offset))
                cg.strokePath()
            }
            cg.fillEllipse(in: CGRect(x: 253, y: 253, width: 6, height: 6))
            cg.fill(CGRect(x: 512, y: 333, width: 1, height: 1))
        }
        let session = try XCTUnwrap(SmudgeSession(image: XCTUnwrap(image.cgImage), canvasSize: size,
            layerID: UUID(), settings: SmudgeSettings(size: 24), alphaLocked: false, eraseWidth: 24))
        let held = try XCTUnwrap(session.makeImage())
        session.begin(at: CGPoint(x: 588, y: 306), pressure: 0.001)
        session.move(to: CGPoint(x: 12, y: 18), pressure: 1)
        session.begin(at: CGPoint(x: 256, y: 256), pressure: 0)
        session.begin(at: CGPoint(x: 512, y: 333), pressure: 0)
        XCTAssertEqual(session.takeDirtyTiles(), Set(0..<6))
        let data = try XCTUnwrap(session.makeImage()?.dataProvider?.data) as Data
        XCTAssertTrue(data.allSatisfy { $0 == 0 })
        XCTAssertTrue((try XCTUnwrap(held.dataProvider?.data) as Data).contains { $0 != 0 })
    }
}

extension BrushControlTests {
    private func sketchLoop(rx: CGFloat = 100, ry: CGFloat = 100) -> [CGPoint] {
        (0...128).map { i -> CGPoint in
            let t = CGFloat(i) * .pi / 64
            let jitter = 1 + 0.04 * sin(7 * t) + 0.016 * cos(13 * t)
            return CGPoint(x: 160 + rx * jitter * cos(t), y: 170 + ry * jitter * sin(t))
        }
    }

    @MainActor
    func testFingerUndoDiscardsTapEditsAndPreservesRedo() {
        let vm = EditorViewModel(document: SketchDocument())
        let index = vm.activeIndex
        let original = vm.document.layers[index].opacity
        vm.setLayerOpacity(index, 0.5, snapshotFirst: true)
        let undoGesture = vm.prepareFingerUndo()
        vm.setLayerOpacity(index, 0.3, snapshotFirst: true)
        vm.setLayerOpacity(index, 0.2, snapshotFirst: true)
        undoGesture()
        XCTAssertEqual(vm.document.layers[index].opacity, original)
        XCTAssertFalse(vm.canUndo)
        let emptyGesture = vm.prepareFingerUndo()
        vm.setLayerOpacity(index, 0.1, snapshotFirst: true)
        emptyGesture()
        XCTAssertEqual(vm.document.layers[index].opacity, original)
        vm.redo()
        XCTAssertEqual(vm.document.layers[index].opacity, 0.5)
        XCTAssertFalse(vm.canRedo)
    }

    func testSmallPandaLoopsAndPencilLift() {
        func loop(_ a: CGFloat, _ b: CGFloat, _ turns: CGFloat, _ steps: Int, _ tilt: CGFloat = 0) -> [CGPoint] {
            (0...steps).map { i -> CGPoint in
                let t = CGFloat(i) * 2 * .pi * turns / CGFloat(steps)
                let wobble = 1 + 0.045 * sin(5 * t)
                let x = a * cos(t) * wobble
                let y = b * sin(t) * wobble
                return CGPoint(x: 300 + x * cos(tilt) - y * sin(tilt),
                               y: 200 + x * sin(tilt) + y * cos(tilt))
            }
        }
        XCTAssertEqual(ShapeRecognizer.roundLoop(loop(26, 26, 0.94, 32))?.kind, .circle)
        XCTAssertEqual(ShapeRecognizer.roundLoop(loop(31, 18, 1.11, 46, -0.6))?.kind, .ellipse)
        XCTAssertEqual(ShapeRecognizer.roundLoop(loop(7, 7, 1, 8))?.kind, .circle)
        let hook = loop(26, 26, 1, 32) + [CGPoint(x: 316, y: 194)]
        XCTAssertEqual(ShapeRecognizer.roundLoop(hook)?.kind, .circle)
        XCTAssertEqual(ShapeRecognizer.roundLoop(Array(hook.reversed()))?.kind, .circle)
        XCTAssertNil(ShapeRecognizer.roundLoop(loop(26, 26, 0.86, 30)))
        XCTAssertNil(ShapeRecognizer.roundLoop(loop(26, 26, 1.45, 60)))
    }

    func testAutoRoundPandaHeadAndFreehandExceptions() throws {
        let circle = try XCTUnwrap(ShapeRecognizer.roundLoop(sketchLoop()))
        XCTAssertEqual(circle.kind, .circle)
        XCTAssertEqual(circle.points.first, circle.points.last)
        let panda = try XCTUnwrap(ShapeRecognizer.roundLoop(sketchLoop(rx: 270, ry: 235)))
        XCTAssertEqual(panda.kind, .ellipse)
        let box = ShapeRecognizer.bounds(panda.points)
        XCTAssertEqual(box.width / box.height, 270.0 / 235, accuracy: 0.035)
        XCTAssertNil(ShapeRecognizer.roundLoop(Array(sketchLoop().prefix(103))))
        XCTAssertNil(ShapeRecognizer.roundLoop(sketchLoop() + sketchLoop()))
        XCTAssertNil(ShapeRecognizer.roundLoop(sketchLoop(rx: 5, ry: 5)))
        let square = [CGPoint.zero, CGPoint(x: 200, y: 0), CGPoint(x: 200, y: 200),
                      CGPoint(x: 0, y: 200), CGPoint.zero]
        XCTAssertNil(ShapeRecognizer.roundLoop(ShapeRecognizer.resample(square, count: 96)))
    }

    @MainActor
    func testAutoRoundNativeAndLivePaths() throws {
        let defaults = UserDefaults.standard
        let keys = ["autoRoundLoops", "shapeSnap", SettingsKey.lastBrush, "eraserBrush"]
        let old = keys.map { defaults.object(forKey: $0) }
        defer { for (key, value) in zip(keys, old) { defaults.set(value, forKey: key) } }
        defaults.removeObject(forKey: keys[0])
        let vm = EditorViewModel(document: SketchDocument())
        XCTAssertTrue(vm.autoRoundEnabled)
        vm.shapeSnapEnabled = false
        vm.brush = .pen
        vm.brushSettings = .defaults(for: .pen)
        vm.brushSettings.solidColourEnabled = true
        let samples = sketchLoop().enumerated().map { i, p in
            StrokeSample(location: p, time: Double(i) / 120, force: 1, maximumForce: 2,
                         altitude: 1, azimuth: 0, isPencil: true)
        }
        let date = Date()
        let stroke = LiveStrokeBuilder.stroke(from: samples, ink: PKInk(.pen, color: .red),
            base: 6, creationDate: date, feel: PenFeelStore.current)
        let native = try XCTUnwrap(vm.livePipeline)
        var ovalSamples = samples
        for i in ovalSamples.indices { ovalSamples[i].location.y *= 0.7 }
        let oval = native.build(ovalSamples, 1.7, date, false)
        XCTAssertEqual(oval.snapped, .ellipse)
        let constrained = try XCTUnwrap(native.constrainHeldOval(ovalSamples, date: date))
        let committed = native.committedFrame(constrained, samples: ovalSamples, now: 1.9, date: date)
        XCTAssertEqual(committed.snapped, .circle)
        let bounds = ShapeRecognizer.bounds(try XCTUnwrap(committed.strokes.first).path.map(\.location))
        XCTAssertEqual(bounds.width, bounds.height, accuracy: 0.1)
        let process = try XCTUnwrap(vm.strokeProcessor)
        let result = try XCTUnwrap(process([stroke], date)?.first)
        XCTAssertEqual(result.ink.color, stroke.ink.color)
        XCTAssertEqual(result.path.first?.location, result.path.last?.location)
        vm.activeDrawing = PKDrawing(strokes: [result])
        vm.undo()
        XCTAssertTrue(vm.activeDrawing.strokes.isEmpty)
        vm.redo()
        XCTAssertEqual(vm.activeDrawing.strokes.count, 1)
        vm.brush = try XCTUnwrap(BrushType(rawValue: "studio.grunge.worn-linen"))
        vm.brushSettings = .defaults(for: vm.brush)
        let live = try XCTUnwrap(vm.livePipeline)
        let before = live.build(samples, 1.07, date, false)
        let after = live.committedFrame(before, samples: samples, now: 1.08, date: date)
        XCTAssertEqual(after.snapped, .circle)
        XCTAssertFalse(after.strokes.isEmpty)
        let held = live.build(samples, 1.8, date, false)
        XCTAssertEqual(held.snapped, .circle)
        vm.autoRoundEnabled = false
        XCTAssertFalse(EditorViewModel(document: SketchDocument()).autoRoundEnabled)
        XCTAssertNil(vm.livePipeline?.closeLoop)
        vm.autoRoundEnabled = true
        vm.toolMode = .erase
        vm.eraserBrush = vm.brush
        XCTAssertNil(vm.livePipeline?.closeLoop)
    }
}

extension BrushControlTests {
    @MainActor
    func testPandaEarCleanEraseWithRestoredTexturedBrush() throws {
        let defaults = UserDefaults.standard
        let old = defaults.object(forKey: "eraserBrush")
        defer { defaults.set(old, forKey: "eraserBrush") }
        defaults.set("studio.grunge.worn-linen", forKey: "eraserBrush")
        let size = CGSize(width: 512, height: 384)
        var doc = SketchDocument(size: size)
        doc.tutorial = TutorialProgress(id: "panda", step: 2)
        let i = doc.activeLayerIndex
        // An already speckled ear over a vector head, as after a partial erase.
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        doc.layers[i].imageData = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            for n in 0..<150 {
                let t = CGFloat(n) * 2 * .pi / 150
                ctx.fill(CGRect(x: 360 + 42 * cos(t), y: 92 + 39 * sin(t), width: 1.5, height: 1.5))
            }
        }.pngData()
        let samples = sketchLoop(rx: 110, ry: 100).enumerated().map { n, p in
            StrokeSample(location: CGPoint(x: p.x + 100, y: p.y + 10), time: Double(n) / 100,
                         force: 1, maximumForce: 2, altitude: 1, azimuth: 0, isPencil: true)
        }
        let head = LiveStrokeBuilder.stroke(from: samples, ink: PKInk(.pen, color: .black), base: 6,
                                            creationDate: Date(), feel: PenFeelStore.current)
        doc.layers[i].drawing = PKDrawing(strokes: [head])
        let vm = EditorViewModel(document: doc)
        vm.togglePencilEraser()
        vm.toolSizePercent = 45
        XCTAssertNotNil(vm.eraserBrush)
        XCTAssertTrue(vm.cleanErase)
        XCTAssertFalse(vm.isBrushErasing)
        XCTAssertNil(vm.livePipeline)
        XCTAssertNil(vm.strokeProcessor)
        let hooks = try XCTUnwrap(vm.smudgeHooks)
        for y in [55, 90, 125] {
            let session = try XCTUnwrap(hooks.begin())
            session.begin(at: CGPoint(x: 305, y: y), pressure: 0.01)
            session.move(to: CGPoint(x: 415, y: y), pressure: 0.01)
            XCTAssertTrue(session.changed)
            hooks.commit(session)
            hooks.finish()
        }
        let data = try XCTUnwrap(vm.document.layers[i].imageData)
        let saved = try JSONEncoder().encode(vm.document)
        let reopened = try JSONDecoder().decode(SketchDocument.self, from: saved)
        let decoded = try XCTUnwrap(reopened.layers[i].image?.cgImage)
        let check = try XCTUnwrap(SmudgeSession(image: decoded, canvasSize: size, layerID: UUID(),
                                               settings: SmudgeSettings(), alphaLocked: false))
        let bytes = try XCTUnwrap(check.makeImage()?.dataProvider?.data) as Data
        for y in 47...138 {
            let start = (y * 512 + 310) * 4
            XCTAssertTrue(bytes[start..<(start + 100 * 4)].allSatisfy { $0 == 0 })
        }
        XCTAssertTrue(bytes.contains { $0 != 0 }, "The rest of the head must remain")
        for _ in 0..<3 { vm.undo() }
        XCTAssertEqual(vm.activeDrawing.strokes.count, 1)
        for _ in 0..<3 { vm.redo() }
        XCTAssertEqual(vm.document.layers[i].imageData, data)
        XCTAssertEqual(vm.tutorialStepIndex, 2)
        vm.eraseOpacity = 0.8
        XCTAssertTrue(vm.isBrushErasing)
        vm.eraseOpacity = 0.999
        XCTAssertTrue(vm.cleanErase)
    }
}

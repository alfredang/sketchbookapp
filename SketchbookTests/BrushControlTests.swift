import XCTest
import UIKit
import PencilKit
@testable import Sketchbook

final class BrushControlTests: XCTestCase {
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

import XCTest
import PencilKit
import SwiftUI
@testable import Sketchbook

final class SolidColourTests: XCTestCase {
    func testDefaultAndSavedOptOut() throws {
        var settings = BrushSettings()
        let original = try JSONEncoder().encode(settings)
        XCTAssertTrue(try JSONDecoder().decode(BrushSettings.self, from: original).solidColourEnabled)
        settings.solidColourEnabled = false
        let saved = try JSONEncoder().encode(settings)
        XCTAssertFalse(try JSONDecoder().decode(BrushSettings.self, from: saved).solidColourEnabled)
        settings.solidColourEnabled = true
        XCTAssertEqual(settings, BrushSettings())
    }

    @MainActor
    func testSolidCoverageAcrossPresets() throws {
        let vm = EditorViewModel(document: SketchDocument())
        vm.color = Color(hex: "#C6B0F2").opacity(0.25)
        vm.brushOpacity = 0.3
        vm.width = 40
        let samples = [0, 1].map { i in
            StrokeSample(location: CGPoint(x: 50 + i * 80, y: 50), time: Double(i) * 0.1,
                         force: i == 0 ? 0.1 : 1, maximumForce: 1,
                         altitude: .pi / 2, azimuth: 0, isPencil: true)
        }
        for brush in BrushType.allCases {
            vm.brush = brush
            vm.brushSettings = .defaults(for: brush)
            vm.brushSettings.opacity = 0.2
            XCTAssertTrue(vm.drawsSolidColour, brush.id)
            XCTAssertFalse(vm.isStampActive, brush.id)
            let pipeline = try XCTUnwrap(vm.livePipeline)
            XCTAssertTrue(pipeline.hidesInk, brush.id)
            let output = pipeline.build(samples, 0.1, Date(), true)
            XCTAssertTrue(output.replacesLine)
            XCTAssertEqual(output.strokes.count, 1, brush.id)
            let stroke = try XCTUnwrap(output.strokes.first)
            XCTAssertEqual(stroke.ink.inkType, .monoline)
            XCTAssertEqual(stroke.ink.color.cgColor.alpha, 1)
            XCTAssertEqual(stroke.ink.color.hexString, "#C6B0F2")
            for point in stroke.path {
                XCTAssertEqual(point.opacity, 1)
                XCTAssertEqual(point.size.width, vm.brushDiameter, accuracy: 0.01)
            }
            vm.brushSettings.solidColourEnabled = false
            XCTAssertFalse(vm.drawsSolidColour)
            XCTAssertEqual(vm.isStampActive, brush.isStamp)
            XCTAssertEqual(vm.brushSettings.opacity, 0.2)
            XCTAssertEqual(vm.brushOpacity, 0.3)
        }
    }
}

import XCTest
import PencilKit
import SwiftUI
@testable import Sketchbook

final class SolidColourTests: XCTestCase {
    /// Off by default: strokes keep pressure and never change on lift.
    func testDefaultOffAndSavedOptIn() throws {
        var settings = BrushSettings()
        let original = try JSONEncoder().encode(settings)
        XCTAssertFalse(try JSONDecoder().decode(BrushSettings.self, from: original).solidColourEnabled)
        settings.solidColourEnabled = true
        let saved = try JSONEncoder().encode(settings)
        XCTAssertTrue(try JSONDecoder().decode(BrushSettings.self, from: saved).solidColourEnabled)
        settings.solidColourEnabled = false
        XCTAssertEqual(settings, BrushSettings())
    }

    /// Solid Colour paints opaque pen ink that PencilKit draws directly: no
    /// live pipeline and no stroke processor, so nothing changes on lift.
    @MainActor
    func testSolidCoverageAcrossPresetsDrawsDirect() throws {
        let vm = EditorViewModel(document: SketchDocument())
        vm.shapeSnapEnabled = false
        vm.color = Color(hex: "#C6B0F2").opacity(0.25)
        vm.brushOpacity = 0.3
        vm.width = 40
        for brush in BrushType.allCases {
            vm.brush = brush
            vm.brushSettings = .defaults(for: brush)
            vm.brushSettings.opacity = 0.2
            XCTAssertFalse(vm.drawsSolidColour, brush.id)
            vm.brushSettings.solidColourEnabled = true
            XCTAssertTrue(vm.drawsSolidColour, brush.id)
            XCTAssertFalse(vm.isStampActive, brush.id)
            let tool = try XCTUnwrap(vm.currentTool as? PKInkingTool, brush.id)
            XCTAssertEqual(tool.inkType, .pen, brush.id)
            XCTAssertEqual(tool.color.cgColor.alpha, 1, brush.id)
            XCTAssertEqual(tool.color.hexString, "#C6B0F2", brush.id)
            XCTAssertLessThanOrEqual(tool.width, OpaqueInk.penCap, brush.id)
            XCTAssertNil(vm.livePipeline, "\(brush.id): a solid stroke must not be replaced on lift")
            XCTAssertNil(vm.strokeProcessor, brush.id)
            vm.brushSettings.solidColourEnabled = false
            XCTAssertFalse(vm.drawsSolidColour)
            XCTAssertEqual(vm.isStampActive, brush.isStamp)
            XCTAssertEqual(vm.brushSettings.opacity, 0.2)
            XCTAssertEqual(vm.brushOpacity, 0.3)
        }
    }
}

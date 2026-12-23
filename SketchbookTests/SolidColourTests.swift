import XCTest
import PencilKit
import SwiftUI
@testable import Sketchbook

final class SolidColourTests: XCTestCase {
    func testStudioCoverageAndGrungeSearch() {
        let sets = StudioBrushSet.all.filter { $0.id != "landscape" }
        XCTAssertEqual(sets.count, 18)
        for group in sets {
            XCTAssertGreaterThanOrEqual(group.brushes.count, 10, group.title)
            let results = Set(BrushType.search(group.title))
            XCTAssertTrue(Set(group.brushes).isSubset(of: results))
        }
        XCTAssertEqual(StudioBrushSet.grungeSet.brushes.count, 14)
        XCTAssertTrue(BrushType.search("  GRUNGE ").contains { $0.title == "Worn Linen" })
        XCTAssertEqual(BrushType.search("screen press").first?.id, "studio.grunge.screen-press")
        for brush in StudioBrushSet.grungeSet.brushes {
            _ = BrushPreviewRenderer.image(for: brush, color: .magenta, size: CGSize(width: 243, height: 48))
            XCTAssertGreaterThan(BrushPreviewRenderer.lastStats.0, 0, brush.title)
        }
    }

    func testLandscapeBrushCoverageAndStamps() throws {
        let set = try XCTUnwrap(StudioBrushSet.all.first { $0.id == "landscape" })
        XCTAssertEqual(set.brushes.count, 5)
        XCTAssertEqual(Set(BrushType.allCases.map(\.id)).count, BrushType.allCases.count)
        let a4 = CGSize(width: 3508, height: 2480)
        for brush in set.brushes {
            XCTAssertEqual(BrushType(rawValue: brush.id), brush)
            let settings = BrushSettings.defaults(for: brush)
            XCTAssertEqual(brush.canvasBoost(30, settings: settings, size: a4), 1)
            XCTAssertGreaterThan(brush.canvasBoost(60, settings: settings, size: a4), 1)
            if let style = brush.stampStyle(settings) {
                let particles = StampEngine.scatter(style, from: nil, to: .zero, brushSize: 30, color: .black)
                XCTAssertFalse(StampEngine.strokes(for: particles).isEmpty)
            } else {
                XCTAssertGreaterThan(brush.broadScale(60, settings: settings, canvasSize: a4),
                                     brush.broadScale(60, settings: settings))
            }
        }
    }

    func testBlurScaleUsesShortEdge() {
        XCTAssertEqual(AdjustmentEngine.blurLimit(for: CGSize(width: 3508, height: 2480)), 248)
        XCTAssertEqual(AdjustmentEngine.blurLimit(for: CGSize(width: 2480, height: 3508)), 248)
        XCTAssertEqual(AdjustmentEngine.blurLimit(for: CGSize(width: 256, height: 256)), 40)
        XCTAssertEqual(AdjustmentEngine.blurLimit(for: CGSize(width: 6000, height: 6000)), 500)
    }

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
        let defaults = UserDefaults.standard
        let prior = defaults.object(forKey: "autoRoundLoops")
        defer { defaults.set(prior, forKey: "autoRoundLoops") }
        vm.autoRoundEnabled = false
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

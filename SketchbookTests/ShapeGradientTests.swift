import SwiftUI
import XCTest
@testable import Sketchbook

final class ShapeGradientTests: XCTestCase {
    private func brightness(_ sampler: ColorSampler, _ x: CGFloat, _ y: CGFloat) throws -> CGFloat {
        let color = try XCTUnwrap(sampler.color(at: CGPoint(x: x, y: y)))
        var brightness: CGFloat = 0
        color.getWhite(&brightness, alpha: nil)
        return brightness
    }

    @MainActor
    func testGradientFollowsPendingShapeAndUndoesAsOneEdit() throws {
        let size = CGSize(width: 160, height: 160)
        let vm = EditorViewModel(document: SketchDocument(size: size))
        vm.selectShape(.rectangle)
        vm.beginShape(rect: CGRect(x: 20, y: 20, width: 120, height: 120))
        vm.shapeFillEnabled = true
        vm.shapeFillStyle = .linear
        vm.shapeFillColor = .black
        vm.shapeEndColor = .white
        vm.shapeGradientHorizontal = true
        vm.shapeGradientReversed = true
        XCTAssertNotNil(vm.pendingShape?.style.gradientFill)
        vm.commitPendingShape()
        let layer = vm.document.layers[vm.activeIndex]
        let image = try XCTUnwrap(layer.image)
        let pixels = try XCTUnwrap(ColorSampler(image: image, canvasSize: size))
        XCTAssertGreaterThan(try brightness(pixels, 30, 80), 0.8)
        XCTAssertLessThan(try brightness(pixels, 130, 80), 0.2)
        XCTAssertFalse(layer.drawing.strokes.isEmpty)
        vm.undo()
        XCTAssertNil(vm.document.layers[vm.activeIndex].imageData)
        XCTAssertTrue(vm.activeDrawing.strokes.isEmpty)
        vm.redo()
        XCTAssertNotNil(vm.document.layers[vm.activeIndex].imageData)
    }

    @MainActor
    func testRadialEllipseAndOpenLine() throws {
        let size = CGSize(width: 160, height: 160)
        let vm = EditorViewModel(document: SketchDocument(size: size))
        vm.shapeFillEnabled = true
        vm.shapeFillStyle = .radial
        vm.shapeFillColor = .white
        vm.shapeEndColor = .black
        vm.selectShape(.line)
        XCTAssertNil(vm.currentShapeStyle.gradientFill)
        vm.selectShape(.ellipse)
        vm.beginShape(rect: CGRect(x: 20, y: 20, width: 120, height: 120))
        vm.commitPendingShape()
        let image = try XCTUnwrap(vm.document.layers[vm.activeIndex].image)
        let sampler = try XCTUnwrap(ColorSampler(image: image, canvasSize: size))
        XCTAssertEqual(sampler.color(at: CGPoint(x: 25, y: 25))?.hexString, "#FFFFFF")
        XCTAssertGreaterThan(try brightness(sampler, 80, 80), 0.9)
        XCTAssertLessThan(try brightness(sampler, 130, 80), 0.3)
    }
}

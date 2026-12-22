import XCTest
import UIKit
@testable import Sketchbook

final class LayerAndColourTests: XCTestCase {
    private let size = CGSize(width: 40, height: 40)

    private func image(_ colour: UIColor) -> UIImage {
        RGBProfile.sRGB.render(size: size, scale: 1) { context in
            context.setFillColor(colour.cgColor)
            context.fill(CGRect(origin: .zero, size: size))
        }
    }

    private func middle(_ image: UIImage) throws -> String {
        let sampler = try XCTUnwrap(ColorSampler(image: image, canvasSize: size))
        let colour = try XCTUnwrap(sampler.color(at: CGPoint(x: 20, y: 20)))
        return RGBProfile.sRGB.hex(colour)
    }

    func testMaskRevealPersistenceAndIsolation() throws {
        var doc = SketchDocument(size: size)
        let bottom = Layer(name: "Lake", imageData: image(.blue).pngData())
        var top = Layer(name: "Hill", imageData: image(.red).pngData())
        let original = top.imageData
        var stroke = MaskStroke(reveal: false, diameter: 0.6, points: [CGPoint(x: 0.5, y: 0.5)])
        var edits = LayerEdits()
        edits.mask = [stroke]
        top.edits = edits
        doc.layers = [bottom, top]
        let saved = try JSONEncoder().encode(doc)
        let reopened = try JSONDecoder().decode(SketchDocument.self, from: saved)
        XCTAssertEqual(reopened.layers.last?.edits, edits)
        XCTAssertEqual(try middle(LayerCompositor.composite(reopened)), "#0000FF")
        stroke.reveal = true
        edits.mask.append(stroke)
        doc.layers[1].edits = edits
        XCTAssertEqual(try middle(LayerCompositor.composite(doc)), "#FF0000")
        XCTAssertEqual(try middle(LayerCompositor.composite(doc, isolatedIndex: 0)), "#0000FF")
        XCTAssertTrue(doc.layers.allSatisfy(\.isVisible))
        XCTAssertEqual(doc.layers[1].imageData, original)
    }

    func testAdjustmentCanBeDisabledWithoutChangingSource() throws {
        var layer = Layer(name: "Cloud", imageData: image(.red).pngData())
        let original = layer.imageData
        var edits = LayerEdits()
        edits.saturation = 0
        layer.edits = edits
        let raw = LayerCompositor.renderLayer(layer, size: size)
        XCTAssertNotEqual(try middle(layer.applyingEffects(to: raw)), "#FF0000")
        layer.edits?.adjustmentEnabled = false
        XCTAssertEqual(try middle(layer.applyingEffects(to: raw)), "#FF0000")
        XCTAssertEqual(layer.imageData, original)
    }

    func testFillThresholdChangesRegion() throws {
        let base = RGBProfile.sRGB.render(size: size, scale: 1) { ctx in
            ctx.setFillColor(UIColor.black.cgColor)
            ctx.fill(CGRect(origin: .zero, size: size))
            ctx.setFillColor(UIColor(white: 0.2, alpha: 1).cgColor)
            ctx.fill(CGRect(x: 20, y: 0, width: 20, height: 40))
        }
        let point = CGPoint(x: 5, y: 5)
        let low = try XCTUnwrap(FloodFill.fillRegion(in: base, at: point, with: .red, tolerance: 0))
        let high = try XCTUnwrap(FloodFill.fillRegion(in: base, at: point, with: .red, tolerance: 0.5))
        XCTAssertEqual(low.bounds.width, 20)
        XCTAssertEqual(high.bounds.width, 40)
    }

    func testPastedSwatchesKeepNamesAligned() throws {
        var palette = try XCTUnwrap(ColorPalette.fromHexList("Lake\n#53a09e, ABE1D1; #53A09E\ninvalid"))
        XCTAssertEqual(palette.colors, ["#53A09E", "#ABE1D1"])
        palette.nameSwatch(at: 1, " Mist ")
        palette.append("#FFFFFF", profile: .displayP3)
        palette.remove(at: 0)
        let decoded = try JSONDecoder().decode(ColorPalette.self, from: JSONEncoder().encode(palette))
        XCTAssertEqual(decoded.label(at: 0), "Mist")
        XCTAssertEqual(decoded.label(at: 1), "")
        XCTAssertEqual(decoded.profile(at: 1), .displayP3)
        XCTAssertNil(ColorPalette.fromHexList("#12345 #ABCDFF01 #GGGGGG"))
    }
}

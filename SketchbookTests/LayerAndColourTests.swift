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

    @MainActor
    func testLayerPanelOrderInsertionAndDragging() throws {
        let vm = EditorViewModel(document: SketchDocument(size: size))
        vm.addLayer()
        vm.setActiveLayer(0)
        vm.addLayer()
        XCTAssertEqual(vm.activeIndex, 1)
        XCTAssertEqual(vm.document.layers.map(\.name), ["Layer 1", "Layer 3", "Layer 2"])
        let rows = vm.layerTreeRows.map(\.id)
        XCTAssertEqual(rows, vm.document.layers.reversed().map { "layer:" + $0.id.uuidString })
        XCTAssertEqual(rows, vm.layerRows(matching: "Layer").map(\.id))
        XCTAssertTrue(vm.dropLayerRow(rows[2], on: rows[0], zone: .above))
        XCTAssertEqual(vm.layerTreeRows.map(\.id), [rows[2], rows[0], rows[1]])
        XCTAssertTrue(vm.dropLayerRow(rows[2], on: rows[1], zone: .below))
        XCTAssertEqual(vm.layerTreeRows.map(\.id), rows)
        vm.newGroup(containingLayer: 1)
        let group = try XCTUnwrap(vm.document.layers[1].groupID)
        vm.setActiveLayer(1)
        vm.toggleGroupCollapsed(group)
        vm.addLayer()
        XCTAssertEqual(vm.document.layers[2].groupID, group)
        XCTAssertEqual(vm.layerTreeRows.count, 5)
        vm.undo()
        XCTAssertEqual(vm.document.layers.count, 3)
        vm.redo()
        XCTAssertEqual(vm.activeIndex, 2)
    }

    func testMaskRevealPersistenceAndIsolation() throws {
        var doc = SketchDocument(size: size)
        let bottom = Layer(name: "Lake", imageData: image(.blue).pngData())
        var top = Layer(name: "Hill", imageData: image(.red).pngData())
        let original = top.imageData
        var stroke = MaskStroke(reveal: false, diameter: 0.6, points: [CGPoint(x: 0.5, y: 0.5)])
        var edits = LayerEdits()
        edits.mask = [stroke]
        XCTAssertEqual(try middle(edits.maskThumbnail(size: size)), "#000000")
        top.edits = edits
        doc.layers = [bottom, top]
        let saved = try JSONEncoder().encode(doc)
        let reopened = try JSONDecoder().decode(SketchDocument.self, from: saved)
        XCTAssertEqual(reopened.layers.last?.edits, edits)
        XCTAssertEqual(try middle(LayerCompositor.composite(reopened)), "#0000FF")
        stroke.reveal = true
        edits.mask.append(stroke)
        XCTAssertEqual(try middle(edits.maskThumbnail(size: size)), "#FFFFFF")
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

extension LayerAndColourTests {
    @MainActor
    func testActionCopyAndPastePreserveCanvasBounds() throws {
        var doc = SketchDocument(size: size)
        doc.layers = [Layer(name: "Base", imageData: image(.blue).pngData()),
                      Layer(name: "Paint", imageData: image(.red).pngData())]
        doc.activeLayerIndex = 1
        let vm = EditorViewModel(document: doc)
        let copy = try XCTUnwrap(vm.clipboardArtwork())
        XCTAssertFalse(vm.canUndo)
        XCTAssertEqual(try middle(copy), "#FF0000")
        vm.insertImage(copy, preserveCanvasSize: true)
        XCTAssertEqual(vm.document.layers.count, 3)
        let pasted = try XCTUnwrap(vm.document.layers.last?.image)
        let sampler = try XCTUnwrap(ColorSampler(image: pasted, canvasSize: size))
        let corner = try XCTUnwrap(sampler.color(at: CGPoint(x: 1, y: 1)))
        XCTAssertEqual(RGBProfile.sRGB.hex(corner), "#FF0000")
        vm.undo()
        XCTAssertEqual(vm.document.layers.count, 2)
        vm.document.layers[1].isReference = true
        XCTAssertNil(vm.clipboardArtwork())
    }
}

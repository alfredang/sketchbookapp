import XCTest
import UIKit
@testable import Sketchbook

final class PaletteTransferTests: XCTestCase {
    func testBuiltInRoundTrips() throws {
        XCTAssertEqual(PaletteStore.builtIn.count, 14)
        for palette in PaletteStore.builtIn {
            let url = try PaletteTransfer.export(palette)
            defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
            let copy = try PaletteTransfer.read(url)
            XCTAssertEqual(copy.colors, palette.colors)
            XCTAssertEqual(copy.name, palette.name)
            XCTAssertNotEqual(copy.id, palette.id)
        }
    }

    func testSparsePaletteAndFallbackName() throws {
        let json = """
        {"swatches":[null,{"hue":0,"saturation":1,"brightness":1},{"components":[0,0,1]},null]}
        """
        let palette = try PaletteTransfer.decode(Data(json.utf8), fallback: "Sample")
        XCTAssertEqual(palette.name, "Sample")
        XCTAssertEqual(palette.colors, ["#FF0000", "#0000FF"])
    }

    func testInvalidPalettes() {
        for json in ["{}", #"{"swatches":[null]}"#, #"{"swatches":[{"components":[2,0,1]}]}"#] {
            XCTAssertThrowsError(try PaletteTransfer.decode(Data(json.utf8), fallback: "Invalid"))
        }
    }

    func testPhotoSkipsTransparentPixels() throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 60, height: 20), format: format)
        let data = renderer.pngData { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 20, height: 20))
            UIColor.blue.setFill()
            context.fill(CGRect(x: 20, y: 0, width: 30, height: 20))
        }
        XCTAssertEqual(Set(try PaletteTransfer.photo(data).colors), Set(["#FF0000", "#0000FF"]))
        XCTAssertThrowsError(try PaletteTransfer.photo(renderer.pngData { _ in }))
    }
}

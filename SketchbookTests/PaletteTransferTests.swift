import XCTest
import UIKit
@testable import Sketchbook

final class PaletteTransferTests: XCTestCase {
    // James Julier, Mountain Cabin, published sRGB codes in tutorial order.
    func testMountainCabinPalettePixelsAndLayout() throws {
        let codes = """
        53a09e abe1d1 005a6b 00667b 008793 00566c 006a7f 003341 00424d
        001f2a 00332e 00473e 001a1a 002b24 135d4e 000000 00442b 005038 056446
        050d0e 092420 0c2d2b 255856 ffe44e ff3e00 c18f3a 225100 4a6310 2e661e
        """.split(whereSeparator: { $0.isWhitespace }).map { String($0) }
        let profile = RGBProfile.sRGB
        let size = CGSize(width: 8, height: 8)
        let point = CGPoint(x: 4, y: 4)
        let base = LayerCompositor.composite(SketchDocument(size: size))
        var palette = ColorPalette(name: "Mountain Cabin", colors: [])
        for code in codes {
            let paint = try XCTUnwrap(profile.input(code))
            let patch = try XCTUnwrap(FloodFill.fill(in: base, at: point, with: paint))
            let sampler = try XCTUnwrap(ColorSampler(image: patch, canvasSize: size))
            let pixel = try XCTUnwrap(sampler.color(at: point))
            XCTAssertEqual(profile.hex(pixel), "#" + code.uppercased())
            palette.append(profile.hex(pixel), profile: profile)
        }
        palette.positions = Array(0..<9) + Array(10..<30)
        let file = try PaletteTransfer.export(palette)
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let imported = try PaletteTransfer.read(file)
        XCTAssertEqual(imported.colors, palette.colors)
        let slots = imported.slots(keepingGaps: true)
        XCTAssertEqual(slots.count, 30)
        guard slots.count == 30 else { return }
        XCTAssertNil(slots[9])
        XCTAssertEqual(slots[10], 9)
        XCTAssertEqual(slots[20], 19)
        XCTAssertEqual(imported.slots(keepingGaps: false).count, 29)
    }

    func testTypedTealThroughFillAndEyedropper() throws {
        let size = CGSize(width: 8, height: 8)
        let point = CGPoint(x: 4, y: 4)
        for profile in RGBProfile.allCases {
            var doc = SketchDocument(size: size)
            doc.colourProfile = profile
            let paint = try XCTUnwrap(profile.input("  #53a09e "))
            XCTAssertEqual(paint.cgColor.alpha, 1)
            XCTAssertEqual(profile.hex(paint), "#53A09E")
            XCTAssertNil(profile.input("#53a09e33"))
            let base = LayerCompositor.composite(doc)
            let patch = try XCTUnwrap(FloodFill.fill(in: base, at: point, with: paint, profile: profile))
            doc.layers[0].imageData = try XCTUnwrap(patch.pngData())
            let saved = try JSONEncoder().encode(doc)
            let restored = try JSONDecoder().decode(SketchDocument.self, from: saved)
            XCTAssertEqual(restored.colourProfile, profile)
            let output = LayerCompositor.composite(restored)
            let sampler = try XCTUnwrap(ColorSampler(image: output, canvasSize: size, profile: profile))
            let sample = try XCTUnwrap(sampler.color(at: point))
            for (value, expected) in zip(profile.components(of: sample), [83, 160, 158, 255]) {
                XCTAssertEqual(value * 255, CGFloat(expected), accuracy: 1.1)
            }
        }
    }

    func testTranslucentFillUsesPremultipliedChannels() throws {
        let size = CGSize(width: 8, height: 8)
        let base = LayerCompositor.composite(SketchDocument(size: size))
        let paint = UIColor(red: 0.4, green: 0.2, blue: 0.6, alpha: 0.5)
        let patch = try XCTUnwrap(FloodFill.fill(in: base, at: .zero, with: paint))
        let sampler = try XCTUnwrap(ColorSampler(image: patch, canvasSize: size))
        let sample = try XCTUnwrap(sampler.color(at: .zero))
        for (value, expected) in zip(RGBProfile.sRGB.components(of: sample), [0.4, 0.2, 0.6]) {
            XCTAssertEqual(value, CGFloat(expected), accuracy: 0.01)
        }
    }

    func testLegacyDocumentDefaultsToSRGB() throws {
        let data = try JSONEncoder().encode(SketchDocument())
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object.removeValue(forKey: "colourProfile")
        let legacy = try JSONSerialization.data(withJSONObject: object)
        XCTAssertEqual(try JSONDecoder().decode(SketchDocument.self, from: legacy).colourProfile, .sRGB)
    }

    func testMixedProfilesSurvivePaletteEditsAndTransfer() throws {
        let json = """
        {"colorProfiles":[{"hash":"wide","iccName":"Display P3"}],
         "swatches":[{"components":[1,0,0]},null,
                     {"colorProfile":"wide","colorSpace":0,"components":[1,0,0]},
                     {"colorSpace":1,"hue":0.5,"saturation":1,"brightness":1}]}
        """
        var palette = try PaletteTransfer.decode(Data(json.utf8), fallback: "Mixed")
        XCTAssertEqual(palette.profiles, [.sRGB, .displayP3, .displayP3])
        XCTAssertNotEqual(RGBProfile.displayP3.hex(palette.paint(at: 0)), RGBProfile.displayP3.hex(palette.paint(at: 1)))
        palette.remove(at: 0)
        palette.append("#FF0000", profile: .sRGB)
        XCTAssertEqual(palette.profiles, [.displayP3, .displayP3, .sRGB])
        let saved = try JSONEncoder().encode(palette)
        let restored = try JSONDecoder().decode(ColorPalette.self, from: saved)
        let url = try PaletteTransfer.export(restored)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let copy = try PaletteTransfer.read(url)
        XCTAssertEqual(copy.profiles, palette.profiles)
        XCTAssertEqual(copy.colors, palette.colors)
    }

    func testFilesFolderAndRenamedJSON() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        XCTAssertThrowsError(try PaletteTransfer.read(folder))
        let json = folder.appendingPathComponent("Swatches.json")
        let renamed = folder.appendingPathComponent("Sunset.swatches")
        let data = Data(#"{"name":"Sunset","swatches":[null,{"components":[1,0,0]}]}"#.utf8)
        try data.write(to: json)
        XCTAssertEqual(try PaletteTransfer.read(folder).colors, ["#FF0000"])
        try data.write(to: renamed)
        XCTAssertEqual(try PaletteTransfer.read(renamed).name, "Sunset")
        XCTAssertThrowsError(try PaletteTransfer.read(folder))
    }

    func testRenamedArchiveAndExtractedPalette() throws {
        let palette = ColorPalette(name: "Island Sunset", colors: ["#7E9CF9", "#C9B3F5", "#3E83F2"])
        let original = try PaletteTransfer.export(palette)
        let dir = original.deletingLastPathComponent()
        defer { try? FileManager.default.removeItem(at: dir) }
        XCTAssertEqual(try PaletteTransfer.read(dir).colors, palette.colors)
        let renamed = original.appendingPathExtension("zip")
        try FileManager.default.copyItem(at: original, to: renamed)
        XCTAssertEqual(try PaletteTransfer.read(renamed).colors, palette.colors)
        let extracted = dir.appendingPathComponent("Swatches.json")
        try Data(#"{"swatches":[{"components":[1,0,0]}]}"#.utf8).write(to: extracted)
        XCTAssertEqual(try PaletteTransfer.read(extracted).colors, ["#FF0000"])
    }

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

import XCTest
import PencilKit
@testable import Sketchbook

final class EditorToolsTests: XCTestCase {
    func testOldGesturePreferencesAndNewActions() throws {
        let old = Data(#"{"touchUndoGestures":false,"pencilDoubleTap":"eraser"}"#.utf8)
        var feel = try JSONDecoder().decode(PenFeel.self, from: old)
        XCTAssertFalse(feel.touchUndoGestures)
        XCTAssertEqual(feel.pencilDoubleTap, .eraser)
        XCTAssertEqual(feel.doubleTap, .undo)
        XCTAssertEqual(feel.twoFingerTap, .undo)
        XCTAssertEqual(feel.threeFingerTap, .redo)
        XCTAssertEqual(feel.fourFingerTap, .fullScreen)
        feel.squeeze = .quickMenu
        let data = try JSONEncoder().encode(feel)
        XCTAssertEqual(try JSONDecoder().decode(PenFeel.self, from: data), feel)
    }

    func testToolbarAndMenuFallbacks() {
        let controls = PaintingControl.ordered("fill,fill,obsolete,eraser")
        XCTAssertEqual(Array(controls.prefix(2)), [.fill, .eraser])
        XCTAssertEqual(controls.count, PaintingControl.allCases.count)
        XCTAssertEqual(Set(controls), Set(PaintingControl.allCases))
        let slots = PencilTapAction.menu("quickMenu,brush,off,unused")
        XCTAssertEqual(slots, [.undo, .brush, .off, .eyedropper, .layers, .colours])
    }

    func testSnappingHonoursZoomAndEdges() {
        let corners = [CGPoint(x: 20, y: 10), CGPoint(x: 40, y: 30)]
        let canvas = CGSize(width: 100, height: 100)
        let movement = CGVector(dx: 16, dy: -8)
        let normal = TransformSnap(corners: corners, drag: movement, canvas: canvas, zoom: 1)
        XCTAssertEqual(normal.vertical, 50)
        XCTAssertEqual(normal.horizontal, 0)
        XCTAssertEqual(normal.delta.dx, 20)
        XCTAssertEqual(normal.delta.dy, -10)
        let zoomed = TransformSnap(corners: corners, drag: movement, canvas: canvas, zoom: 2)
        XCTAssertNil(zoomed.vertical)
        XCTAssertEqual(zoomed.delta.dx, 16)
    }

    func testWarpGridContinuityAndFoldProtection() {
        let bounds = CGRect(x: 10, y: 20, width: 200, height: 100)
        var grid = WarpGrid()
        let middle = CGPoint(x: 110, y: 70)
        XCTAssertEqual(grid.map(middle, in: bounds), middle)
        grid.move(4, to: CGPoint(x: 0.6, y: 0.4))
        XCTAssertEqual(grid.map(middle, in: bounds), CGPoint(x: 130, y: 60))
        let previous = grid
        grid.move(4, to: .zero)
        XCTAssertEqual(grid, previous)
        let left = grid.map(CGPoint(x: 109.999, y: 70), in: bounds)
        let right = grid.map(CGPoint(x: 110.001, y: 70), in: bounds)
        XCTAssertEqual(left.x, right.x, accuracy: 0.01)
        XCTAssertEqual(left.y, right.y, accuracy: 0.01)
    }

    func testPerspectiveDirectionTracksVanishingPoint() throws {
        var layout = GuideLayout()
        layout.single = 0.75
        layout.horizon = 0.5
        let guide = DrawingAssist(guide: .onePoint, layout: layout, size: CGSize(width: 200, height: 100))
        let direction = try XCTUnwrap(guide.direction(from: CGPoint(x: 100, y: 0), toward: CGPoint(x: 129, y: 31)))
        XCTAssertEqual(direction.dx, direction.dy, accuracy: 0.001)
        XCTAssertNil(guide.direction(from: .zero, toward: .zero))
    }

    func testRadialCopiesRotateAroundCanvasCentre() {
        let center = CGPoint(x: 200, y: 100)
        let stroke = StampEngine.solid(points: [center, CGPoint(x: 220, y: 100)], color: .black, width: 5)
        for mode in [SymmetryMode.radial8, .radial12, .radial16] {
            let copies = SymmetryEngine.mirror(strokes: [stroke], mode: mode, canvasSize: CGSize(width: 400, height: 200))
            XCTAssertEqual(copies.count, mode.sectors - 1)
            for copy in copies {
                let p = center.applying(copy.transform)
                XCTAssertEqual(p.x, center.x, accuracy: 0.001)
                XCTAssertEqual(p.y, center.y, accuracy: 0.001)
            }
        }
    }

    func testTextLayoutRoundTrip() throws {
        var title = TextLayerInfo(string: "Sketchbook", fontName: "System", size: 42, colorHex: "#123456",
                                  centerX: 200, centerY: 150)
        let size = CGSize(width: 400, height: 300)
        let straight = TextRenderer.blockSize(title, canvasSize: size)
        title.letterSpacing = 3
        title.lineSpacing = 8
        title.curveDegrees = 120
        let decoded = try JSONDecoder().decode(TextLayerInfo.self, from: JSONEncoder().encode(title))
        XCTAssertEqual(decoded, title)
        XCTAssertGreaterThan(TextRenderer.blockSize(decoded, canvasSize: size).height, straight.height)
        XCTAssertNotNil(TextRenderer.render(decoded, canvasSize: size).cgImage)
    }
}

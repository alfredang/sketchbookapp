import XCTest
@testable import Sketchbook

final class SublayerTests: XCTestCase {
    @MainActor
    func testNestedVisibilityAndSave() throws {
        let vm = EditorViewModel(document: SketchDocument())
        vm.addSublayer(to: 0)
        vm.addSublayer(to: 1)
        XCTAssertEqual(vm.activeIndex, 2)
        vm.document.layers[0].isVisible = false
        let data = try JSONEncoder().encode(vm.document)
        var layers = try JSONDecoder().decode(SketchDocument.self, from: data).layers
        XCTAssertEqual(layers.depth(at: 2), 2)
        XCTAssertEqual(layers.renderedLayers.map(\.isVisible), [false, false, false])
        layers[0].isVisible = true
        XCTAssertEqual(layers.renderedLayers.map(\.isVisible), [true, true, true])
        XCTAssertTrue(layers[0].drawingData == vm.document.layers[0].drawingData)
    }

    @MainActor
    func testMoveDetachAndDelete() throws {
        let vm = EditorViewModel(document: SketchDocument())
        vm.addLayer()
        vm.addSublayer(to: 0)
        let child = vm.document.layers[1].id
        vm.addSublayer(to: 1)
        let grandchild = vm.document.layers[2].id
        vm.moveLayer(from: IndexSet(integer: 0), to: 4)
        XCTAssertEqual(vm.document.layers[2].id, child)
        XCTAssertEqual(vm.document.layers[vm.activeIndex].id, grandchild)
        vm.detachSublayer(at: 2)
        XCTAssertNil(vm.document.layers[2].parentID)
        XCTAssertEqual(vm.document.layers[3].parentID, child)
        vm.undo()
        XCTAssertEqual(vm.document.layers.depth(at: 3), 2)
        vm.deleteLayer(at: 1)
        XCTAssertNil(vm.document.layers[1].parentID)
        XCTAssertEqual(vm.document.layers[2].parentID, child)
        XCTAssertEqual(vm.document.layers[vm.activeIndex].id, grandchild)
    }
}

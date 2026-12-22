import XCTest
@testable import Sketchbook

final class SketchRecoveryTests: XCTestCase {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private var recovery: URL { root.appendingPathComponent("Recovery") }
    private var gallery: URL { root.appendingPathComponent("Gallery") }

    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at: gallery, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: root)
    }

    private func sketch() -> SketchDocument {
        SketchDocument(title: "Island", size: CGSize(width: 128, height: 128))
    }

    @MainActor
    func testInterruptedSessionRestoresAllPagesWithoutOverwritingOriginal() throws {
        let original = sketch()
        let originalURL = gallery.appendingPathComponent(original.fileName)
        let bytes = try JSONEncoder().encode(original)
        try bytes.write(to: originalURL)
        var edited = original
        edited.pages.append(Page())
        edited.currentPageIndex = 1
        edited.layers.append(Layer(name: "Water"))
        edited.activeLayerIndex = 1
        edited.layers[1].edits = LayerEdits(hue: 25)
        try SketchRecovery(folder: recovery).checkpointNow(edited)

        let nextLaunch = SketchRecovery(folder: recovery)
        let report = nextLaunch.restore(into: gallery, originals: [original])
        XCTAssertEqual(report.failures, 0)
        let restored = try XCTUnwrap(report.copies.first)
        XCTAssertNotEqual(restored.id, original.id)
        XCTAssertEqual(restored.title, "Island (Recovered)")
        XCTAssertEqual(restored.pages, edited.pages)
        XCTAssertEqual(restored.currentPageIndex, 1)
        XCTAssertEqual(try Data(contentsOf: originalURL), bytes)
        let file = try Data(contentsOf: gallery.appendingPathComponent(restored.fileName))
        XCTAssertEqual(try JSONDecoder().decode(SketchDocument.self, from: file), restored)
        XCTAssertTrue(nextLaunch.restore(into: gallery, originals: [original, restored]).copies.isEmpty)
    }

    @MainActor
    func testCrashBetweenNormalSaveAndCheckpointCleanup() throws {
        var saved = sketch()
        let writer = SketchRecovery(folder: recovery)
        try writer.checkpointNow(saved)
        saved.modifiedAt = saved.modifiedAt.addingTimeInterval(60)
        saved.thumbnailData = Data([1, 2, 3])
        let report = writer.restore(into: gallery, originals: [saved])
        XCTAssertTrue(report.copies.isEmpty)
        XCTAssertEqual(report.failures, 0)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: recovery.path).isEmpty)
    }

    @MainActor
    func testFailedPublicationSurvivesNewSessionAndRetriesOnce() throws {
        let original = sketch()
        var edited = original
        edited.layers[0].name = "Clouds"
        try SketchRecovery(folder: recovery).checkpointNow(edited)
        let next = SketchRecovery(folder: recovery)
        let unavailable = root.appendingPathComponent("NotMounted")
        XCTAssertEqual(next.restore(into: unavailable, originals: [original]).failures, 1)
        try next.checkpointNow(original)
        try next.discard(original.id)
        let url = try XCTUnwrap(FileManager.default.contentsOfDirectory(at: recovery,
                                  includingPropertiesForKeys: nil).first)
        let pending = try Data(contentsOf: url)
        let result = next.restore(into: gallery, originals: [original])
        let copy = try XCTUnwrap(result.copies.first)
        XCTAssertEqual(copy.layers.first?.name, "Clouds")
        // Simulate termination just after publication and before cleanup.
        try pending.write(to: url)
        let retry = next.restore(into: gallery, originals: [original, copy])
        XCTAssertTrue(retry.copies.isEmpty)
        XCTAssertEqual(retry.failures, 0)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: gallery.path).count, 1)
    }

    @MainActor
    func testCorruptCheckpointDoesNotBlockOtherSketches() throws {
        let writer = SketchRecovery(folder: recovery)
        try writer.checkpointNow(sketch())
        let broken = recovery.appendingPathComponent("damaged.recovery")
        try Data("invalid".utf8).write(to: broken)
        let report = writer.restore(into: gallery, originals: [])
        XCTAssertEqual(report.copies.count, 1)
        XCTAssertEqual(report.failures, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: broken.path))
    }

    @MainActor
    func testQueuedEditsCoalesceAndDiscardCancelsPendingWrite() async throws {
        let writer = SketchRecovery(folder: recovery)
        var edited = sketch()
        writer.schedule(edited) { XCTFail("Checkpoint failed") }
        edited.title = "Later edit"
        writer.schedule(edited) { XCTFail("Checkpoint failed") }
        let deleted = sketch()
        writer.schedule(deleted) { XCTFail("Checkpoint failed") }
        try writer.discard(deleted.id)
        for _ in 0..<100 {
            try await Task.sleep(nanoseconds: 30_000_000)
            if (try? FileManager.default.contentsOfDirectory(atPath: recovery.path))?.contains(where: {
                $0.hasSuffix(".recovery")
            }) == true { break }
        }
        let result = writer.restore(into: gallery, originals: [])
        XCTAssertEqual(result.copies.map(\.title), ["Later edit (Recovered)"])
    }
}

import Foundation
import UIKit

/// A single local checkpoint per sketch. It is never part of the iCloud
/// document list. A fresh copy ID makes publishing a recovery retry-safe.
final class SketchRecovery: @unchecked Sendable {
    private struct Checkpoint: Codable {
        let copyID: UUID
        let capturedAt: Date
        let document: SketchDocument
    }

    struct Report {
        var copies: [SketchDocument] = []
        var failures = 0
    }

    private let folder: URL
    // If an earlier launch could not restore a checkpoint, editing or saving
    // the original in this launch must not overwrite that pending recovery.
    private let sessionID = UUID()
    private let worker = DispatchQueue(label: "Sketchbook.recovery", qos: .utility)
    // The lock protects pending work and the final atomic write. Encoding
    // runs outside it, and at most one waiting document is held per ID.
    private let lock = NSLock()
    private var pending: [UUID: SketchDocument] = [:]
    private var tickets: [UUID: UUID] = [:]

    init(folder: URL = URL.applicationSupportDirectory.appendingPathComponent("SketchRecovery", isDirectory: true)) {
        self.folder = folder
    }

    private func file(_ id: UUID) -> URL {
        folder.appendingPathComponent("\(id.uuidString)-\(sessionID.uuidString).recovery")
    }

    private func encode(_ doc: SketchDocument) throws -> Data {
        var copy = doc
        copy.thumbnailData = nil
        return try JSONEncoder().encode(Checkpoint(copyID: UUID(), capturedAt: Date(), document: copy))
    }

    private func write(_ data: Data, id: UUID) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: file(id), options: .atomic)
    }

    func schedule(_ doc: SketchDocument, onError: @escaping @Sendable () -> Void) {
        lock.lock()
        defer { lock.unlock() }
        pending[doc.id] = doc
        guard tickets[doc.id] == nil else { return }
        let ticket = UUID()
        tickets[doc.id] = ticket
        enqueue(doc.id, ticket: ticket, onError: onError)
    }

    private func enqueue(_ id: UUID, ticket: UUID, onError: @escaping @Sendable () -> Void) {
        // Throttle from the first edit. A continuous stream of strokes must
        // never push the next checkpoint indefinitely into the future.
        worker.asyncAfter(deadline: .now() + .milliseconds(350)) { [self] in
            lock.lock()
            guard tickets[id] == ticket, let doc = pending.removeValue(forKey: id) else {
                lock.unlock()
                return
            }
            lock.unlock()
            let encoded = Result { try encode(doc) }
            lock.lock()
            guard tickets[id] == ticket else { lock.unlock(); return }
            var failed = false
            do { try write(encoded.get(), id: id) } catch { failed = true }
            if pending[id] != nil { enqueue(id, ticket: ticket, onError: onError) }
            else { tickets[id] = nil }
            lock.unlock()
            if failed { onError() }
        }
    }

    /// Last resort when the normal document write fails, including on backgrounding.
    func checkpointNow(_ doc: SketchDocument) throws {
        let data = try encode(doc)
        lock.lock()
        defer { lock.unlock() }
        pending[doc.id] = nil
        tickets[doc.id] = nil
        try write(data, id: doc.id)
    }

    /// Invalidate an encoder already running as well as any queued snapshot.
    func discard(_ id: UUID) throws {
        lock.lock()
        defer { lock.unlock() }
        pending[id] = nil
        tickets[id] = nil
        let url = file(id)
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }

    /// Called once at launch, before accepting editor changes. Never write
    /// back to the original URL, even when iCloud hasn't downloaded it yet.
    @MainActor
    func restore(into directory: URL, originals: [SketchDocument]) -> Report {
        var report = Report()
        let fm = FileManager.default
        guard fm.fileExists(atPath: folder.path) else { return report }
        let files: [URL]
        do { files = try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile { return report }
        catch { report.failures += 1; return report }

        for url in files where url.pathExtension == "recovery" {
            do {
                let record = try JSONDecoder().decode(Checkpoint.self, from: Data(contentsOf: url))
                var doc = record.document
                guard url.lastPathComponent.hasPrefix(doc.id.uuidString + "-"), record.copyID != doc.id,
                      doc.canvasWidth > 0, doc.canvasHeight > 0,
                      doc.canvasWidth <= 8192, doc.canvasHeight <= 8192,
                      doc.pages.allSatisfy({ $0.layers.indices.contains($0.activeLayerIndex) }) else {
                    report.failures += 1
                    continue
                }
                if var original = originals.first(where: { $0.id == doc.id }) {
                    // The app may have stopped between a successful primary write
                    // and checkpoint removal. Ignore thumbnail and save timestamp.
                    original.thumbnailData = nil
                    original.modifiedAt = doc.modifiedAt
                    if original == doc {
                        try fm.removeItem(at: url)
                        continue
                    }
                }
                doc.id = record.copyID
                doc.title += " (Recovered)"
                doc.createdAt = record.capturedAt
                doc.modifiedAt = record.capturedAt
                let target = directory.appendingPathComponent(doc.fileName)
                if fm.fileExists(atPath: target.path) {
                    let saved = try JSONDecoder().decode(SketchDocument.self, from: Data(contentsOf: target))
                    guard saved.id == doc.id, saved.createdAt == record.capturedAt else {
                        report.failures += 1
                        continue
                    }
                } else {
                    let scale = min(1, 600 / max(doc.canvasWidth, doc.canvasHeight))
                    doc.thumbnailData = LayerCompositor.composite(doc, scale: scale).pngData()
                    try JSONEncoder().encode(doc).write(to: target, options: .atomic)
                    report.copies.append(doc)
                }
                try fm.removeItem(at: url)
            } catch {
                // An unreadable file or offline destination must not consume the
                // checkpoint or block recovery of other sketches.
                report.failures += 1
            }
        }
        return report
    }
}

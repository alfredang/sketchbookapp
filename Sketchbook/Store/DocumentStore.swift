import Foundation
import Combine

/// Persists `SketchDocument`s to the user's **iCloud Documents** container so
/// sketches sync across their iPad / iPhone. Falls back to the app's local
/// Documents directory when iCloud is unavailable (e.g. signed-out simulator).
@MainActor
final class DocumentStore: ObservableObject {
    @Published private(set) var documents: [SketchDocument] = []
    @Published private(set) var usingICloud: Bool = false

    @Published var recoveryNotice: String?
    @Published private(set) var saveWarning: String?
    private var warnedSketchID: UUID?

    private func warn(_ message: String, for id: UUID) {
        warnedSketchID = id
        saveWarning = message
    }
    private let recovery = SketchRecovery()
    private var checkedRecovery = false

    func checkpoint(_ doc: SketchDocument) {
        let id = doc.id
        recovery.schedule(doc) { [weak self] in
            Task { @MainActor in
                self?.warn("Automatic recovery could not save a local copy. Check the available storage.", for: id)
            }
        }
    }

    private let ubiquityContainerID = "iCloud.com.tertiaryinfotech.sketchbookapp"
    private let fileExtension = "sketch"
    private var metadataQuery: NSMetadataQuery?

    init() {
        resolveContainerAndLoad()
    }

    // MARK: - Container resolution

    /// Directory where sketches live. Prefers the iCloud `Documents` folder.
    private func documentsDirectory() -> URL {
        let fm = FileManager.default
        if let container = fm.url(forUbiquityContainerIdentifier: ubiquityContainerID) {
            let docs = container.appendingPathComponent("Documents", isDirectory: true)
            try? fm.createDirectory(at: docs, withIntermediateDirectories: true)
            usingICloud = true
            return docs
        }
        usingICloud = false
        return fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    private func resolveContainerAndLoad() {
        // Resolving the ubiquity container can block; do it off the main actor.
        Task.detached { [weak self] in
            guard let self else { return }
            await self.reload()
        }
    }

    // MARK: - CRUD

    func reload() async {
        let dir = documentsDirectory()
        let fm = FileManager.default
        let urls = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey]))?
            .filter { $0.pathExtension == fileExtension } ?? []
        var loaded: [SketchDocument] = []
        for url in urls {
            // Make sure iCloud has materialised the file locally.
            try? fm.startDownloadingUbiquitousItem(at: url)
            if let data = try? Data(contentsOf: url),
               let doc = try? JSONDecoder().decode(SketchDocument.self, from: data) {
                loaded.append(doc)
            }
        }
        if !checkedRecovery {
            checkedRecovery = true
            let report = recovery.restore(into: dir, originals: loaded)
            loaded.append(contentsOf: report.copies)
            var notices: [String] = []
            if !report.copies.isEmpty {
                notices.append("Restored \(report.copies.count) sketch\(report.copies.count == 1 ? "" : "es") after an interruption. Look for “(Recovered)” in the Gallery. Your originals are unchanged.")
            }
            if report.failures > 0 {
                notices.append("Some recovery files could not be processed. They are kept for another attempt at launch.")
            }
            if !notices.isEmpty { recoveryNotice = notices.joined(separator: " ") }
        }
        loaded.sort { $0.modifiedAt > $1.modifiedAt }
        // Screenshot-only sample seeding (gated by SKETCH_SEED env; no-op in production).
        if loaded.isEmpty && SampleArt.seedRequested {
            for s in SampleArt.makeSamples() { loaded.append(save(s)) }
            loaded.sort { $0.modifiedAt > $1.modifiedAt }
        }
        // One-time starter artwork: the layered "Moonlit Night" sketch
        // (skipped under UI tests, which expect a predictable gallery).
        let seedKey = "seededMoonlitNight.v1"
        let isUITest = ProcessInfo.processInfo.environment["UITEST_DISABLE_ORIENTATION_LOCK"] != nil
        if !UserDefaults.standard.bool(forKey: seedKey) && !isUITest {
            UserDefaults.standard.set(true, forKey: seedKey)
            loaded.insert(save(NightScene.makeDocument()), at: 0)
        }
        self.documents = loaded
    }

    @discardableResult
    func save(_ document: SketchDocument) -> SketchDocument {
        saveChecked(document) ?? document
    }

    /// Only publish a new modification date after the sketch is on disk.
    func saveChecked(_ document: SketchDocument) -> SketchDocument? {
        var doc = document
        doc.modifiedAt = Date()
        let url = documentsDirectory().appendingPathComponent(doc.fileName)
        do {
            try JSONEncoder().encode(doc).write(to: url, options: .atomic)
        } catch {
            do {
                try recovery.checkpointNow(document)
                warn("Sketch save failed. A recovery copy is stored on this device. Check storage and try saving again.", for: doc.id)
            } catch {
                warn("Sketch save and local recovery both failed. Keep the sketch open and free up storage before retrying.", for: doc.id)
            }
            return nil
        }
        if warnedSketchID == doc.id {
            warnedSketchID = nil
            saveWarning = nil
        }
        do { try recovery.discard(doc.id) }
        catch { recoveryNotice = "The sketch was saved, but its local recovery file could not be cleared." }
        if let idx = documents.firstIndex(where: { $0.id == doc.id }) {
            documents[idx] = doc
        } else {
            documents.insert(doc, at: 0)
        }
        documents.sort { $0.modifiedAt > $1.modifiedAt }
        return doc
    }

    /// Star / unstar a sketch without bumping its modified date.
    func toggleFavorite(_ document: SketchDocument) {
        guard let idx = documents.firstIndex(where: { $0.id == document.id }) else { return }
        documents[idx].isFavorite.toggle()
        let doc = documents[idx]
        let url = documentsDirectory().appendingPathComponent(doc.fileName)
        if let data = try? JSONEncoder().encode(doc) { try? data.write(to: url, options: .atomic) }
    }

    func delete(_ document: SketchDocument) {
        let url = documentsDirectory().appendingPathComponent(document.fileName)
        do {
            try recovery.discard(document.id)
            try FileManager.default.removeItem(at: url)
        } catch {
            recoveryNotice = "The sketch could not be deleted. Please try again."
            return
        }
        documents.removeAll { $0.id == document.id }
    }

    /// Duplicate an existing sketch into a brand-new document.
    @discardableResult
    func duplicate(_ document: SketchDocument) -> SketchDocument {
        var copy = document
        copy.id = UUID()
        copy.title = document.title + " copy"
        copy.createdAt = Date()
        copy.modifiedAt = Date()
        return save(copy)
    }
}

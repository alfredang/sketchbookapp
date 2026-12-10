import Combine
import PencilKit
import SwiftUI
import UIKit

/// Casting to a Mac / PC screen ("Sketchbook Cast", alfredang.github.io/sketchbook-cast).
///
/// The screen opens a room in Firebase Realtime Database and shows its QR code;
/// this side joins it and streams what is drawn (see the protocol notes at the
/// top of `web/cast.js` in the sketchbook-cast repo):
///
///   cast/<CODE>/tablet  { name, on, t }   heartbeat every 5 s (t = server time)
///   cast/<CODE>/page    { img, id, w, h, n, of, seq, upto }  the exact page, JPEG
///   cast/<CODE>/live    { seq, c, a, w, e, p: { k00000: "x,y,f;…" } }  stroke in progress
///
/// Everything goes over the REST API (no Firebase SDK); writes are serial per
/// lane and coalesced, so a slow network drops intermediate frames, never order.
@MainActor
final class CastSession: ObservableObject {
    static let shared = CastSession()

    enum Status: Equatable {
        case idle
        case connecting
        case live
        case failed(String)
    }

    @Published private(set) var code: String?
    @Published private(set) var status: Status = .idle

    var isActive: Bool { code != nil && status == .live }

    static let databaseURL = URL(string: "https://edtools-whiteboard-asia-default-rtdb.asia-southeast1.firebasedatabase.app")!
    static let codeAlphabet = Set("ABCDEFGHJKMNPQRSTUVWXYZ23456789")

    private var liveLane: CastLane?
    private var pageLane: CastLane?
    private var heartbeat: Timer?

    // Live stroke state
    private var seq = 0
    private var activeSeq: Int?
    private var sentCount = 0
    private var chunkIndex = 0
    private var lastSent: CGPoint?
    private var buffer: [String] = []
    private var flushTimer: Timer?
    private var finished: [(seq: Int, at: CFTimeInterval)] = []

    // Page snapshots
    private weak var editor: EditorViewModel?
    private var documentWatch: AnyCancellable?
    private var snapshotWork: DispatchWorkItem?
    private var pageSeq = 0
    private var pageDirty = false
    private var encoding = false

    private init() {}

    // MARK: - Pairing

    /// The room code in a scanned QR (`…?room=ABC234`) or typed text.
    nonisolated static func parseCode(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let comps = URLComponents(string: trimmed),
           let room = comps.queryItems?.first(where: { $0.name == "room" })?.value {
            return normalise(room)
        }
        return normalise(trimmed)
    }

    nonisolated private static func normalise(_ raw: String) -> String? {
        let code = raw.uppercased().filter { !$0.isWhitespace && $0 != "-" }
        guard code.count == 6, code.allSatisfy({ codeAlphabet.contains($0) }) else { return nil }
        return code
    }

    /// Join the screen's room. Throws a user-facing message when it can't.
    func connect(_ code: String) async throws {
        disconnect()
        status = .connecting
        do {
            var request = URLRequest(url: Self.url("cast/\(code)/meta"))
            request.timeoutInterval = 10
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                throw CastError.message("This session has ended. Open a new one on the screen.")
            }
            let meta = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) as? [String: Any]
            guard let created = meta?["created"] as? Double else {
                throw CastError.message("No screen is showing the code \(code). Check the code and try again.")
            }
            if Date().timeIntervalSince1970 * 1000 - created > 47 * 3600 * 1000 {
                throw CastError.message("This session has ended. Open a new one on the screen.")
            }
        } catch let error as CastError {
            status = .failed(error.text)
            throw error
        } catch {
            let err = CastError.message("Can't reach the screen. Check the internet connection.")
            status = .failed(err.text)
            throw err
        }

        self.code = code
        let base = Self.databaseURL.appendingPathComponent("cast/\(code)")
        let onFail: @Sendable (Int) -> Void = { [weak self] status in
            Task { @MainActor in self?.writeFailed(status) }
        }
        liveLane = CastLane(url: base, onFailure: onFail)
        pageLane = CastLane(url: base, onFailure: onFail)
        seq = 0
        pageSeq = 0
        finished = []
        status = .live
        beat()
        heartbeat = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { _ in
            Task { @MainActor in CastSession.shared.beat() }
        }
        if editor != nil { scheduleSnapshot(after: 0) }
    }

    func disconnect() {
        heartbeat?.invalidate()
        heartbeat = nil
        flushTimer?.invalidate()
        flushTimer = nil
        snapshotWork?.cancel()
        if code != nil {
            liveLane?.send(["tablet/on": false, "tablet/t": Self.serverTime, "live": NSNull()])
        }
        liveLane = nil
        pageLane = nil
        code = nil
        activeSeq = nil
        buffer = []
        status = .idle
    }

    private func writeFailed(_ httpStatus: Int) {
        guard code != nil else { return }
        // 401/403: the rules refuse the room (expired or deleted on the screen).
        if httpStatus == 401 || httpStatus == 403 || httpStatus == 404 {
            disconnect()
            status = .failed("The screen ended this session.")
        }
    }

    private func beat() {
        guard code != nil else { return }
        liveLane?.send(["tablet/name": String(UIDevice.current.name.prefix(60)),
                        "tablet/on": true,
                        "tablet/t": Self.serverTime])
    }

    // MARK: - Editor

    /// The open editor; its page is streamed while casting.
    func attach(_ vm: EditorViewModel) {
        editor = vm
        documentWatch = vm.$document
            .dropFirst()
            .sink { [weak self] _ in self?.scheduleSnapshot(after: 0.3) }
        if code != nil { scheduleSnapshot(after: 0) }
    }

    func detach(_ vm: EditorViewModel) {
        guard editor === vm else { return }
        documentWatch = nil
        editor = nil
    }

    private func scheduleSnapshot(after delay: TimeInterval) {
        guard code != nil, editor != nil else { return }
        snapshotWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.snapshot() }
        }
        snapshotWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// Render the current page and send it (off the main thread for the JPEG).
    private func snapshot() {
        guard code != nil, let vm = editor, let lane = pageLane else { return }
        // Never render mid-stroke or while the last page is still encoding.
        if activeSeq != nil || encoding { pageDirty = true; return }
        pageDirty = false
        let doc = vm.document
        let size = doc.canvasSize
        guard size.width > 0, size.height > 0 else { return }
        let scale = min(1600 / max(size.width, size.height), 2)
        let image = LayerCompositor.composite(doc, scale: scale)
        let now = CACurrentMediaTime()
        // Strokes lifted a moment ago are committed by now.
        let upto = finished.last(where: { now - $0.at > 0.05 })?.seq ?? 0
        pageSeq += 1
        let fields: [String: Any] = [
            "id": doc.pages.indices.contains(doc.currentPageIndex)
                ? doc.pages[doc.currentPageIndex].id.uuidString : "page",
            "w": Double(size.width), "h": Double(size.height),
            "n": doc.currentPageIndex + 1, "of": doc.pages.count,
            "seq": pageSeq, "upto": upto,
        ]
        encoding = true
        Task.detached(priority: .userInitiated) {
            let jpeg = image.jpegData(compressionQuality: 0.72)
            await MainActor.run {
                let session = CastSession.shared
                session.encoding = false
                if let jpeg, session.pageLane === lane {
                    var page = fields
                    page["img"] = jpeg.base64EncodedString()
                    lane.send(["page": page]) { [weak session] in
                        // The viewer drops strokes up to `upto`; clear the stale preview.
                        Task { @MainActor in
                            guard let session, session.activeSeq == nil,
                                  session.seq <= upto, session.seq > 0 else { return }
                            session.liveLane?.send(["live": NSNull()])
                        }
                    }
                }
                if session.pageDirty { session.scheduleSnapshot(after: 0.1) }
            }
        }
    }

    // MARK: - Live strokes

    /// Called by the canvas for every new touch sample and on lift.
    func captureChanged(samples: [StrokeSample], tracking: Bool, cancelled: Bool, tool: PKTool) {
        guard code != nil, let lane = liveLane else { return }
        if activeSeq == nil {
            guard tracking, !samples.isEmpty else { return }
            let style = Self.style(of: tool)
            guard let style else { return }
            seq += 1
            activeSeq = seq
            sentCount = 0
            chunkIndex = 0
            lastSent = nil
            buffer = []
            appendPoints(samples)
            var live: [String: Any] = ["seq": seq, "c": style.hex, "a": style.alpha,
                                       "w": style.width, "e": style.eraser ? 1 : 0]
            if !buffer.isEmpty {
                live["p"] = [chunkKey(): buffer.joined(separator: ";")]
                buffer = []
            }
            lane.send(["live": live])
            flushTimer?.invalidate()
            flushTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 12, repeats: true) { _ in
                Task { @MainActor in CastSession.shared.flush() }
            }
            if !tracking { endStroke(cancelled: cancelled) }
            return
        }
        appendPoints(samples)
        if !tracking { endStroke(cancelled: cancelled) }
    }

    private func endStroke(cancelled: Bool) {
        flushTimer?.invalidate()
        flushTimer = nil
        guard let current = activeSeq else { return }
        if cancelled {
            buffer = []
            liveLane?.send(["live": NSNull()])
        } else {
            flush()
            finished.append((current, CACurrentMediaTime()))
            if finished.count > 20 { finished.removeFirst(finished.count - 20) }
        }
        activeSeq = nil
        if pageDirty { scheduleSnapshot(after: 0.3) }
    }

    private func flush() {
        guard activeSeq != nil, !buffer.isEmpty, let lane = liveLane else { return }
        lane.send(["live/p/\(chunkKey())": buffer.joined(separator: ";")])
        buffer = []
    }

    private func chunkKey() -> String {
        defer { chunkIndex += 1 }
        return String(format: "k%05d", chunkIndex)
    }

    private func appendPoints(_ samples: [StrokeSample]) {
        guard sentCount < samples.count else { return }
        let feel = PenFeelStore.current
        for (i, s) in samples[sentCount...].enumerated() {
            let isLast = sentCount + i == samples.count - 1
            if let last = lastSent, !isLast,
               hypot(s.location.x - last.x, s.location.y - last.y) < 1.5 { continue }
            if let last = lastSent, last == s.location { continue }
            lastSent = s.location
            let p = feel.pressure(force: s.force, maximumForce: s.maximumForce, isPencil: s.isPencil)
            let f = 0.3 + 0.7 * min(max(p, 0), 1)
            buffer.append(String(format: "%.1f,%.1f,%.2f", s.location.x, s.location.y, f))
        }
        sentCount = samples.count
    }

    private static func style(of tool: PKTool) -> (hex: String, alpha: Double, width: Double, eraser: Bool)? {
        if let ink = tool as? PKInkingTool {
            var a: CGFloat = 1
            ink.color.getRed(nil, green: nil, blue: nil, alpha: &a)
            let alpha = ink.inkType == .marker ? min(Double(a), 0.6) : Double(a)
            return (ink.color.hexString,
                    max(alpha, 0.05), Double(ink.width), false)
        }
        if let eraser = tool as? PKEraserTool {
            let width: Double
            if #available(iOS 16.4, *) { width = Double(eraser.width) } else { width = 20 }
            return ("#ffffff", 1, width, true)
        }
        return nil
    }

    // MARK: - REST

    static let serverTime: [String: String] = [".sv": "timestamp"]

    nonisolated static func url(_ path: String) -> URL {
        databaseURL.appendingPathComponent(path + ".json")
    }
}

enum CastError: Error {
    case message(String)
    var text: String { if case .message(let t) = self { return t }; return "" }
}

/// One serial write lane: a PATCH at the room, with later writes merged into
/// the waiting one (multi-path keys, so "live" replaces "live/p/k00003").
final class CastLane: @unchecked Sendable {
    private let url: URL
    private let onFailure: @Sendable (Int) -> Void
    private let lock = NSLock()
    private var pending: [String: Any] = [:]
    private var callbacks: [() -> Void] = []
    private var inFlight = false

    init(url: URL, onFailure: @escaping @Sendable (Int) -> Void) {
        self.url = url.appendingPathExtension("json")
        self.onFailure = onFailure
    }

    func send(_ update: [String: Any], completion: (() -> Void)? = nil) {
        lock.lock()
        for (path, value) in update { Self.merge(path, value, into: &pending) }
        if let completion { callbacks.append(completion) }
        let start = !inFlight
        if start { inFlight = true }
        lock.unlock()
        if start { next() }
    }

    /// Put `path = value` into a multi-path update without overlapping keys.
    static func merge(_ path: String, _ value: Any, into pending: inout [String: Any]) {
        // A newer write to an ancestor replaces everything under it.
        for key in pending.keys where key.hasPrefix(path + "/") { pending.removeValue(forKey: key) }
        // A write under a waiting ancestor goes into that ancestor's value.
        if let ancestor = pending.keys.first(where: { path.hasPrefix($0 + "/") }) {
            let rest = path.dropFirst(ancestor.count + 1).split(separator: "/").map(String.init)
            var tree = pending[ancestor] as? [String: Any] ?? [:]
            set(rest[...], value, in: &tree)
            pending[ancestor] = tree
            return
        }
        pending[path] = value
    }

    private static func set(_ path: ArraySlice<String>, _ value: Any, in tree: inout [String: Any]) {
        guard let head = path.first else { return }
        if path.count == 1 { tree[head] = value; return }
        var child = tree[head] as? [String: Any] ?? [:]
        set(path.dropFirst(), value, in: &child)
        tree[head] = child
    }

    private func next() {
        lock.lock()
        guard !pending.isEmpty else {
            inFlight = false
            lock.unlock()
            return
        }
        let body = pending
        let done = callbacks
        pending = [:]
        callbacks = []
        lock.unlock()

        var request = URLRequest(url: url.appending(queryItems: [URLQueryItem(name: "print", value: "silent")]))
        request.httpMethod = "PATCH"
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        URLSession.shared.dataTask(with: request) { [self] _, response, error in
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if error == nil, !(200..<300).contains(status) { onFailure(status) }
            if error == nil, (200..<300).contains(status) { done.forEach { $0() } }
            next()
        }.resume()
    }
}

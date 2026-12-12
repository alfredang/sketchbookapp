import AVFoundation
import Photos
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import ImageIO

/// What to share, modelled on Procreate's Actions → Share and Video menus:
/// flattened image formats, a multi-page PDF, and a time-lapse video of the
/// page being drawn (30 seconds, or full length), plus one-tap Instagram.
enum ShareFormat: String, CaseIterable, Identifiable {
    case png, jpeg, pdf, timelapse30, timelapseFull

    var id: String { rawValue }

    var title: String {
        switch self {
        case .png: return "Image (PNG)"
        case .jpeg: return "Image (JPEG)"
        case .pdf: return "PDF (All Pages)"
        case .timelapse30: return "Time-lapse Video (30 s)"
        case .timelapseFull: return "Time-lapse Video (Full Length)"
        }
    }

    var systemImage: String {
        switch self {
        case .png, .jpeg: return "photo"
        case .pdf: return "doc.richtext"
        case .timelapse30, .timelapseFull: return "film"
        }
    }

    var isVideo: Bool { self == .timelapse30 || self == .timelapseFull }
}

/// Builds share files in a temporary folder.
@MainActor
enum ShareExporter {

    private static func tempURL(_ name: String, _ ext: String) -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Share", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let safe = name.components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>")).joined(separator: "-")
        let url = dir.appendingPathComponent("\(safe.isEmpty ? "Sketch" : safe).\(ext)")
        try? FileManager.default.removeItem(at: url)
        return url
    }

    /// The flattened current page (no tracing references), at 2× canvas size.
    static func image(_ document: SketchDocument) -> UIImage {
        LayerCompositor.composite(document, includeReference: false, includeBackground: true, scale: 2)
    }

    static func imageFile(_ document: SketchDocument, jpeg: Bool) -> URL? {
        let img = image(document)
        let url = tempURL(document.title, jpeg ? "jpg" : "png")
        guard let data = encoded(img, jpeg: jpeg, dpi: document.dpi) else { return nil }
        return (try? data.write(to: url)) != nil ? url : nil
    }

    /// PNG / JPEG data tagged with the sketch's DPI, so it prints at the size
    /// it was made for. The image is rendered at `img.scale`× the canvas, so
    /// the tag is scaled the same way.
    static func encoded(_ img: UIImage, jpeg: Bool, dpi: Double) -> Data? {
        guard let cg = img.cgImage else { return jpeg ? img.jpegData(compressionQuality: 0.92) : img.pngData() }
        let data = NSMutableData()
        let type = (jpeg ? UTType.jpeg : UTType.png).identifier as CFString
        guard let dest = CGImageDestinationCreateWithData(data, type, 1, nil) else { return nil }
        let tagged = dpi * Double(img.scale)
        var props: [CFString: Any] = [kCGImagePropertyDPIWidth: tagged, kCGImagePropertyDPIHeight: tagged]
        if jpeg { props[kCGImageDestinationLossyCompressionQuality] = 0.92 }
        CGImageDestinationAddImage(dest, cg, props as CFDictionary)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }

    /// Every page as one page of a PDF, in page order.
    static func pdfFile(_ document: SketchDocument) -> URL? {
        let url = tempURL(document.title, "pdf")
        // PDF pages are in points (1/72 in): size them for the sketch's DPI so
        // an A4 sketch prints as A4.
        let points = 72 / max(document.dpi, 1)
        let size = CGSize(width: document.canvasSize.width * points, height: document.canvasSize.height * points)
        let bounds = CGRect(origin: .zero, size: size)
        let renderer = UIGraphicsPDFRenderer(bounds: bounds)
        do {
            try renderer.writePDF(to: url) { ctx in
                for i in document.pages.indices {
                    var doc = document
                    doc.currentPageIndex = i
                    let img = LayerCompositor.composite(doc, includeReference: false,
                                                        includeBackground: true, scale: 1.5)
                    ctx.beginPage()
                    img.draw(in: bounds)
                }
            }
            return url
        } catch { return nil }
    }

    /// Time-lapse of the current page, built from the stroke history (the
    /// same timeline as Replay). `maxSeconds` nil = full length (about 4
    /// strokes a second, capped at 3 minutes). The finished artwork is held
    /// for 2 seconds at the end, as Procreate does.
    static func timelapseFile(_ document: SketchDocument, maxSeconds: Double?,
                              progress: @escaping (Double) -> Void) async -> URL? {
        let page = document.pages[min(document.currentPageIndex, document.pages.count - 1)]
        let player = ReplayPlayer(page: page, canvasSize: document.canvasSize,
                                  backgroundHex: document.backgroundHex, template: document.template)
        let events = Double(player.events.count)
        guard events > 0 else { return nil }
        let fps = 30.0
        let drawSeconds: Double = {
            let natural = max(3, events / 4)
            if let maxSeconds { return min(natural, maxSeconds - 2) }
            return min(natural, 180)
        }()
        let drawFrames = max(Int(drawSeconds * fps), 2)
        let holdFrames = Int(2 * fps)

        let firstFrame = player.frame
        let w = Int(firstFrame.size.width * firstFrame.scale) / 2 * 2
        let h = Int(firstFrame.size.height * firstFrame.scale) / 2 * 2
        guard w > 0, h > 0 else { return nil }

        let url = tempURL(document.title + " Time-lapse", "mp4")
        guard let writer = try? AVAssetWriter(outputURL: url, fileType: .mp4) else { return nil }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: w,
            AVVideoHeightKey: h,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 8_000_000],
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
            kCVPixelBufferWidthKey as String: w,
            kCVPixelBufferHeightKey as String: h,
        ])
        guard writer.canAdd(input) else { return nil }
        writer.add(input)
        guard writer.startWriting() else { return nil }
        writer.startSession(atSourceTime: .zero)

        let total = drawFrames + holdFrames
        for f in 0..<total {
            let t = min(Double(f) / Double(drawFrames - 1), 1)
            player.progress = t * events
            while !input.isReadyForMoreMediaData { try? await Task.sleep(nanoseconds: 2_000_000) }
            guard let buffer = pixelBuffer(player.frame, width: w, height: h, pool: adaptor.pixelBufferPool) else { continue }
            adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(f), timescale: CMTimeScale(fps)))
            if f % 6 == 0 {
                progress(Double(f) / Double(total))
                await Task.yield()
            }
        }
        input.markAsFinished()
        await writer.finishWriting()
        progress(1)
        return writer.status == .completed ? url : nil
    }

    private static func pixelBuffer(_ image: UIImage, width: Int, height: Int,
                                    pool: CVPixelBufferPool?) -> CVPixelBuffer? {
        var buffer: CVPixelBuffer?
        if let pool { CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) }
        if buffer == nil {
            CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32ARGB,
                                [kCVPixelBufferCGImageCompatibilityKey: true,
                                 kCVPixelBufferCGBitmapContextCompatibilityKey: true] as CFDictionary, &buffer)
        }
        guard let buffer, let cg = image.cgImage else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let ctx = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height,
                                  bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue) else { return nil }
        ctx.setFillColor(UIColor.white.cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
        return buffer
    }

    // MARK: - Instagram

    static var instagramInstalled: Bool {
        guard let url = URL(string: "instagram://app") else { return false }
        return UIApplication.shared.canOpenURL(url)
    }

    /// Instagram's own share flow: save the image or video to Photos (add-only
    /// access), then open Instagram on that item, where the user picks Post,
    /// Story or Reel. Returns false when Instagram isn't installed or Photos
    /// access was refused, so the caller can fall back to the share sheet.
    static func shareToInstagram(_ file: URL, isVideo: Bool) async -> Bool {
        guard instagramInstalled else { return false }
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { return false }
        var localID: String?
        do {
            try await PHPhotoLibrary.shared().performChanges {
                let req = isVideo
                    ? PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: file)
                    : PHAssetChangeRequest.creationRequestForAssetFromImage(atFileURL: file)
                localID = req?.placeholderForCreatedAsset?.localIdentifier
            }
        } catch { return false }
        guard let localID,
              let encoded = localID.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "instagram://library?LocalIdentifier=\(encoded)") else { return false }
        return await UIApplication.shared.open(url)
    }
}

/// The system share sheet (AirDrop, Messages, Mail, Save to Photos/Files,
/// Instagram, TikTok, X, Facebook, WhatsApp … whatever is installed).
struct ActivityShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    var onDone: () -> Void = {}

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let vc = UIActivityViewController(activityItems: items, applicationActivities: nil)
        vc.completionWithItemsHandler = { _, _, _, _ in onDone() }
        return vc
    }

    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

/// Identifiable wrapper so a share sheet can be driven by `.sheet(item:)`.
struct SharePayload: Identifiable {
    let id = UUID()
    let url: URL
}

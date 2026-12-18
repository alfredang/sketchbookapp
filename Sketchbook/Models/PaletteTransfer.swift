import UIKit
import ImageIO
import ZIPFoundation

enum PaletteTransfer {
    enum Failure: LocalizedError {
        case format, large, empty
        var errorDescription: String? {
            switch self {
            case .format: return "Choose a valid .swatches palette or a supported image."
            case .large: return "This palette is too large. Choose a smaller file."
            case .empty: return "No usable colours were found."
            }
        }
    }

    private static let limit = 4 * 1024 * 1024

    static func read(_ url: URL) throws -> ColorPalette {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard url.pathExtension.lowercased() == "swatches" else {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { throw Failure.format }
            return try image(source, name: url.deletingPathExtension().lastPathComponent)
        }
        guard let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              size <= limit else { throw Failure.large }
        let zip = try Archive(url: url, accessMode: .read)
        guard let entry = zip.first(where: { $0.type == .file && $0.path.lowercased() == "swatches.json" })
        else { throw Failure.format }
        guard entry.uncompressedSize <= UInt64(limit) else { throw Failure.large }
        var data = Data()
        let crc = try zip.extract(entry) { part in
            guard part.count <= limit - data.count else { throw Failure.large }
            data.append(part)
        }
        guard crc == entry.checksum, data.count == Int(entry.uncompressedSize) else { throw Failure.format }
        return try decode(data, fallback: url.deletingPathExtension().lastPathComponent)
    }

    static func decode(_ data: Data, fallback: String) throws -> ColorPalette {
        let json = try JSONSerialization.jsonObject(with: data)
        let object = (json as? [String: Any]) ?? (json as? [[String: Any]])?.first
        guard let slots = object?["swatches"] as? [Any] else { throw Failure.format }
        guard slots.count <= 4096 else { throw Failure.large }
        let name = (object?["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var colors: [String] = []
        for slot in slots where !(slot is NSNull) {
            guard let item = slot as? [String: Any] else { throw Failure.format }
            let color: UIColor
            if let h = item["hue"] as? Double, let s = item["saturation"] as? Double,
               let b = item["brightness"] as? Double, [h,s,b].allSatisfy({ (0...1).contains($0) }) {
                color = UIColor(hue: CGFloat(h), saturation: CGFloat(s), brightness: CGFloat(b), alpha: 1)
            } else if let rgb = item["components"] as? [Double], rgb.count == 3,
                      rgb.allSatisfy({ (0...1).contains($0) }) {
                color = UIColor(red: CGFloat(rgb[0]), green: CGFloat(rgb[1]), blue: CGFloat(rgb[2]), alpha: 1)
            } else { throw Failure.format }
            colors.append(color.hexString)
        }
        guard !colors.isEmpty else { throw Failure.empty }
        return ColorPalette(name: name.isEmpty ? fallback : name, colors: colors)
    }

    static func export(_ palette: ColorPalette) throws -> URL {
        guard !palette.colors.isEmpty else { throw Failure.empty }
        guard palette.colors.count <= 4096 else { throw Failure.large }
        var slots: [Any] = []
        for hex in palette.colors {
            let c = UIColor(hex: hex)
            var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0
            var r: CGFloat = 0, g: CGFloat = 0, blue: CGFloat = 0
            c.getHue(&h, saturation: &s, brightness: &b, alpha: nil)
            c.getRed(&r, green: &g, blue: &blue, alpha: nil)
            let item: [String: Any] = ["hue": h, "saturation": s, "brightness": b, "alpha": 1,
                "colorSpace": 0, "colorModel": 0, "origin": 2, "components": [r,g,blue], "version": "5.0"]
            slots.append(item)
        }
        while slots.count < 30 { slots.append(NSNull()) }
        let data = try JSONSerialization.data(withJSONObject: ["name": palette.name, "swatches": slots])
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let safe = palette.name.components(separatedBy: CharacterSet(charactersIn: "/:\\").union(.controlCharacters))
            .joined(separator: "-").prefix(48)
        let url = folder.appendingPathComponent("\(safe).swatches")
        do {
            let zip = try Archive(url: url, accessMode: .create)
            try zip.addEntry(with: "Swatches.json", type: .file, uncompressedSize: Int64(data.count),
                             compressionMethod: .deflate) { offset, count in
                data.subdata(in: Int(offset)..<min(data.count, Int(offset) + count))
            }
            return url
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }

    static func photo(_ data: Data) throws -> ColorPalette {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { throw Failure.format }
        return try image(source, name: "Photo")
    }

    // Sample a small sRGB thumbnail, then split the most varied colour groups.
    private static func image(_ source: CGImageSource, name: String) throws -> ColorPalette {
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                       kCGImageSourceThumbnailMaxPixelSize: 96]
        guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { throw Failure.format }
        let w = thumbnail.width, h = thumbnail.height
        guard let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
              let bytes = context.data?.assumingMemoryBound(to: UInt8.self) else { throw Failure.format }
        context.draw(thumbnail, in: CGRect(x: 0, y: 0, width: w, height: h))
        var pixels: [SIMD3<Int>] = []
        for i in stride(from: 0, to: w * h * 4, by: 4) {
            let alpha = Int(bytes[i+3])
            guard alpha >= 128 else { continue }
            func channel(_ j: Int) -> Int { min(255, Int(bytes[i+j]) * 255 / alpha) }
            pixels.append(SIMD3(channel(0), channel(1), channel(2)))
        }
        withExtendedLifetime(context) {}
        guard !pixels.isEmpty else { throw Failure.empty }
        var groups = [pixels]
        while groups.count < 14 {
            var best = 0, axis = 0, score = 0
            for (index, group) in groups.enumerated() {
                for channel in 0..<3 {
                    let values = group.map { $0[channel] }
                    let range = (values.max() ?? 0) - (values.min() ?? 0)
                    if range >= 18, range * group.count > score {
                        best = index
                        axis = channel
                        score = range * group.count
                    }
                }
            }
            guard score > 0 else { break }
            let sorted = groups.remove(at: best).sorted { $0[axis] < $1[axis] }
            // Keep equal channel values together so a flat two-colour image
            // produces its two real colours even when their areas differ.
            let midpoint = sorted.count / 2
            let mid = (1..<sorted.count)
                .filter { sorted[$0 - 1][axis] != sorted[$0][axis] }
                .min { abs($0 - midpoint) < abs($1 - midpoint) } ?? midpoint
            groups.append(Array(sorted[..<mid]))
            groups.append(Array(sorted[mid...]))
        }
        var colors: [String] = []
        for group in groups.sorted(by: { $0.count > $1.count }) {
            let sum = group.reduce(SIMD3<Int>(repeating: 0)) { $0 &+ $1 }
            let hex = String(format: "#%02X%02X%02X", sum.x / group.count, sum.y / group.count, sum.z / group.count)
            if !colors.contains(hex) { colors.append(hex) }
        }
        return ColorPalette(name: name, colors: colors)
    }
}

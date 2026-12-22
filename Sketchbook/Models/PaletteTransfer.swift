import UIKit
import ImageIO
import CryptoKit
import ZIPFoundation

enum PaletteTransfer {
    enum Failure: LocalizedError {
        case format, large, empty, unsupported, missingPalette, damaged, multiple, missingFile
        var errorDescription: String? {
            switch self {
            case .format: return "The palette has an unsupported colour or an invalid swatch list."
            case .unsupported: return "This file isn't a palette archive or readable image. Check the download in Files."
            case .missingPalette: return "The archive has no Swatches.json file. Select the individual palette file."
            case .multiple: return "Several palettes were found. Open the folder and choose one palette file."
            case .missingFile: return "Choose a folder containing Swatches.json or a .swatches file, or select the file directly."
            case .damaged: return "The palette archive is incomplete or damaged. Download it again."
            case .large: return "This palette is too large. Choose a smaller file."
            case .empty: return "No usable colours were found."
            }
        }
    }

    private static let limit = 4 * 1024 * 1024

    static func read(_ url: URL) throws -> ColorPalette {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        // Keep security-scoped access open while Files downloads and reads
        // the selected document, including files managed by cloud providers.
        let fileURL = try paletteFile(in: url)
        var error: NSError?
        var result: Result<ColorPalette, Error>?
        NSFileCoordinator().coordinate(readingItemAt: fileURL, options: [], error: &error) { local in
            result = Result { try readFile(local) }
        }
        if let error { throw error }
        guard let result else { throw Failure.unsupported }
        return try result.get()
    }

    private static func paletteFile(in url: URL) throws -> URL {
        guard try url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else { return url }
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey]
        let children = try FileManager.default.contentsOfDirectory(at: url,
            includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles])
        var match: URL?
        for child in children {
            let name = child.lastPathComponent.lowercased()
            guard name == "swatches.json" || name.hasSuffix(".swatches") || name.hasSuffix(".swatches.zip") else { continue }
            let values = try child.resourceValues(forKeys: keys)
            guard values.isRegularFile == true, values.isSymbolicLink != true else { continue }
            guard match == nil else { throw Failure.multiple }
            match = child
        }
        guard let match else { throw Failure.missingFile }
        return match
    }

    private static func readFile(_ url: URL) throws -> ColorPalette {
        // Files and transfer services can rename palettes to .zip or append
        // a second extension. Inspect the header before choosing a decoder.
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let header = try file.read(upToCount: 128) ?? Data()
        let archive = header.starts(with: [0x50, 0x4b, 0x03, 0x04])
        let first = header.first { ![9, 10, 13, 32].contains($0) }
        let json = url.pathExtension.lowercased() == "json" || first == 123 || first == 91
        guard archive || json else {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { throw Failure.unsupported }
            return try image(source, name: url.deletingPathExtension().lastPathComponent)
        }
        guard try file.seekToEnd() <= UInt64(limit) else { throw Failure.large }
        let fallback = url.deletingPathExtension().lastPathComponent
        if !archive {
            try file.seek(toOffset: 0)
            let data = try file.read(upToCount: limit + 1) ?? Data()
            guard data.count <= limit else { throw Failure.large }
            return try decode(data, fallback: fallback)
        }
        let zip = try Archive(url: url, accessMode: .read)
        let entries = zip.filter { entry in
            entry.type == .file && !entry.path.hasPrefix("__MACOSX/") &&
                entry.path.split(separator: "/").last?.lowercased() == "swatches.json"
        }
        guard entries.count <= 1 else { throw Failure.multiple }
        guard let entry = entries.first else { throw Failure.missingPalette }
        guard entry.uncompressedSize <= UInt64(limit) else { throw Failure.large }
        var data = Data()
        let crc = try zip.extract(entry) { part in
            guard part.count <= limit - data.count else { throw Failure.large }
            data.append(part)
        }
        guard crc == entry.checksum, data.count == Int(entry.uncompressedSize) else { throw Failure.damaged }
        return try decode(data, fallback: fallback)
    }

    static func decode(_ data: Data, fallback: String) throws -> ColorPalette {
        let json = try JSONSerialization.jsonObject(with: data)
        let object = (json as? [String: Any]) ?? (json as? [[String: Any]])?.first
        guard let slots = object?["swatches"] as? [Any] else { throw Failure.format }
        guard slots.count <= 4096 else { throw Failure.large }
        let name = (object?["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var colors: [String] = []
        var profiles: [RGBProfile] = []
        var byID: [String: RGBProfile] = [:]
        for entry in object?["colorProfiles"] as? [[String: Any]] ?? [] {
            if let id = entry["hash"] as? String, let name = entry["iccName"] as? String,
               let profile = namedProfile(name) { byID[id] = profile }
        }
        var positions: [Int] = []
        for (position, slot) in slots.enumerated() where !(slot is NSNull) {
            positions.append(position)
            guard let item = slot as? [String: Any] else { throw Failure.format }
            let color: UIColor
            if let h = item["hue"] as? Double, let s = item["saturation"] as? Double,
               let b = item["brightness"] as? Double, [h,s,b].allSatisfy({ (0...1).contains($0) }) {
                color = UIColor(hue: CGFloat(h), saturation: CGFloat(s), brightness: CGFloat(b), alpha: 1)
            } else if let rgb = item["components"] as? [Double], rgb.count == 3,
                      rgb.allSatisfy({ (0...1).contains($0) }) {
                color = UIColor(red: CGFloat(rgb[0]), green: CGFloat(rgb[1]), blue: CGFloat(rgb[2]), alpha: 1)
            } else { throw Failure.format }
            let reference = (item["colorProfile"] ?? object?["colorProfile"]) as? String
            let flag = item["colorSpace"] ?? object?["colorSpace"]
            let profile: RGBProfile
            if let reference, let resolved = byID[reference] ?? namedProfile(reference) {
                profile = resolved
            } else if let name = flag as? String, let resolved = namedProfile(name) {
                profile = resolved
            } else if reference == nil && flag == nil {
                profile = .sRGB
            } else if reference == nil, let number = flag as? Int, number == 0 || number == 1 {
                profile = number == 1 ? .displayP3 : .sRGB
            } else { throw Failure.format }
            profiles.append(profile)
            colors.append(color.hexString)
        }
        guard !colors.isEmpty else { throw Failure.empty }
        return ColorPalette(name: name.isEmpty ? fallback : name, colors: colors, profiles: profiles, positions: positions)
    }

    private static func namedProfile(_ name: String) -> RGBProfile? {
        let key = name.lowercased().filter { $0.isLetter || $0.isNumber }
        if key.hasPrefix("displayp3") || key == "p3" { return .displayP3 }
        if key.hasPrefix("srgb") { return .sRGB }
        return nil
    }

    static func export(_ palette: ColorPalette) throws -> URL {
        guard !palette.colors.isEmpty else { throw Failure.empty }
        guard palette.colors.count <= 4096 else { throw Failure.large }
        var slots: [Any] = []
        var embedded: [[String: String]] = []
        var ids: [RGBProfile: String] = [:]
        for slot in palette.slots(keepingGaps: true) {
            guard let index = slot else { slots.append(NSNull()); continue }
            let hex = palette.colors[index]
            let profile = palette.profile(at: index)
            if ids[profile] == nil, let bytes = profile.space.copyICCData() {
                let data = bytes as Data
                let id = Data(SHA256.hash(data: data)).base64EncodedString()
                ids[profile] = id
                embedded.append(["hash": id, "iccName": profile.rawValue, "iccData": data.base64EncodedString()])
            }
            let c = UIColor(hex: hex)
            var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0
            var r: CGFloat = 0, g: CGFloat = 0, blue: CGFloat = 0
            c.getHue(&h, saturation: &s, brightness: &b, alpha: nil)
            c.getRed(&r, green: &g, blue: &blue, alpha: nil)
            var item: [String: Any] = ["hue": h, "saturation": s, "brightness": b, "alpha": 1,
                "colorSpace": profile == .displayP3 ? 1 : 0, "colorModel": 0, "origin": 2, "components": [r,g,blue], "version": "5.0"]
            item["colorProfile"] = ids[profile]
            slots.append(item)
        }
        while slots.count < 30 { slots.append(NSNull()) }
        let data = try JSONSerialization.data(withJSONObject: ["name": palette.name, "swatches": slots, "colorProfiles": embedded])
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
        guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { throw Failure.format }
        let profile: RGBProfile = thumbnail.colorSpace?.name == CGColorSpace.displayP3 ? .displayP3 : .sRGB
        let space = profile.space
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
        return ColorPalette(name: name, colors: colors, profiles: Array(repeating: profile, count: colors.count))
    }
}

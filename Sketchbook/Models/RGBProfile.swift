import SwiftUI
import UIKit

enum RGBProfile: String, Codable, CaseIterable {
    case sRGB = "sRGB"
    case displayP3 = "Display P3"

    var space: CGColorSpace {
        CGColorSpace(name: self == .displayP3 ? CGColorSpace.displayP3 : CGColorSpace.sRGB)!
    }

    // The picker edits numeric RGB/HSB channels. Attach the profile only
    // when those numbers become a drawing colour.
    func paint(_ channels: UIColor) -> UIColor {
        guard self == .displayP3 else { return channels }
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 1
        channels.getRed(&r, green: &g, blue: &b, alpha: &a)
        return UIColor(displayP3Red: r, green: g, blue: b, alpha: a)
    }

    func components(of color: UIColor) -> [CGFloat] {
        let cg = color.cgColor
        let converted = cg.converted(to: space, intent: .relativeColorimetric, options: nil)
        guard let values = converted?.components, values.count == 4 else { return [0, 0, 0, cg.alpha] }
        return values.map { min(1, max(0, $0)) }
    }

    func channels(of color: UIColor) -> UIColor {
        let v = components(of: color)
        return UIColor(red: v[0], green: v[1], blue: v[2], alpha: v[3])
    }

    func hex(_ color: UIColor) -> String { channels(of: color).hexString }

    // Use an explicit destination for fills and flattened PNG/JPEG artwork.
    // UIGraphicsImageRenderer otherwise chooses a space based on the device.
    func render(size: CGSize, scale: CGFloat, draw: (CGContext) -> Void) -> UIImage {
        let width = max(1, Int(ceil(size.width * scale)))
        let height = max(1, Int(ceil(size.height * scale)))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            let format = UIGraphicsImageRendererFormat.default()
            format.scale = scale
            return UIGraphicsImageRenderer(size: size, format: format).image { draw($0.cgContext) }
        }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: scale, y: -scale)
        UIGraphicsPushContext(context)
        defer { UIGraphicsPopContext() }
        draw(context)
        guard let cg = context.makeImage() else { return UIImage() }
        return UIImage(cgImage: cg, scale: scale, orientation: .up)
    }

    func input(_ text: String) -> UIColor? {
        var digits = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if digits.first == "#" { digits.removeFirst() }
        guard digits.count == 6, digits.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return nil }
        return paint(UIColor(hex: digits))
    }
}

struct RGBProfilePicker: View {
    @Binding var profile: RGBProfile
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Colour profile").font(.subheadline.weight(.semibold))
            Picker("Colour profile", selection: $profile) {
                ForEach(RGBProfile.allCases, id: \.self) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("colourProfile")
        }
    }
}

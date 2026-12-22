import SwiftUI

extension ColorPalette {
    /// Accept six-digit sRGB tokens, including the app's own shared HEX lists.
    static func fromHexList(_ text: String) -> ColorPalette? {
        guard text.utf8.count <= 65536 else { return nil }
        var palette = ColorPalette(name: "Pasted colours", colors: [])
        var seen = Set<String>()
        let separators = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",;|"))
        for token in text.components(separatedBy: separators) {
            var digits = token[...]
            if digits.first == "#" { digits = digits.dropFirst() }
            guard digits.count == 6, digits.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { continue }
            let hex = "#" + digits.uppercased()
            if seen.insert(hex).inserted { palette.colors.append(hex) }
            if palette.colors.count > 4096 { return nil }
        }
        return palette.colors.isEmpty ? nil : palette
    }

    func label(at index: Int) -> String {
        guard let labels, labels.indices.contains(index) else { return "" }
        return labels[index]
    }

    mutating func nameSwatch(at index: Int, _ name: String) {
        guard colors.indices.contains(index) else { return }
        var values = colors.indices.map { label(at: $0) }
        values[index] = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(64))
        labels = values.allSatisfy(\.isEmpty) ? nil : values
    }
}

struct PaletteSwatchTarget: Identifiable {
    let id: UUID
    let index: Int
    let hex: String
    let label: String
    let paint: UIColor
}

struct CompareSwatchView: View {
    let original: Color
    let candidate: Color
    let profile: RGBProfile
    let apply: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 16) {
            Text("Compare colours").font(.headline)
            HStack(spacing: 0) {
                sample("Current", original)
                sample("Selected", candidate)
            }
            HStack {
                Button("Cancel") { dismiss() }
                Spacer()
                Button("Apply") { apply(); dismiss() }.buttonStyle(.borderedProminent)
            }
        }
        .padding()
        .presentationDetents([.medium, .large])
    }

    private func sample(_ name: String, _ paint: Color) -> some View {
        VStack {
            Text(name)
            Rectangle().fill(paint).frame(maxWidth: .infinity, maxHeight: 150)
            Text(profile.hex(UIColor(paint))).font(.body.monospaced())
        }
    }
}

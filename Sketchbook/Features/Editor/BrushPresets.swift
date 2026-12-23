import SwiftUI
import UniformTypeIdentifiers

struct BrushPreset: Codable, Identifiable {
    let version: Int
    let id: UUID
    let name: String
    let brushID: String
    let settings: BrushSettings

    init(name: String, brush: BrushType, settings: BrushSettings) {
        version = 1
        id = UUID()
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        brushID = brush.id
        self.settings = settings
    }

    static let maxBytes = 65536

    enum Problem: LocalizedError {
        case invalid, duplicate
        var errorDescription: String? {
            switch self {
            case .invalid: return "Choose a LahLah Sketch brush preset JSON file with a supported brush and settings."
            case .duplicate: return "This brush already has a preset with that name."
            }
        }
    }

    static func decode(_ data: Data) throws -> BrushPreset {
        guard data.count <= maxBytes,
              let item = try? JSONDecoder().decode(Self.self, from: data),
              item.version == 1, let brush = BrushType(rawValue: item.brushID) else { throw Problem.invalid }
        let s = item.settings
        if let values = s.studio {
            guard values.allSatisfy({ StudioControl(rawValue: $0.key) != nil && (0...1).contains($0.value) })
            else { throw Problem.invalid }
        }
        let unit = [s.sizeMin, s.sizeMax, s.smoothing, s.taper, s.jitter, s.pressureSize ?? 0, s.pressureOpacity ?? 0,
                    s.cloudDensity ?? 0, s.cloudSoftness ?? 0]
        guard unit.allSatisfy({ (0...1).contains($0) }), (0.05...1).contains(s.opacity),
              (0.3...3).contains(s.spacing), (0...3).contains(s.scatter),
              (-1...1).contains(s.speedSize ?? 0), (0...1).contains(s.grainAmount ?? 0.5),
              (0.1...1.5).contains(s.tipWidth ?? 0.5), (-1...1).contains(s.tipOffset ?? 0.5) else { throw Problem.invalid }
        // Always allocate a local identifier, even when sharing between devices.
        let preset = Self(name: item.name, brush: brush, settings: s)
        guard (1...64).contains(preset.name.count),
              preset.name.rangeOfCharacter(from: .controlCharacters) == nil else { throw Problem.invalid }
        return preset
    }
}

private struct PresetFile: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    let data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let bytes = configuration.file.regularFileContents else { throw BrushPreset.Problem.invalid }
        data = bytes
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct BrushPresets: View {
    let brush: BrushType
    @Binding var settings: BrushSettings
    @AppStorage("brushPresets.v1") private var stored = Data()
    @State private var name = ""
    @State private var importing = false
    @State private var exporting = false
    @State private var file: PresetFile?
    @State private var pendingDelete: BrushPreset?
    @State private var message: String?

    private var items: [BrushPreset] {
        (try? JSONDecoder().decode([BrushPreset].self, from: stored)) ?? []
    }

    var body: some View {
        Section {
            TextField("Preset name", text: $name)
            Button("Save current settings as preset") {
                do {
                    let preset = BrushPreset(name: name, brush: brush, settings: settings)
                    try add(BrushPreset.decode(JSONEncoder().encode(preset)))
                    name = ""
                } catch { message = error.localizedDescription }
            }
            .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || name.count > 64)
            ForEach(items.filter { $0.brushID == brush.id }) { item in
                Menu {
                    Button("Apply") { settings = item.settings }
                    Button("Export JSON…") {
                        do {
                            file = PresetFile(data: try JSONEncoder().encode(item))
                            exporting = true
                        } catch { message = error.localizedDescription }
                    }
                    Button("Delete…", role: .destructive) { pendingDelete = item }
                } label: {
                    HStack {
                        Text(item.name)
                        Spacer()
                        if settings == item.settings { Image(systemName: "checkmark") }
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            Button("Import brush preset…") { importing = true }
                .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                    do {
                        let url = try result.get()
                        let access = url.startAccessingSecurityScopedResource()
                        defer { if access { url.stopAccessingSecurityScopedResource() } }
                        let handle = try FileHandle(forReadingFrom: url)
                        defer { try? handle.close() }
                        let data = try handle.read(upToCount: BrushPreset.maxBytes + 1) ?? Data()
                        let preset = try BrushPreset.decode(data)
                        try add(preset)
                        let title = BrushType(rawValue: preset.brushID)?.title ?? preset.brushID
                        message = "Saved \(preset.name) under \(title) → Brush Settings → My presets. Choose Apply to use it."
                    } catch { message = error.localizedDescription }
                }
                .fileExporter(isPresented: $exporting, document: file, contentType: .json,
                              defaultFilename: "LahLah Sketch Brush") { result in
                    if case .failure(let error) = result { message = error.localizedDescription }
                }
                .alert("Brush presets", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                    Button("OK") { message = nil }
                } message: { Text(message ?? "") }
                .alert("Delete preset?", isPresented: Binding(get: { pendingDelete != nil },
                       set: { if !$0 { pendingDelete = nil } }), presenting: pendingDelete) { item in
                    Button("Delete", role: .destructive) {
                        do { stored = try JSONEncoder().encode(items.filter { $0.id != item.id }) }
                        catch { message = error.localizedDescription }
                    }
                    Button("Cancel", role: .cancel) {}
                } message: { item in Text("Remove \(item.name) from My presets?") }
        } header: { Text("My presets") } footer: {
            Text("Presets save settings for a built-in brush. Applying a preset replaces that brush’s current settings.")
        }
    }

    private func add(_ item: BrushPreset) throws {
        guard !items.contains(where: { $0.brushID == item.brushID && $0.name.caseInsensitiveCompare(item.name) == .orderedSame })
        else { throw BrushPreset.Problem.duplicate }
        stored = try JSONEncoder().encode(items + [item])
    }
}

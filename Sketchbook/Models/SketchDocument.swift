import Foundation
import PencilKit
import UIKit

/// A single page within a sketchbook. Each page owns its own layer stack.
struct Page: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var layers: [Layer] = [Layer(name: "Layer 1")]
    var activeLayerIndex: Int = 0
    /// Layer groups (1.12, see `LayerGroup`); nil in older documents.
    var groups: [LayerGroup]?
}

/// The persisted sketch document — a sketchbook of one or more pages. Stored as
/// JSON (`.sketch`) in the iCloud Documents container (with a local fallback).
struct SketchDocument: Identifiable, Codable, Equatable {
    var id: UUID
    var title: String
    var createdAt: Date
    var modifiedAt: Date
    var template: TemplateKind
    var colourProfile: RGBProfile = .sRGB
    var canvasWidth: Double
    var canvasHeight: Double
    var backgroundHex: String
    /// All pages in the sketchbook (always ≥ 1).
    var pages: [Page]
    /// Index of the currently visible page.
    var currentPageIndex: Int
    /// PNG thumbnail for the gallery grid.
    var thumbnailData: Data?
    /// Starred / favorite sketch.
    var isFavorite: Bool = false
    /// Print resolution: exports carry it, so the image prints at the size
    /// it was made for (1.11; older sketches are 300).
    var dpi: Double = 300
    /// The most layers a page may have (1.11, Custom Size). nil = the most this
    /// device can hold at the canvas size.
    var maxLayers: Int?
    /// The step-by-step tutorial this sketch follows (1.11), nil = none.
    var tutorial: TutorialProgress?

    var canvasSize: CGSize { CGSize(width: canvasWidth, height: canvasHeight) }

    /// The layer cap for each page: the chosen maximum, never more than this
    /// device can hold at the canvas size.
    var layerLimit: Int {
        let device = CanvasLimits.maxLayers(for: canvasSize)
        return min(maxLayers ?? device, device)
    }

    var thumbnail: UIImage? {
        guard let thumbnailData else { return nil }
        return UIImage(data: thumbnailData)
    }

    /// Layers of the current page. Proxied so existing per-layer code is unchanged.
    var layers: [Layer] {
        get { pages.indices.contains(currentPageIndex) ? pages[currentPageIndex].layers : [] }
        set {
            guard pages.indices.contains(currentPageIndex) else { return }
            pages[currentPageIndex].layers = newValue
        }
    }

    /// Active (editable) layer index within the current page.
    var activeLayerIndex: Int {
        get { pages.indices.contains(currentPageIndex) ? pages[currentPageIndex].activeLayerIndex : 0 }
        set {
            guard pages.indices.contains(currentPageIndex) else { return }
            pages[currentPageIndex].activeLayerIndex = newValue
        }
    }

    static let defaultSize = CGSize(width: 2048, height: 1536) // landscape iPad-ish canvas

    init(id: UUID = UUID(),
         title: String = "Untitled",
         template: TemplateKind = .blank,
         size: CGSize = SketchDocument.defaultSize,
         backgroundHex: String = "#FFFFFF",
         dpi: Double = 300,
         maxLayers: Int? = nil,
         createdAt: Date = Date(),
         modifiedAt: Date = Date()) {
        self.id = id
        self.title = title
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt
        self.template = template
        self.canvasWidth = size.width
        self.canvasHeight = size.height
        self.backgroundHex = backgroundHex
        self.dpi = dpi
        self.maxLayers = maxLayers
        self.pages = [Page()]
        self.currentPageIndex = 0
        self.thumbnailData = nil
    }

    var fileName: String { "\(id.uuidString).sketch" }

    // MARK: Codable (with migration from the old single-page format)

    enum CodingKeys: String, CodingKey {
        case colourProfile, id, title, createdAt, modifiedAt, template, canvasWidth, canvasHeight
        case backgroundHex, pages, currentPageIndex, thumbnailData, isFavorite, dpi, maxLayers, tutorial
        case layers, activeLayerIndex   // legacy keys (decode only)
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        modifiedAt = try c.decode(Date.self, forKey: .modifiedAt)
        template = try c.decode(TemplateKind.self, forKey: .template)
        colourProfile = try c.decodeIfPresent(RGBProfile.self, forKey: .colourProfile) ?? .sRGB
        canvasWidth = try c.decode(Double.self, forKey: .canvasWidth)
        canvasHeight = try c.decode(Double.self, forKey: .canvasHeight)
        backgroundHex = try c.decode(String.self, forKey: .backgroundHex)
        thumbnailData = try c.decodeIfPresent(Data.self, forKey: .thumbnailData)
        isFavorite = try c.decodeIfPresent(Bool.self, forKey: .isFavorite) ?? false
        dpi = try c.decodeIfPresent(Double.self, forKey: .dpi) ?? 300
        maxLayers = try c.decodeIfPresent(Int.self, forKey: .maxLayers)
        tutorial = try c.decodeIfPresent(TutorialProgress.self, forKey: .tutorial)

        if let decodedPages = try c.decodeIfPresent([Page].self, forKey: .pages), !decodedPages.isEmpty {
            pages = decodedPages
            currentPageIndex = try c.decodeIfPresent(Int.self, forKey: .currentPageIndex) ?? 0
        } else {
            // Migrate a document saved before multi-page support.
            let legacyLayers = try c.decodeIfPresent([Layer].self, forKey: .layers) ?? [Layer(name: "Layer 1")]
            let legacyActive = try c.decodeIfPresent(Int.self, forKey: .activeLayerIndex) ?? 0
            pages = [Page(layers: legacyLayers, activeLayerIndex: legacyActive)]
            currentPageIndex = 0
        }
        currentPageIndex = min(max(0, currentPageIndex), pages.count - 1)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(title, forKey: .title)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(modifiedAt, forKey: .modifiedAt)
        try c.encode(template, forKey: .template)
        try c.encode(colourProfile, forKey: .colourProfile)
        try c.encode(canvasWidth, forKey: .canvasWidth)
        try c.encode(canvasHeight, forKey: .canvasHeight)
        try c.encode(backgroundHex, forKey: .backgroundHex)
        try c.encode(pages, forKey: .pages)
        try c.encode(currentPageIndex, forKey: .currentPageIndex)
        try c.encodeIfPresent(thumbnailData, forKey: .thumbnailData)
        try c.encode(isFavorite, forKey: .isFavorite)
        try c.encode(dpi, forKey: .dpi)
        try c.encodeIfPresent(maxLayers, forKey: .maxLayers)
        try c.encodeIfPresent(tutorial, forKey: .tutorial)
    }
}

/// Paper (canvas background) colour choices offered when creating a sketch.
enum PaperColor: String, CaseIterable, Identifiable {
    case white
    case cream
    case gray
    case black

    var id: String { rawValue }

    var title: String { rawValue.capitalized }

    var hex: String {
        switch self {
        case .white: return "#FFFFFF"
        case .cream: return "#FBF6EC"
        case .gray: return "#3A3D42"
        case .black: return "#111418"
        }
    }
}

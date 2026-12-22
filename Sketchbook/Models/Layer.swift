import Foundation
import PencilKit
import UIKit

/// A single drawing layer. Each layer owns its own PencilKit drawing and can
/// optionally hold a raster image (used for imported reference photos and for
/// the flood-fill raster layer).
struct Layer: Identifiable, Codable, Equatable {
    var id: UUID
    var name: String
    var isVisible: Bool
    var isLocked: Bool
    var opacity: Double
    /// Serialized `PKDrawing` (`dataRepresentation()`); empty for image-only layers.
    var drawingData: Data
    /// Optional raster contents (PNG) — imported reference photo or fill bitmap.
    var imageData: Data?
    /// When true this is a non-printing tracing reference and is excluded from exports.
    var isReference: Bool
    /// Pre-1.12 group label; migrated into `groupID` (`Page.normalizeGroups`).
    var groupName: String?
    /// The innermost `LayerGroup` holding this layer (nil = top level, 1.11 build 27).
    var groupID: UUID?
    /// Legacy parent/child sublayers (main ee0aaa5, never released): read only so
    /// `Page.normalizeGroups()` can turn each parent and its sublayers into a group.
    var parentID: UUID?
    /// Vector shapes baked into this layer, kept so the fill tool can
    /// tap-to-fill them later. Optional so pre-1.4 documents still decode.
    var placedShapes: [PlacedShape]?
    /// Blend mode (nil = normal; optional so pre-1.7 documents still decode).
    var blendMode: LayerBlendMode?
    /// Clipping mask: show only where the nearest unclipped layer below has paint.
    var isClipped: Bool?
    /// Alpha Lock (1.8): painting only affects pixels that already exist on
    /// this layer. Strokes are clipped by baking on stroke end (see
    /// `EditorViewModel.bakeAlphaLocked`), which turns the layer raster.
    var isAlphaLocked: Bool?
    /// Fill Reference (1.8): the fill tool uses this layer's lines as its
    /// boundaries, whichever layer is being filled.
    var isFillReference: Bool?
    /// Text layer (1.8): the editable source of the layer's rendered image.
    var text: TextLayerInfo?
    /// When the raster contents last changed (Replay timeline). nil = start.
    var imageModifiedAt: Date?
    // Absent in older documents. Strokes and imageData remain the editable source.
    var effects: [SketchFilter]?
    var edits: LayerEdits?
    var hasEffects: Bool { effects?.isEmpty == false || edits?.active == true }

    func applyingEffects(to source: UIImage) -> UIImage {
        let filtered = (effects ?? []).reduce(source) { image, effect in
            autoreleasepool { FilterEngine.apply(effect, to: image) }
        }
        return edits?.rendered(filtered) ?? filtered
    }

    var blend: LayerBlendMode { blendMode ?? .normal }

    init(id: UUID = UUID(),
         name: String,
         isVisible: Bool = true,
         isLocked: Bool = false,
         opacity: Double = 1.0,
         drawing: PKDrawing = PKDrawing(),
         imageData: Data? = nil,
         isReference: Bool = false,
         groupName: String? = nil) {
        self.id = id
        self.name = name
        self.isVisible = isVisible
        self.isLocked = isLocked
        self.opacity = opacity
        self.drawingData = drawing.dataRepresentation()
        self.imageData = imageData
        self.isReference = isReference
        self.groupName = groupName
        self.placedShapes = nil
    }

    var drawing: PKDrawing {
        get { (try? PKDrawing(data: drawingData)) ?? PKDrawing() }
        set { drawingData = newValue.dataRepresentation() }
    }

    var image: UIImage? {
        guard let imageData else { return nil }
        return UIImage(data: imageData)
    }
}

/// Source of a text layer: re-rendered into the layer image on every edit.
struct TextLayerInfo: Codable, Equatable {
    var string: String
    var fontName: String
    var size: Double
    var colorHex: String
    var bold: Bool = false
    /// Centre of the text block in canvas coordinates.
    var centerX: Double
    var centerY: Double
    var rotation: Double? = nil
    var letterSpacing: Double?
    var lineSpacing: Double?
    var curveDegrees: Double?

    var center: CGPoint {
        get { CGPoint(x: centerX, y: centerY) }
        set { centerX = newValue.x; centerY = newValue.y }
    }
}

/// Layer blend modes (shown live in the editor and honoured on export/merge).
enum LayerBlendMode: String, Codable, CaseIterable, Identifiable {
    case normal, multiply, darken, colorBurn
    case screen, lighten, colorDodge, add
    case overlay, softLight, hardLight
    case difference, exclusion
    case hue, saturation, color, luminosity

    var id: String { rawValue }

    var title: String {
        switch self {
        case .normal: return "Normal"
        case .multiply: return "Multiply"
        case .darken: return "Darken"
        case .colorBurn: return "Colour Burn"
        case .screen: return "Screen"
        case .lighten: return "Lighten"
        case .colorDodge: return "Colour Dodge"
        case .add: return "Add"
        case .overlay: return "Overlay"
        case .softLight: return "Soft Light"
        case .hardLight: return "Hard Light"
        case .difference: return "Difference"
        case .exclusion: return "Exclusion"
        case .hue: return "Hue"
        case .saturation: return "Saturation"
        case .color: return "Colour"
        case .luminosity: return "Luminosity"
        }
    }

    /// One-letter badge for the layers list.
    var badge: String {
        switch self {
        case .normal: return "N"
        case .multiply: return "M"
        case .darken: return "D"
        case .colorBurn: return "CB"
        case .screen: return "S"
        case .lighten: return "L"
        case .colorDodge: return "CD"
        case .add: return "A"
        case .overlay: return "O"
        case .softLight: return "SL"
        case .hardLight: return "HL"
        case .difference: return "Di"
        case .exclusion: return "E"
        case .hue: return "H"
        case .saturation: return "Sa"
        case .color: return "C"
        case .luminosity: return "Lu"
        }
    }

    var cgBlendMode: CGBlendMode {
        switch self {
        case .normal: return .normal
        case .multiply: return .multiply
        case .darken: return .darken
        case .colorBurn: return .colorBurn
        case .screen: return .screen
        case .lighten: return .lighten
        case .colorDodge: return .colorDodge
        case .add: return .plusLighter
        case .overlay: return .overlay
        case .softLight: return .softLight
        case .hardLight: return .hardLight
        case .difference: return .difference
        case .exclusion: return .exclusion
        case .hue: return .hue
        case .saturation: return .saturation
        case .color: return .color
        case .luminosity: return .luminosity
        }
    }
}

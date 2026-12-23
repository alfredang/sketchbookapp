import UIKit
import Foundation
import CoreGraphics

/// Per-brush user settings (Brush Settings sheet). Saved per brush id in
/// UserDefaults; anything left at its default follows the brush's built-in
/// behaviour.
struct BrushSettings: Codable, Equatable {
    /// Size range as fractions (0…1) of the brush's own size range
    /// (`BrushType.nativeSizeRange`): the size slider maps onto `sizeMin…sizeMax`.
    var sizeMin: Double = 0
    var sizeMax: Double = 1
    /// Multiplied into the ink colour's alpha.
    var opacity: Double = 1
    /// Optional so settings saved before this option still decode.
    var useFullInkOpacity: Bool?
    /// Drawing only. Keep the original brush settings for switching back.
    var solidColour: Bool?
    /// Opt-in (default off): opaque pen ink drawn directly, never replaced on
    /// lift. Missing values, including older saved presets, are off.
    var solidColourEnabled: Bool {
        get { solidColour ?? false }
        set { solidColour = newValue ? true : nil }
    }
    /// Stroke Smoothing, 0…1 — applied to finished strokes.
    var smoothing: Double = 0.15
    /// Thin the start and end of each stroke, 0…1.
    var taper: Double = 0
    /// Particle brushes: distance between bursts (× the brush's own spacing).
    var spacing: Double = 1
    /// Particle brushes: scatter radius multiplier.
    var scatter: Double = 1
    /// Particle brushes: extra random size variation, 0…1.
    var jitter: Double = 0
    /// Apple Pencil Pressure → Size / Opacity and Dynamics Speed → Size.
    /// Optional so settings saved before 1.8 still decode; nil = the brush's
    /// built-in value.
    var pressureSize: Double?
    var pressureOpacity: Double?
    var speedSize: Double?

    // Optional for backward compatibility with existing saved brushes.
    enum Grain: String, Codable, CaseIterable { case fine, coarse }
    enum Tip: String, Codable, CaseIterable { case pen, pencil, crayon, marker, watercolor }
    var cloudDensity: Double?
    var cloudSoftness: Double?
    var studio: [String: Double]?
    var grain: Grain?
    var grainAmount: Double?
    var secondTip: Tip?
    var tipWidth: Double?
    var tipOffset: Double?

    var hasTexture: Bool { (grain != nil && (grainAmount ?? 0.5) > 0) || secondTip != nil }

    func effects(for brush: BrushType) -> [StrokeEffect] {
        var result = brush.effects
        if case let .naturalCloud(density, softness)? = result.first {
            result[0] = .naturalCloud(density: cloudDensity ?? density, softness: cloudSoftness ?? softness)
        }
        if self[.metallic] > 0 {
            let gloss = UIColor.white.withAlphaComponent(self[.metallic] * (1 - self[.roughness] * 0.85))
            result.append(.outline(inner: gloss))
        }
        if hasTexture && !brush.isStamp { result.append(.texture(self)) }
        return result
    }

    /// Built-in defaults for a brush, from its dynamics: StreamLine and taper
    /// differ per brush (inking/calligraphy smoothed more, sketching less).
    static func defaults(for brush: BrushType) -> BrushSettings {
        var s = BrushSettings()
        let d = brush.dynamics
        s.smoothing = brush.isStamp ? 0 : d.streamline
        s.taper = brush.isStamp ? 0 : d.taper
        s.pressureSize = Double(d.pressureSize)
        s.pressureOpacity = Double(d.pressureOpacity)
        s.speedSize = Double(d.speedSize)
        return s
    }

    /// The brush's dynamics with these settings' overrides applied.
    func dynamics(for brush: BrushType) -> BrushDynamics {
        var d = brush.dynamics
        if let pressureSize { d.pressureSize = CGFloat(pressureSize) }
        if let pressureOpacity { d.pressureOpacity = CGFloat(pressureOpacity) }
        if let speedSize { d.speedSize = CGFloat(speedSize) }
        if self[.speedOpacity] > 0 { d.speedOpacity = self[.speedOpacity] }
        if self[.sizeJitter] > 0 { d.sizeJitter = self[.sizeJitter] }
        if self[.opacityJitter] > 0 { d.opacityJitter = self[.opacityJitter] }
        return d
    }
}

/// Load / save / reset Brush Settings (UserDefaults, one JSON blob per id).
enum BrushSettingsStore {
    private static let key = "brushSettings.v1"
    private static var cache: [String: BrushSettings]?

    private static func all() -> [String: BrushSettings] {
        if let cache { return cache }
        var loaded: [String: BrushSettings] = [:]
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([String: BrushSettings].self, from: data) {
            loaded = decoded
        }
        cache = loaded
        return loaded
    }

    private static func persist(_ dict: [String: BrushSettings]) {
        cache = dict
        if let data = try? JSONEncoder().encode(dict) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    static func settings(for brush: BrushType) -> BrushSettings {
        all()[brush.rawValue] ?? BrushSettings.defaults(for: brush)
    }

    static func isCustomised(_ brush: BrushType) -> Bool { all()[brush.rawValue] != nil }

    static func save(_ settings: BrushSettings, for brush: BrushType) {
        var dict = all()
        dict[brush.rawValue] = settings == BrushSettings.defaults(for: brush) ? nil : settings
        persist(dict)
    }

    static func reset(_ brush: BrushType) {
        var dict = all()
        dict[brush.rawValue] = nil
        persist(dict)
    }
}

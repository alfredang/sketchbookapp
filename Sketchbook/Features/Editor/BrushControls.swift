import SwiftUI

/// The UI expresses position in a tool's range. Keep native units for drawing and storage.
enum BrushSizeScale {
    static func percent(_ size: CGFloat, in range: ClosedRange<CGFloat>) -> Double {
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return 1 }
        return min(100, max(1, 1 + 99 * Double((size - range.lowerBound) / span)))
    }

    static func size(_ percent: Double, in range: ClosedRange<CGFloat>) -> CGFloat {
        let fraction = CGFloat((min(100, max(1, percent)) - 1) / 99)
        return range.lowerBound + fraction * (range.upperBound - range.lowerBound)
    }
}

extension EditorViewModel {
    private var toolSizeRange: ClosedRange<CGFloat> {
        switch toolMode {
        case .erase: return 4...120
        case .smudge: return SmudgeSettings.sizeRange
        default: return BrushType.sizeRange
        }
    }

    var toolSizePercent: Double {
        get {
            let size = toolMode == .smudge ? smudgeSettings.size : toolMode == .erase ? eraseWidth : width
            return BrushSizeScale.percent(size, in: toolSizeRange).rounded()
        }
        set {
            let size = BrushSizeScale.size(newValue.rounded(), in: toolSizeRange)
            switch toolMode {
            case .smudge: smudgeSettings.size = size
            case .erase: eraseWidth = size
            default: width = size
            }
        }
    }

    var toolDiameter: CGFloat {
        if toolMode == .smudge { return smudgeSettings.size }
        if toolMode == .erase && !isBrushErasing { return eraseWidth }
        return brushDiameter
    }

    func screenDiameter(zoom: CGFloat) -> CGFloat {
        isStampActive ? toolDiameter : toolDiameter * zoom
    }
}

struct BrushCursor: ViewModifier {
    let enabled: Bool
    let diameter: CGFloat
    @State private var point: CGPoint?

    func body(content: Content) -> some View {
        content
            .onContinuousHover { phase in
                if enabled, case .active(let location) = phase { point = location }
                else { point = nil }
            }
            .onChange(of: enabled) { _, _ in point = nil }
            .overlay {
                if enabled, let point {
                    Circle().stroke(.black.opacity(0.8), lineWidth: 3)
                        .overlay(Circle().stroke(.white, lineWidth: 1))
                        .frame(width: max(2, diameter), height: max(2, diameter))
                        .position(point)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
    }
}

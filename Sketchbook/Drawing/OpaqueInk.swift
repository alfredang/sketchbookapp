import PencilKit
import UIKit

/// What you draw is what you get (1.12).
///
/// PencilKit's marker and watercolor inks MULTIPLY with the paint beneath
/// once a stroke is finished (a marker stroke also renders at ~62% alpha), so
/// a lavender stroke over cream turned mauve-pink the moment the Pencil
/// lifted. Every paint, airbrush, marker and water brush is built on them.
///
/// Those brushes now paint with PencilKit's opaque pen ink instead, at the
/// width the old ink drew. PencilKit draws the stroke live with Apple Pencil
/// pressure and keeps it exactly as drawn: nothing is replaced on lift, so
/// the canvas never re-renders (no jump). Only sizes past the pen's width cap
/// go through the app's live renderer (`BrushType.broadScale`).
enum OpaqueInk {

    /// Inks replaced by pen ink in every brush tool.
    static func replaces(_ ink: PKInkingTool.InkType) -> Bool { ink == .marker || ink == .watercolor }

    /// PencilKit's widest pen tool.
    static var penCap: CGFloat { PKInkingTool.InkType.pen.validWidthRange.upperBound }

    /// The pen tool width that draws as wide as `ink` at tool width `width`
    /// (marker draws at ~2/3 of its width, `LiveStrokeBuilder.baseWidth`),
    /// before the cap.
    static func penWidth(for ink: PKInkingTool.InkType, toolWidth width: CGFloat) -> CGFloat {
        LiveStrokeBuilder.baseWidth(ink: ink, toolWidth: width)
    }
}

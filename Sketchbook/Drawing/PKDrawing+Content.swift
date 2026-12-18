import PencilKit

extension PKDrawing {
    /// A copy with the same strokes and a NEW identity.
    ///
    /// A `PKDrawing` keeps a hidden identity and edit history. Handing a
    /// `PKCanvasView` an OLDER value of the drawing it already shows (an undo
    /// snapshot) only hides the newer strokes: PencilKit merges the two
    /// versions and the removed strokes come back with the next stroke drawn.
    /// A rebuilt drawing shares no history with the canvas, so it replaces it.
    var detached: PKDrawing { PKDrawing(strokes: strokes) }

    /// Same visible content, stroke by stroke. `==` is false for a rebuilt
    /// (`detached`) drawing even when nothing changed, so anything deciding
    /// "did the drawing change?" (undo snapshots) must use this.
    func hasSameContent(as other: PKDrawing) -> Bool {
        if self == other { return true }
        let a = strokes, b = other.strokes
        guard a.count == b.count else { return false }
        for (s, t) in zip(a, b) where !s.hasSameContent(as: t) { return false }
        return true
    }
}

extension PKStroke {
    func hasSameContent(as other: PKStroke) -> Bool {
        guard path.count == other.path.count,
              path.creationDate == other.path.creationDate,
              transform == other.transform,
              ink.inkType == other.ink.inkType,
              ink.color == other.ink.color,
              mask?.cgPath == other.mask?.cgPath else { return false }
        for (p, q) in zip(path, other.path)
        where p.location != q.location || p.size != q.size || p.opacity != q.opacity
            || p.timeOffset != q.timeOffset || p.force != q.force {
            return false
        }
        return true
    }
}

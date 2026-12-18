import Foundation

extension Array where Element == Layer {
    /// Keep each child's own visibility flag intact when a parent is hidden.
    var renderedLayers: [Layer] {
        guard contains(where: { $0.parentID != nil }) else { return self }
        var hidden = Set<UUID>()
        return map { original in
            var layer = original
            if let parent = layer.parentID, hidden.contains(parent) { layer.isVisible = false }
            if !layer.isVisible { hidden.insert(layer.id) }
            return layer
        }
    }

    func subtree(at index: Int) -> Range<Int> {
        guard indices.contains(index) else { return count..<count }
        var family: Set<UUID> = [self[index].id]
        var end = index + 1
        while end < count, let parent = self[end].parentID, family.contains(parent) {
            family.insert(self[end].id)
            end += 1
        }
        return index..<end
    }

    func depth(at index: Int) -> Int {
        guard indices.contains(index) else { return 0 }
        var depth = 0
        var i = index
        while let parent = self[i].parentID, let p = self[..<i].lastIndex(where: { $0.id == parent }) {
            depth += 1
            i = p
        }
        return depth
    }

    /// A delete or merge removes just the chosen layer, never its descendants.
    mutating func removePromotingChildren(at index: Int) {
        let removed = remove(at: index)
        for i in indices where self[i].parentID == removed.id {
            self[i].parentID = removed.parentID
        }
    }
}

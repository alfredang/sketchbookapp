import Foundation
import UIKit

/// One row of the Layers panel tree (1.12).
enum LayerTreeRow: Identifiable, Equatable {
    case group(LayerGroup, depth: Int, count: Int)
    case layer(index: Int, id: UUID, depth: Int)

    var id: String {
        switch self {
        case .group(let g, _, _): return "group:" + g.id.uuidString
        case .layer(_, let id, _): return "layer:" + id.uuidString
        }
    }

    var depth: Int {
        switch self {
        case .group(_, let d, _), .layer(_, _, let d): return d
        }
    }
}

/// Where a dragged row lands relative to the row under the finger.
enum LayerDropZone: Equatable {
    /// Before the target in the list (the list shows the bottom layer first).
    case above
    /// After the target in the list.
    case below
    /// Onto the target: onto a layer groups the two; onto a group puts the
    /// dragged item inside it.
    case onto
}

private enum LayerAnchor { case before(UUID), after(UUID) }

/// Layer groups (1.12): hierarchical layers, grouped by drag and drop.
extension EditorViewModel {

    // MARK: Tree

    func layerRows(matching query: String) -> [LayerTreeRow] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return layerTreeRows }
        return document.layers.enumerated().compactMap { index, layer in
            guard layer.name.localizedStandardContains(term) else { return nil }
            return .layer(index: index, id: layer.id, depth: 0)
        }
    }

    /// The Layers panel rows: groups and layers in stacking order (index 0,
    /// the bottom layer, first), indented by depth; collapsed groups hide
    /// their contents.
    var layerTreeRows: [LayerTreeRow] {
        let page = document.pages[document.currentPageIndex]
        var rows: [LayerTreeRow] = []
        var open: [UUID] = []
        for (i, layer) in page.layers.enumerated() {
            let chain = page.groupChain(layer.groupID)
            let ids = chain.map(\.id)
            var k = 0
            while k < min(open.count, ids.count), open[k] == ids[k] { k += 1 }
            for j in k..<chain.count where !chain[0..<j].contains(where: \.isCollapsed) {
                rows.append(.group(chain[j], depth: j, count: page.layerIndices(inGroup: chain[j].id).count))
            }
            open = ids
            if !chain.contains(where: \.isCollapsed) {
                rows.append(.layer(index: i, id: layer.id, depth: chain.count))
            }
        }
        return rows
    }

    /// Group order, keep each group's layers together, drop empty groups.
    func normalizeLayerGroups() {
        guard document.pages.indices.contains(document.currentPageIndex) else { return }
        document.pages[document.currentPageIndex].normalizeGroups()
    }

    private var page: Page { document.pages[document.currentPageIndex] }

    func layerGroup(_ id: UUID) -> LayerGroup? { page.group(id) }

    private func updateGroup(_ id: UUID, _ change: (inout LayerGroup) -> Void) {
        var groups = document.layerGroups
        guard let i = groups.firstIndex(where: { $0.id == id }) else { return }
        change(&groups[i])
        document.layerGroups = groups
    }

    private func nextGroupName() -> String {
        let names = Set(document.layerGroups.map(\.name))
        var n = document.layerGroups.count + 1
        while names.contains("Group \(n)") { n += 1 }
        return "Group \(n)"
    }

    // MARK: Group settings

    func toggleGroupVisibility(_ id: UUID) {
        snapshot()
        updateGroup(id) { $0.isVisible.toggle() }
        invalidateLayerImage(nil)
        Haptics.select()
    }

    /// Folding is a view choice: no undo step.
    func toggleGroupCollapsed(_ id: UUID) {
        updateGroup(id) { $0.isCollapsed.toggle() }
    }

    func renameGroup(_ id: UUID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        snapshot()
        updateGroup(id) { $0.name = trimmed }
    }

    func setGroupOpacity(_ id: UUID, _ value: Double, snapshotFirst: Bool = false) {
        if snapshotFirst { snapshot() }
        updateGroup(id) { $0.opacity = min(max(value, 0), 1) }
    }

    // MARK: Making and dissolving groups

    /// Put one layer in a new group of its own (inside the layer's current
    /// group, so groups nest).
    func newGroup(containingLayer index: Int) {
        guard document.layers.indices.contains(index) else { return }
        commitSelection()
        snapshot()
        let group = LayerGroup(name: nextGroupName(), parentID: document.layers[index].groupID)
        document.layerGroups.append(group)
        document.layers[index].groupID = group.id
        normalizeLayerGroups()
        Haptics.select()
    }

    /// A new empty layer at the top of a group, selected.
    func addLayer(inGroup id: UUID) {
        guard ensureLayerRoom(), layerGroup(id) != nil else { return }
        commitSelection()
        snapshot()
        var layer = Layer(name: "Layer \(document.layers.count + 1)")
        layer.groupID = id
        let at = (page.layerIndices(inGroup: id).last ?? document.layers.count - 1) + 1
        document.layers.insert(layer, at: at)
        document.activeLayerIndex = at
        updateGroup(id) { $0.isCollapsed = false }
        normalizeLayerGroups()
    }

    /// Dissolve a group: its layers and sub-groups move up one level.
    func ungroup(_ id: UUID) {
        guard let group = layerGroup(id) else { return }
        snapshot()
        for i in document.layers.indices where document.layers[i].groupID == id {
            document.layers[i].groupID = group.parentID
        }
        var groups = document.layerGroups
        for i in groups.indices where groups[i].parentID == id { groups[i].parentID = group.parentID }
        groups.removeAll { $0.id == id }
        document.layerGroups = groups
        normalizeLayerGroups()
        invalidateLayerImage(nil)
        Haptics.select()
    }

    /// Take a nested group out to the top level, above everything.
    func moveGroupToTopLevel(_ id: UUID) {
        guard let last = document.layers.last, layerGroup(id)?.parentID != nil else { return }
        if page.group(last.groupID, isInside: id) {
            commitSelection()
            snapshot()
            updateGroup(id) { $0.parentID = nil }
            normalizeLayerGroups()
            return
        }
        dropLayerRow("group:" + id.uuidString, on: "layer:" + last.id.uuidString, zone: .below)
        // `below` the top layer joins that layer's group; lift it out.
        if layerGroup(id)?.parentID != nil {
            updateGroup(id) { $0.parentID = nil }
            normalizeLayerGroups()
        }
    }

    /// Delete a group and every layer in it (a page keeps at least one layer).
    func deleteGroup(_ id: UUID) {
        let inside = Set(page.layerIndices(inGroup: id).map { document.layers[$0].id })
        guard !inside.isEmpty, inside.count < document.layers.count else { return }
        commitSelection()
        snapshot()
        let activeID = document.layers.indices.contains(activeIndex) ? document.layers[activeIndex].id : nil
        document.layers.removeAll { inside.contains($0.id) }
        if let activeID, let i = document.layers.firstIndex(where: { $0.id == activeID }) {
            document.activeLayerIndex = i
        } else {
            document.activeLayerIndex = min(max(activeIndex, 0), document.layers.count - 1)
        }
        normalizeLayerGroups()
        invalidateLayerImage(nil)
        layerThumbCache.removeAll()
    }

    /// Move a layer into a group (top of it), or to the top level (nil).
    func moveLayer(_ layerID: UUID, toGroup groupID: UUID?) {
        guard let from = document.layers.firstIndex(where: { $0.id == layerID }) else { return }
        commitSelection()
        snapshot()
        var layer = document.layers.remove(at: from)
        layer.groupID = groupID
        let at: Int
        if let groupID, let last = page.layerIndices(inGroup: groupID).last {
            at = last + 1
        } else {
            at = groupID == nil ? document.layers.count : 0
        }
        insert(layer, at: at)
    }

    // MARK: Drag and drop

    /// Drop the row `dragged` (`LayerTreeRow.id`) on the row `target` in
    /// `zone`. One undo step. Returns false when the drop does nothing
    /// (onto itself, or a group into its own contents).
    @discardableResult
    func dropLayerRow(_ dragged: String, on target: String, zone: LayerDropZone) -> Bool {
        guard dragged != target, let item = Item(dragged), let dest = Item(target) else { return false }
        let page = self.page

        // Where the item goes: its new group, and the layer it sits next to.
        var parent: UUID?
        var anchor: LayerAnchor

        switch (dest, zone) {
        case (.layer(let tid), .onto):
            if case .group(let gid) = item, isGroup(gid, containingLayer: tid) { return false }
            // Onto a layer: the two become a new group where the target is.
            guard let t = page.layers.first(where: { $0.id == tid }) else { return false }
            commitSelection()
            snapshot()
            let group = LayerGroup(name: nextGroupName(), parentID: t.groupID)
            document.layerGroups.append(group)
            if let i = document.layers.firstIndex(where: { $0.id == tid }) { document.layers[i].groupID = group.id }
            place(item, parent: group.id, anchor: .after(tid))
            return true
        case (.layer(let tid), _):
            guard let t = page.layers.first(where: { $0.id == tid }) else { return false }
            if case .group(let gid) = item, page.group(t.groupID, isInside: gid) { return false }
            parent = t.groupID
            anchor = zone == .above ? .before(tid) : .after(tid)
        case (.group(let gid), .onto):
            if case .group(let own) = item, page.group(gid, isInside: own) { return false }
            guard let last = page.layerIndices(inGroup: gid).last else { return false }
            parent = gid
            anchor = .after(page.layers[last].id)
        case (.group(let gid), _):
            guard let g = page.group(gid) else { return false }
            if case .group(let own) = item, page.group(gid, isInside: own) { return false }
            let members = page.layerIndices(inGroup: gid)
            guard let first = members.first, let last = members.last else { return false }
            if zone == .above {
                parent = g.parentID
                anchor = .before(page.layers[first].id)
            } else if g.isCollapsed {
                parent = g.parentID
                anchor = .after(page.layers[last].id)
            } else {
                // Just below an open group's header: first inside it.
                parent = gid
                anchor = .before(page.layers[first].id)
            }
        }
        commitSelection()
        snapshot()
        place(item, parent: parent, anchor: anchor)
        return true
    }

    private func place(_ item: Item, parent: UUID?, anchor: LayerAnchor) {
        do {
            let activeID = document.layers.indices.contains(activeIndex) ? document.layers[activeIndex].id : nil
            // Take the moving layers out, in order.
            let moving: Set<UUID>
            switch item {
            case .layer(let id):
                moving = [id]
                if let i = document.layers.firstIndex(where: { $0.id == id }) { document.layers[i].groupID = parent }
            case .group(let id):
                moving = Set(self.page.layerIndices(inGroup: id).map { document.layers[$0].id })
                updateGroup(id) { $0.parentID = parent }
            }
            let block = document.layers.filter { moving.contains($0.id) }
            var rest = document.layers.filter { !moving.contains($0.id) }
            var at: Int
            switch anchor {
            case .before(let id): at = rest.firstIndex(where: { $0.id == id }) ?? 0
            case .after(let id): at = (rest.firstIndex(where: { $0.id == id }) ?? rest.count - 1) + 1
            }
            at = min(max(at, 0), rest.count)
            rest.insert(contentsOf: block, at: at)
            document.layers = rest
            if let activeID, let i = document.layers.firstIndex(where: { $0.id == activeID }) {
                document.activeLayerIndex = i
            }
            normalizeLayerGroups()
            invalidateLayerImage(nil)
            Haptics.select()
        }
    }

    fileprivate enum Item {
        case layer(UUID), group(UUID)
        init?(_ rowID: String) {
            let parts = rowID.split(separator: ":", maxSplits: 1).map(String.init)
            guard parts.count == 2, let id = UUID(uuidString: parts[1]) else { return nil }
            switch parts[0] {
            case "layer": self = .layer(id)
            case "group": self = .group(id)
            default: return nil
            }
        }
    }

    private func isGroup(_ gid: UUID, containingLayer lid: UUID) -> Bool {
        guard let l = page.layers.first(where: { $0.id == lid }) else { return false }
        return page.group(l.groupID, isInside: gid)
    }

    private func insert(_ layer: Layer, at index: Int) {
        let at = min(max(index, 0), document.layers.count)
        let activeID = document.layers.indices.contains(activeIndex) ? document.layers[activeIndex].id : nil
        document.layers.insert(layer, at: at)
        if let activeID, let i = document.layers.firstIndex(where: { $0.id == activeID }) {
            document.activeLayerIndex = i
        }
        normalizeLayerGroups()
        invalidateLayerImage(nil)
        Haptics.select()
    }
}

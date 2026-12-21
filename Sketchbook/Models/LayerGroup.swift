import Foundation

/// A layer group (1.12): a folder in the Layers panel that holds layers and
/// other groups, nested to any depth. Hiding a group hides everything in it;
/// its opacity multiplies into every layer inside.
///
/// The page keeps ONE flat layer array (index 0 = bottom), which all drawing,
/// undo and export code uses. Membership lives on the layer (`Layer.groupID`,
/// the innermost group) and nesting on the group (`parentID`). Every group's
/// layers sit next to each other in the array (`Page.normalizeGroups()`), so
/// the panel draws the tree by walking the array once.
struct LayerGroup: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String
    /// The group this one sits in (nil = top level).
    var parentID: UUID?
    var isVisible: Bool = true
    /// Folded in the Layers panel (its contents hidden from the list only).
    var isCollapsed: Bool = false
    var opacity: Double = 1
}

extension Page {
    var layerGroups: [LayerGroup] {
        get { groups ?? [] }
        set { groups = newValue.isEmpty ? nil : newValue }
    }

    func group(_ id: UUID?) -> LayerGroup? {
        guard let id else { return nil }
        return groups?.first { $0.id == id }
    }

    /// The groups containing `groupID`, outermost first, `groupID` last.
    /// Stops at a missing group or a cycle.
    func groupChain(_ groupID: UUID?) -> [LayerGroup] {
        var chain: [LayerGroup] = []
        var seen = Set<UUID>()
        var next = groupID
        while let id = next, !seen.contains(id), let g = group(id) {
            seen.insert(id)
            chain.insert(g, at: 0)
            next = g.parentID
        }
        return chain
    }

    /// True when `id` is `ancestor` or sits (at any depth) inside it.
    func group(_ id: UUID?, isInside ancestor: UUID) -> Bool {
        groupChain(id).contains { $0.id == ancestor }
    }

    /// Layer indices inside a group, at any depth.
    func layerIndices(inGroup id: UUID) -> [Int] {
        layers.indices.filter { group(layers[$0].groupID, isInside: id) }
    }

    /// The layers as they render: each one's visibility and opacity with its
    /// enclosing groups' applied. Same order and indices as `layers`.
    var resolvedLayers: [Layer] {
        guard let groups, !groups.isEmpty else { return layers }
        return layers.map { layer in
            var l = layer
            for g in groupChain(layer.groupID) {
                l.isVisible = l.isVisible && g.isVisible
                l.opacity *= g.opacity
            }
            return l
        }
    }

    /// Keep each group's layers contiguous (a group sits where its first
    /// layer did), drop groups that no longer hold any layer, and fold
    /// legacy `groupName` labels into real groups.
    mutating func normalizeGroups() {
        migrateLegacyGroupNames()
        migrateLegacySublayers()
        var groups = layerGroups
        // Repair links to missing groups.
        let ids = Set(groups.map(\.id))
        for i in groups.indices where groups[i].parentID.map({ !ids.contains($0) }) ?? false {
            groups[i].parentID = nil
        }
        for i in layers.indices where layers[i].groupID.map({ !ids.contains($0) }) ?? false {
            layers[i].groupID = nil
        }
        self.groups = groups.isEmpty ? nil : groups

        // Rebuild the order as a tree, in first-appearance order, then flatten.
        indirect enum Node { case layer(Int); case group(UUID) }
        var children: [UUID?: [Node]] = [:]
        var placed = Set<UUID>()
        func attach(_ group: LayerGroup) {
            guard !placed.contains(group.id) else { return }
            placed.insert(group.id)
            children[group.parentID, default: []].append(.group(group.id))
        }
        for (i, layer) in layers.enumerated() {
            for g in groupChain(layer.groupID) { attach(g) }
            children[layer.groupID, default: []].append(.layer(i))
        }
        var order: [Int] = []
        func flatten(_ parent: UUID?) {
            for node in children[parent] ?? [] {
                switch node {
                case .layer(let i): order.append(i)
                case .group(let id): flatten(id)
                }
            }
        }
        flatten(nil)
        if order.count == layers.count, order != Array(layers.indices) {
            let activeID = layers.indices.contains(activeLayerIndex) ? layers[activeLayerIndex].id : nil
            layers = order.map { layers[$0] }
            if let activeID, let i = layers.firstIndex(where: { $0.id == activeID }) { activeLayerIndex = i }
        }
        // Empty groups go (a group exists through its layers).
        let used = Set(layers.flatMap { groupChain($0.groupID).map(\.id) })
        let kept = layerGroups.filter { used.contains($0.id) }
        self.groups = kept.isEmpty ? nil : kept
    }

    /// Sketches from the unreleased sublayer build (main ee0aaa5) linked a
    /// layer to a parent layer (`Layer.parentID`): each parent and its
    /// sublayers become a group named after the parent, nested as they were.
    private mutating func migrateLegacySublayers() {
        guard layers.contains(where: { $0.parentID != nil }) else { return }
        var groups = layerGroups
        let byID = Dictionary(layers.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let parents = Set(layers.compactMap(\.parentID)).filter { byID[$0] != nil }
        var groupFor: [UUID: UUID] = [:]   // parent layer → its group
        func group(forParent id: UUID) -> UUID? {
            if let g = groupFor[id] { return g }
            guard let parent = byID[id] else { return nil }
            let outer = parent.parentID.flatMap { parents.contains($0) ? group(forParent: $0) : nil }
                ?? parent.groupID
            let g = LayerGroup(name: parent.name, parentID: outer)
            groups.append(g)
            groupFor[id] = g.id
            return g.id
        }
        for i in layers.indices {
            let layer = layers[i]
            if parents.contains(layer.id) {
                layers[i].groupID = group(forParent: layer.id)
            } else if let p = layer.parentID, parents.contains(p) {
                layers[i].groupID = group(forParent: p)
            }
            layers[i].parentID = nil
        }
        self.groups = groups.isEmpty ? nil : groups
    }

    /// Pre-1.12 layers carried only a group label: make each label a group.
    private mutating func migrateLegacyGroupNames() {
        guard layers.contains(where: { $0.groupName != nil && $0.groupID == nil }) else { return }
        var groups = layerGroups
        for i in layers.indices {
            guard let name = layers[i].groupName, layers[i].groupID == nil else { continue }
            if let g = groups.first(where: { $0.name == name && $0.parentID == nil }) {
                layers[i].groupID = g.id
            } else {
                let g = LayerGroup(name: name)
                groups.append(g)
                layers[i].groupID = g.id
            }
            layers[i].groupName = nil
        }
        self.groups = groups.isEmpty ? nil : groups
    }
}

extension SketchDocument {
    /// The current page's layers as they render (group visibility / opacity
    /// applied). Same order and indices as `layers`.
    var resolvedLayers: [Layer] {
        pages.indices.contains(currentPageIndex) ? pages[currentPageIndex].resolvedLayers : layers
    }

    var layerGroups: [LayerGroup] {
        get { pages.indices.contains(currentPageIndex) ? pages[currentPageIndex].layerGroups : [] }
        set {
            guard pages.indices.contains(currentPageIndex) else { return }
            pages[currentPageIndex].layerGroups = newValue
        }
    }
}

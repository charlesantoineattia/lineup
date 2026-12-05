/// The fiches visited in this visit of Savoir, for the back and forward chevrons of the fiche
/// and ⌘[ / ⌘] (DESIGN §7.12.7). Visiting from the middle drops what was ahead, as a browser does.
public struct VisitTrail: Sendable, Hashable {
    public private(set) var items: [String] = []
    public private(set) var position = -1

    public init() {}

    public var current: String? { items.indices.contains(position) ? items[position] : nil }
    public var canGoBack: Bool { position > 0 }
    public var canGoForward: Bool { position < items.count - 1 }

    public mutating func visit(_ id: String) {
        guard current != id else { return }
        if position < items.count - 1 { items.removeSubrange((position + 1)...) }
        items.append(id)
        position = items.count - 1
    }

    @discardableResult
    public mutating func back() -> String? {
        guard canGoBack else { return nil }
        position -= 1
        return current
    }

    @discardableResult
    public mutating func forward() -> String? {
        guard canGoForward else { return nil }
        position += 1
        return current
    }

    /// Drops a fiche that no longer exists.
    public mutating func remove(_ id: String) {
        while let index = items.firstIndex(of: id) {
            items.remove(at: index)
            if index <= position { position -= 1 }
        }
        position = min(max(position, items.isEmpty ? -1 : 0), items.count - 1)
    }
}

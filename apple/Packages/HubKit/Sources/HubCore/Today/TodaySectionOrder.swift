import Foundation

extension TodayLayout.Section {
    /// Whether the scope can show the section at all (DESIGN §5): the hero in Perso and Tout,
    /// "Depuis hier" and "Reprendre" in Pro and Tout.
    public func applies(to scope: Scope) -> Bool {
        switch self {
        case .hero: scope != .pro
        case .sinceYesterday, .resume: scope != .perso
        case .running, .attention, .news, .today, .ready: true
        }
    }

    /// "À traiter" always shows: the sentence above it counts its rows.
    public var canHide: Bool { self != .attention }

    /// Every section the scope can show, in the order of DESIGN §5.
    public static func defaultOrder(for scope: Scope) -> [Self] {
        allCases.filter { $0.applies(to: scope) }
    }
}

/// The order this device shows the sections of Aujourd'hui in, and the ones it hides, one
/// arrangement per scope (DESIGN §5). A section keeps its place while it is empty; a section the
/// saved order does not know (added by a later build) shows at its default place.
public struct TodaySectionOrder: Hashable, Sendable {
    struct Arrangement: Hashable, Sendable {
        var order: [TodayLayout.Section] = []
        var hidden: Set<TodayLayout.Section> = []
    }

    private var arrangements: [Scope: Arrangement]

    public init() {
        arrangements = [:]
    }

    /// Every section of the scope, hidden ones included, in the order chosen.
    public func sections(in scope: Scope) -> [TodayLayout.Section] {
        Self.merged(arrangements[scope]?.order ?? [], into: TodayLayout.Section.defaultOrder(for: scope))
    }

    public func isHidden(_ section: TodayLayout.Section, in scope: Scope) -> Bool {
        arrangements[scope]?.hidden.contains(section) ?? false
    }

    /// Nothing changed for the scope: the order of DESIGN §5, every section shown.
    public func isDefault(in scope: Scope) -> Bool {
        arrangements[scope] == nil
    }

    /// The sections that have something, in the chosen order, without the hidden ones.
    public func arrange(_ shown: [TodayLayout.Section], in scope: Scope) -> [TodayLayout.Section] {
        let order = sections(in: scope)
        let visible = shown.filter { !isHidden($0, in: scope) }
        return order.filter(visible.contains) + visible.filter { !order.contains($0) }
    }

    /// `List.onMove`: the offsets are those of `sections(in:)`.
    public mutating func move(fromOffsets source: IndexSet, toOffset destination: Int, in scope: Scope) {
        let order = sections(in: scope)
        let moving = source.filter(order.indices.contains).map { order[$0] }
        var rest = order.enumerated().filter { !source.contains($0.offset) }.map(\.element)
        let destination = min(max(destination, 0), order.count)
        let index = min(destination - source.count(in: 0..<destination), rest.count)
        rest.insert(contentsOf: moving, at: index)
        update(scope) { $0.order = rest }
    }

    /// One step up (negative) or down, for VoiceOver and the Mac's menu.
    public mutating func move(_ section: TodayLayout.Section, by offset: Int, in scope: Scope) {
        var order = sections(in: scope)
        guard let index = order.firstIndex(of: section) else { return }
        let target = min(max(index + offset, 0), order.count - 1)
        guard target != index else { return }
        order.remove(at: index)
        order.insert(section, at: target)
        update(scope) { $0.order = order }
    }

    public mutating func setHidden(_ hidden: Bool, _ section: TodayLayout.Section, in scope: Scope) {
        guard section.canHide || !hidden else { return }
        update(scope) { arrangement in
            if hidden { arrangement.hidden.insert(section) } else { arrangement.hidden.remove(section) }
        }
    }

    /// "Rétablir l'ordre par défaut": the order of DESIGN §5, every section shown again.
    public mutating func reset(_ scope: Scope) {
        arrangements[scope] = nil
    }

    /// An arrangement equal to the default is not kept, so a later default order applies whole.
    private mutating func update(_ scope: Scope, _ change: (inout Arrangement) -> Void) {
        let defaults = TodayLayout.Section.defaultOrder(for: scope)
        var arrangement = arrangements[scope] ?? Arrangement()
        change(&arrangement)
        arrangement.order = Self.merged(arrangement.order, into: defaults)
        arrangement.hidden = arrangement.hidden.filter { $0.canHide && defaults.contains($0) }
        arrangements[scope] = arrangement.order == defaults && arrangement.hidden.isEmpty ? nil : arrangement
    }

    /// The saved order without the sections the scope cannot show or repeats; each default
    /// section it lacks goes right after the one that precedes it by default.
    static func merged(_ saved: [TodayLayout.Section], into defaults: [TodayLayout.Section]) -> [TodayLayout.Section] {
        var seen = Set<TodayLayout.Section>()
        var result = saved.filter { defaults.contains($0) && seen.insert($0).inserted }
        for (index, section) in defaults.enumerated() where !seen.contains(section) {
            let previous = defaults[..<index].last(where: seen.contains)
            let at = previous.flatMap { result.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
            result.insert(section, at: at)
            seen.insert(section)
        }
        return result
    }
}

/// Stored as `{"pro": {"order": ["attention", "running"], "hidden": ["news"]}}`. A scope or a
/// section this build does not know is dropped, not the whole value.
extension TodaySectionOrder: Codable {
    private struct Wire: Codable {
        var order: [String]?
        var hidden: [String]?
    }

    public init(from decoder: any Decoder) throws {
        self.init()
        let raw = (try? decoder.singleValueContainer().decode([String: Wire].self)) ?? [:]
        for (key, wire) in raw {
            guard let scope = Scope(rawValue: key) else { continue }
            let order = (wire.order ?? []).compactMap(TodayLayout.Section.init(rawValue:))
            let hidden = (wire.hidden ?? []).compactMap(TodayLayout.Section.init(rawValue:))
            update(scope) { $0 = Arrangement(order: order, hidden: Set(hidden)) }
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var raw: [String: Wire] = [:]
        for (scope, arrangement) in arrangements {
            raw[scope.rawValue] = Wire(
                order: arrangement.order.map(\.rawValue),
                hidden: arrangement.hidden.map(\.rawValue).sorted())
        }
        var container = encoder.singleValueContainer()
        try container.encode(raw)
    }
}

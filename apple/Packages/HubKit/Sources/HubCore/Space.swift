/// Which side of life an item belongs to (DESIGN §2, docs/hub-api.md §3). The server decides
/// it for every item with `space_of`; the app never recomputes it.
public enum Space: String, LenientEnum, CaseIterable {
    case pro
    case perso

    /// An item from a newer server with a space this app does not know is shown as Perso,
    /// the server's own fallback (rule 6).
    public static let unknownValue = Space.perso

    public var other: Space {
        self == .pro ? .perso : .pro
    }
}

/// What the shared screens show: everything, or one space (`?space=` on the list routes).
public enum Scope: String, LenientEnum, CaseIterable {
    case all
    case pro
    case perso

    public static let unknownValue = Scope.all

    public init(_ space: Space) {
        self = space == .pro ? .pro : .perso
    }

    /// The one space this scope shows, `nil` for Tout.
    public var space: Space? {
        switch self {
        case .all: nil
        case .pro: .pro
        case .perso: .perso
        }
    }

    public func contains(_ space: Space) -> Bool {
        self == .all || self.space == space
    }

    /// The query value of `?space=`.
    public var queryValue: String { rawValue }
}

/// Anything that carries the server's `space`.
public protocol SpaceScoped {
    var space: Space { get }
}

extension Sequence where Element: SpaceScoped {
    public func inScope(_ scope: Scope) -> [Element] {
        filter { scope.contains($0.space) }
    }
}

import SwiftUI

/// The two places of the app (DESIGN §2). HubCore's `Space` maps onto it one to one.
public enum SpaceKind: String, CaseIterable, Hashable, Sendable {
    case pro, perso

    public var name: String {
        switch self {
        case .pro: CommonCopy.string("scope.pro")
        case .perso: CommonCopy.string("scope.perso")
        }
    }
}

/// The scope of the shared screens: "Tout | Pro | Perso".
public enum ScopeKind: String, CaseIterable, Hashable, Sendable {
    case all, pro, perso

    public var name: String {
        switch self {
        case .all: CommonCopy.string("scope.all")
        case .pro: CommonCopy.string("scope.pro")
        case .perso: CommonCopy.string("scope.perso")
        }
    }

    public var space: SpaceKind? {
        switch self {
        case .all: nil
        case .pro: .pro
        case .perso: .perso
        }
    }

    /// Perso screens get SF Rounded titles and the warm wash.
    public var isPerso: Bool { self == .perso }
}

/// A 6 pt filled square (Pro) or circle (Perso) next to the age, in Tout scope. Shape carries
/// the meaning, so it is drawn in `secondaryLabel`.
public struct SpaceMarker: View {
    let space: SpaceKind
    @ScaledMetric(relativeTo: .caption) private var size = HubSize.dot

    public init(_ space: SpaceKind) {
        self.space = space
    }

    public var body: some View {
        Group {
            switch space {
            case .pro: RoundedRectangle(cornerRadius: size * 0.18, style: .continuous).fill(.secondary)
            case .perso: Circle().fill(.secondary)
            }
        }
        .frame(width: size, height: size)
        .accessibilityElement()
        .accessibilityLabel(space.name)
    }
}

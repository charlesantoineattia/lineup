import AppIntents
import HubCore

/// "Espace" of the widgets, the Focus filter and the intents (DESIGN §2.2, §11.3).
///
/// App Intents read their titles at build time, so the French words are the keys here: the
/// system shows them as they are written (ARCHITECTURE §10, extensions).
public enum SpaceOption: String, AppEnum, Sendable {
    case all
    case pro
    case perso

    public static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Espace")

    public static let caseDisplayRepresentations: [SpaceOption: DisplayRepresentation] = [
        .all: DisplayRepresentation(title: "Tout", image: .init(systemName: "tray.full")),
        .pro: DisplayRepresentation(title: "Pro", image: .init(systemName: "square.fill")),
        .perso: DisplayRepresentation(title: "Perso", image: .init(systemName: "circle.fill")),
    ]

    public var scope: Scope {
        switch self {
        case .all: .all
        case .pro: .pro
        case .perso: .perso
        }
    }

    public init(_ scope: Scope) {
        switch scope {
        case .all: self = .all
        case .pro: self = .pro
        case .perso: self = .perso
        }
    }
}

/// Why an intent could not do what it was asked.
public enum IntentFailure: Error, CustomLocalizedStringResourceConvertible {
    case unpaired
    case unavailable
    case notAProgramme(String)
    case noSession(String)
    /// The feature is turned off on the hub (hub-api.md §2.5).
    case turnedOff

    public var localizedStringResource: LocalizedStringResource {
        switch self {
        case .unpaired: "Lineup n'est pas appairée. Ouvre l'app pour la connecter à ton hub."
        case .unavailable: "Le hub ne répond pas. Réessaie dans un instant."
        case .turnedOff: "Cette fonctionnalité est coupée sur ton hub. Rallume-la dans Lineup, Réglages › Fonctionnalités."
        case .notAProgramme(let title): "« \(title) » n'est pas un programme de sport."
        case .noSession(let title): "« \(title) » n'a pas de séance."
        }
    }
}

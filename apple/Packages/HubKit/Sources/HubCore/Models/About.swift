import Foundation

/// `GET /about`, answered without a token: what the hub says about itself before and after
/// pairing. Every field is optional, so an older hub (or one that has no such route) still pairs:
/// the app then calls the assistant "Assistant" and finds the features by asking for them.
public struct HubAbout: Codable, Hashable, Sendable {
    /// The name the user gave the assistant on the hub ("Assistant" when unset).
    public var assistantName: String?
    /// The languages the hub speaks, most preferred first (`["en", "fr"]`).
    public var languages: [String]?
    /// The feature groups the hub serves (`HubFeature` raw values), when it lists them.
    public var features: [String]?
    /// The hub's id at the push relay, when it pushes through one (hub-api.md §11.4).
    public var relayHub: String?

    public init(assistantName: String? = nil, languages: [String]? = nil, features: [String]? = nil, relayHub: String? = nil) {
        self.assistantName = assistantName
        self.languages = languages
        self.features = features
        self.relayHub = relayHub
    }

    enum CodingKeys: String, CodingKey {
        case assistantName = "assistant_name"
        case languages, features
        case relayHub = "relay_hub"
    }

    public static let defaultAssistantName = "Assistant"

    /// The name to show: the hub's, trimmed and at most 40 characters, else "Assistant".
    public var displayName: String {
        let trimmed = (assistantName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? Self.defaultAssistantName : String(trimmed.prefix(40))
    }
}

/// The groups of routes a hub may or may not serve. A hub built without one of them, or where
/// the user turned it off (hub-api.md §2.5), answers its routes `404 not_found` and leaves it out
/// of `/about`, and the app hides what depends on it.
public enum HubFeature: String, CaseIterable, Codable, Hashable, Sendable {
    case dev
    case reminders
    case handoffs
    case tasks
    case sessions
    case guides
    case meals
    case knowledge = "kb"
    case location
    case followups
    case sentinel
    case autonomy
    /// What the assistant learned about the user: the portrait, the memory, the guesses.
    case portrait
    /// What the assistant thought about at night.
    case dreams
    /// "Envoyer à l'assistant", "Demander à l'assistant": a request answered in the chat.
    case requests
    /// A handoff sent to a coding job.
    case jobs
    /// The chat with the assistant inside the app (§20).
    case chat
    /// Choosing the main chats, where the assistant writes by itself (Réglages › Assistant).
    case mainChannels = "main_channels"

    /// The feature whose list or root a request path reads (`/dev`, `/kb/graph`), or `nil` for
    /// paths that are not a feature's root (an item, a write, the core routes).
    public init?(rootPath path: String) {
        switch path {
        case "/dev": self = .dev
        case "/reminders": self = .reminders
        case "/handoffs": self = .handoffs
        case "/tasks": self = .tasks
        case "/sessions": self = .sessions
        case "/guides": self = .guides
        case "/meals": self = .meals
        case "/kb/graph": self = .knowledge
        case "/location/zones": self = .location
        case "/followups": self = .followups
        case "/sentinel": self = .sentinel
        case "/autonomy": self = .autonomy
        case "/portrait": self = .portrait
        case "/dreams": self = .dreams
        case "/chat": self = .chat
        case "/main-channels": self = .mainChannels
        default: return nil
        }
    }
}

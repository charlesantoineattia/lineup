import Foundation

/// One chat where the assistant may write by itself and ask its questions, as
/// `GET /main-channels` lists it (hub-api.md): the app, WhatsApp, Telegram, or one a later hub
/// adds, shown with the label the hub gives it.
public struct MainChannel: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var label: String
    /// Set up on the server: only these can be chosen.
    public var configured: Bool
    /// One of the main chats now.
    public var main: Bool
    /// What to set up on the server while it is not configured, in the language asked.
    public var missing: String?

    public init(id: String, label: String, configured: Bool, main: Bool, missing: String? = nil) {
        self.id = id
        self.label = label
        self.configured = configured
        self.main = main
        self.missing = missing
    }
}

/// The main chats: where the assistant writes by itself and asks its questions. Several may be
/// on at once, the first answer counts; at least one stays on, among the configured ones.
public struct MainChannels: Codable, Hashable, Sendable {
    /// Every chat the hub knows, in the order to show them.
    public var channels: [MainChannel]
    public var main: [String]
    /// What the server's settings say, before any choice made in the app.
    public var defaultMain: [String]
    public var chosenInApp: Bool
    public var updatedAt: Date?
    public var updatedBy: String?

    public init(
        channels: [MainChannel], main: [String]? = nil, defaultMain: [String] = [], chosenInApp: Bool = false,
        updatedAt: Date? = nil, updatedBy: String? = nil
    ) {
        self.channels = channels
        self.main = main ?? channels.filter(\.main).map(\.id)
        self.defaultMain = defaultMain
        self.chosenInApp = chosenInApp
        self.updatedAt = updatedAt
        self.updatedBy = updatedBy
    }

    enum CodingKeys: String, CodingKey {
        case channels, main
        case defaultMain = "default"
        case chosenInApp = "chosen_in_app"
        case updatedAt = "updated_at"
        case updatedBy = "updated_by"
    }

    public var configured: [MainChannel] { channels.filter(\.configured) }

    /// Two configured chats at least: with one, there is nothing to choose.
    public var hasChoice: Bool { configured.count >= 2 }

    /// The one main chat left, which cannot be turned off.
    public func isLastOn(_ channel: MainChannel) -> Bool {
        channel.configured && channel.main && configured.filter(\.main).count <= 1
    }

    /// The same with `id` turned on or off, in the hub's order.
    public func turning(_ id: String, on: Bool) -> MainChannels {
        var copy = self
        copy.channels = channels.map { channel in
            guard channel.id == id else { return channel }
            var changed = channel
            changed.main = on
            return changed
        }
        copy.main = copy.channels.filter(\.main).map(\.id)
        return copy
    }
}

/// `PUT /main-channels`.
public struct MainChannelsUpdate: Codable, Hashable, Sendable {
    public var main: [String]

    public init(main: [String]) {
        self.main = main
    }
}

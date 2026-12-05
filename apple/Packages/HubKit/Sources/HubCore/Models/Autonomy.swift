import Foundation

/// `GET`/`PUT /autonomy/settings`: whether standing approvals apply at all, and after how many
/// approvals of one kind of write the assistant asks whether to stop asking.
public struct AutonomySettings: Codable, Hashable, Sendable {
    public static let thresholds = 2...10

    public var enabled: Bool
    public var threshold: Int

    public init(enabled: Bool, threshold: Int) {
        self.enabled = enabled
        self.threshold = threshold
    }
}

/// `PUT /autonomy/settings`: the fields sent change, the others stay.
public struct AutonomySettingsUpdate: Codable, Hashable, Sendable {
    public var enabled: Bool?
    public var threshold: Int?

    public init(enabled: Bool? = nil, threshold: Int? = nil) {
        self.enabled = enabled
        self.threshold = threshold
    }
}

/// Who gave a grant: the user's tap in the assistant's poll, their own message, or the app.
public enum GrantSource: String, LenientEnum, CaseIterable {
    case vote, message, app, unknown

    public static let unknownValue = GrantSource.unknown
}

/// A standing approval: writes of `tool` with exactly this `pattern` (a folder, a list, a
/// supplier) run without asking. `rule` is the code's French sentence; the folder and list
/// names inside it are the user's: shown as text only.
public struct StandingGrant: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var tool: String
    public var label: String
    public var pattern: [String: String]
    public var rule: String
    public var source: GrantSource
    public var createdAt: Date?
    public var uses: Int
    public var lastUsedAt: Date?

    public init(
        id: String, tool: String, label: String, pattern: [String: String], rule: String, source: GrantSource = .app,
        createdAt: Date? = nil, uses: Int = 0, lastUsedAt: Date? = nil
    ) {
        self.id = id
        self.tool = tool
        self.label = label
        self.pattern = pattern
        self.rule = rule
        self.source = source
        self.createdAt = createdAt
        self.uses = uses
        self.lastUsedAt = lastUsedAt
    }

    enum CodingKeys: String, CodingKey {
        case id, tool, label, pattern, rule, source, uses
        case createdAt = "created_at"
        case lastUsedAt = "last_used_at"
    }
}

/// A kind of write being counted toward the assistant's question (`count` of the threshold); `asked`
/// once the question went out.
public struct CountedPattern: Codable, Hashable, Identifiable, Sendable {
    public var tool: String
    public var pattern: [String: String]
    public var rule: String
    public var count: Int
    public var lastAt: Date?
    public var asked: Bool

    public init(tool: String, pattern: [String: String], rule: String, count: Int, lastAt: Date? = nil, asked: Bool = false) {
        self.tool = tool
        self.pattern = pattern
        self.rule = rule
        self.count = count
        self.lastAt = lastAt
        self.asked = asked
    }

    public var id: String { patternKey(tool, pattern) }

    enum CodingKeys: String, CodingKey {
        case tool, pattern, rule, count, asked
        case lastAt = "last_at"
    }
}

/// A kind of write the user said no to: the assistant never asks about it again; the app can grant it.
public struct DeclinedPattern: Codable, Hashable, Identifiable, Sendable {
    public var tool: String
    public var pattern: [String: String]
    public var rule: String
    public var declinedAt: Date?

    public init(tool: String, pattern: [String: String], rule: String, declinedAt: Date? = nil) {
        self.tool = tool
        self.pattern = pattern
        self.rule = rule
        self.declinedAt = declinedAt
    }

    public var id: String { patternKey(tool, pattern) }

    enum CodingKeys: String, CodingKey {
        case tool, pattern, rule
        case declinedAt = "declined_at"
    }
}

/// A write that can be granted, and whether its tool is set up on this hub.
public struct EligibleWrite: Codable, Hashable, Identifiable, Sendable {
    public var tool: String
    public var label: String
    public var patternKeys: [String]
    public var available: Bool

    public init(tool: String, label: String, patternKeys: [String], available: Bool = true) {
        self.tool = tool
        self.label = label
        self.patternKeys = patternKeys
        self.available = available
    }

    public var id: String { tool }

    enum CodingKeys: String, CodingKey {
        case tool, label, available
        case patternKeys = "pattern_keys"
    }
}

/// `GET /autonomy`: everything the Autorisations screen shows.
public struct AutonomyOverview: Codable, Hashable, Sendable {
    public var settings: AutonomySettings
    public var grants: [StandingGrant]
    public var counting: [CountedPattern]
    public var declined: [DeclinedPattern]
    public var eligible: [EligibleWrite]

    public init(
        settings: AutonomySettings, grants: [StandingGrant] = [], counting: [CountedPattern] = [],
        declined: [DeclinedPattern] = [], eligible: [EligibleWrite] = []
    ) {
        self.settings = settings
        self.grants = grants
        self.counting = counting
        self.declined = declined
        self.eligible = eligible
    }
}

/// `POST /autonomy/grants`: an eligible tool and exactly its pattern keys.
public struct GrantForm: Codable, Hashable, Sendable {
    public var tool: String
    public var pattern: [String: String]

    public init(tool: String, pattern: [String: String]) {
        self.tool = tool
        self.pattern = pattern
    }
}

public struct GrantResponse: Codable, Hashable, Sendable {
    public var grant: StandingGrant

    public init(grant: StandingGrant) { self.grant = grant }
}

/// One string per tool and pattern, whatever the order of the pattern's keys.
func patternKey(_ tool: String, _ pattern: [String: String]) -> String {
    ([tool] + pattern.keys.sorted().map { "\($0)=\(pattern[$0] ?? "")" }).joined(separator: "\u{1F}")
}

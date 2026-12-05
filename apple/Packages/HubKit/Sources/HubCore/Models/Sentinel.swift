import Foundation

/// What a sentinel rule lacks to run: the Livebox, the Netatmo cameras, the departure watcher
/// with a phone on the Wi-Fi, or a Nuki lock or Netatmo device to read batteries from.
public enum SentinelMissing: String, LenientEnum, CaseIterable {
    case livebox, netatmo, presence
    case nukiOrNetatmo = "nuki_or_netatmo"
    case unknown

    public static let unknownValue = SentinelMissing.unknown
}

/// One of the sentinel's fixed rules (`GET /sentinel`): `new_device`, `motion_away` or
/// `batteries`. A rule whose device is missing can still be switched on: it runs once the
/// device is there. `last_error` is in English, for the record.
public struct SentinelRule: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var enabled: Bool
    public var available: Bool
    public var missing: SentinelMissing?
    public var everySeconds: Int
    public var lastCheck: Date?
    public var lastError: String?

    public init(
        id: String, title: String, enabled: Bool, available: Bool, missing: SentinelMissing? = nil, everySeconds: Int,
        lastCheck: Date? = nil, lastError: String? = nil
    ) {
        self.id = id
        self.title = title
        self.enabled = enabled
        self.available = available
        self.missing = missing
        self.everySeconds = everySeconds
        self.lastCheck = lastCheck
        self.lastError = lastError
    }

    enum CodingKeys: String, CodingKey {
        case id, title, enabled, available, missing
        case everySeconds = "every_seconds"
        case lastCheck = "last_check"
        case lastError = "last_error"
    }
}

/// An alert the sentinel sent on WhatsApp. `title` is the code's own words; `text` is the
/// message as sent, which may hold a device's name: shown as text only.
public struct SentinelAlert: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var rule: String
    public var at: Date
    public var title: String
    public var text: String

    public init(id: String, rule: String, at: Date, title: String, text: String) {
        self.id = id
        self.rule = rule
        self.at = at
        self.title = title
        self.text = text
    }
}

/// `GET /sentinel`: the three rules in a fixed order, whether the user is away (`nil` when the
/// departure watcher can't say), the latest 20 alerts, newest first.
public struct SentinelOverview: Codable, Hashable, Sendable {
    public var rules: [SentinelRule]
    public var away: Bool?
    public var alerts: [SentinelAlert]

    public init(rules: [SentinelRule], away: Bool? = nil, alerts: [SentinelAlert] = []) {
        self.rules = rules
        self.away = away
        self.alerts = alerts
    }
}

public struct SentinelRuleResponse: Codable, Hashable, Sendable {
    public var rule: SentinelRule

    public init(rule: SentinelRule) { self.rule = rule }
}

/// `PATCH /sentinel/rules/{rule}`.
public struct SentinelRuleSwitch: Codable, Hashable, Sendable {
    public var enabled: Bool

    public init(enabled: Bool) { self.enabled = enabled }
}

/// `new` was alerted and not answered yet; `known` was there at the first look or marked
/// known; `flagged` was answered « Inconnu » or flagged in the app.
public enum NetworkDeviceStatus: String, LenientEnum, CaseIterable {
    case known, new, flagged, unknown

    public static let unknownValue = NetworkDeviceStatus.unknown
}

public enum NetworkConnection: String, LenientEnum, CaseIterable {
    case wifi
    case guestWifi = "guest_wifi"
    case ethernet, unknown

    public static let unknownValue = NetworkConnection.unknown
}

/// A device the Livebox showed (`GET /sentinel/devices`). `name` is the box's, written by the
/// device's owner, and `label` the user's own name for it: both shown as text only.
public struct NetworkDevice: Codable, Hashable, Identifiable, Sendable {
    public var mac: String
    public var name: String
    public var label: String?
    public var connection: NetworkConnection?
    public var ip: String?
    public var firstSeen: Date?
    public var lastSeen: Date?
    public var status: NetworkDeviceStatus
    public var baseline: Bool

    public init(
        mac: String, name: String, label: String? = nil, connection: NetworkConnection? = nil, ip: String? = nil,
        firstSeen: Date? = nil, lastSeen: Date? = nil, status: NetworkDeviceStatus, baseline: Bool = false
    ) {
        self.mac = mac
        self.name = name
        self.label = label
        self.connection = connection
        self.ip = ip
        self.firstSeen = firstSeen
        self.lastSeen = lastSeen
        self.status = status
        self.baseline = baseline
    }

    public var id: String { mac }

    /// The user's name for it when there is one, else the box's.
    public var shownName: String { label ?? name }

    enum CodingKeys: String, CodingKey {
        case mac, name, label, connection, ip, status, baseline
        case firstSeen = "first_seen"
        case lastSeen = "last_seen"
    }
}

public struct NetworkDevicesResponse: Codable, Hashable, Sendable {
    public var devices: [NetworkDevice]

    public init(devices: [NetworkDevice]) { self.devices = devices }
}

public struct NetworkDeviceResponse: Codable, Hashable, Sendable {
    public var device: NetworkDevice

    public init(device: NetworkDevice) { self.device = device }
}

/// `PATCH /sentinel/devices/{mac}`: the fields sent change. A `label` of `""` clears it.
public struct NetworkDeviceUpdate: Codable, Hashable, Sendable {
    public static let labelLimit = 60

    public var status: NetworkDeviceStatus?
    public var label: String?

    public init(status: NetworkDeviceStatus? = nil, label: String? = nil) {
        self.status = status
        self.label = label
    }
}

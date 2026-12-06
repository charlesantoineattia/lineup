import Foundation

/// Where a zone comes from: home, a wing spot and `LOCATION_ZONES` are the hub's
/// configuration; `app` places were added in Lineup and are the only ones it changes.
public enum LocationZoneSource: String, LenientEnum, CaseIterable {
    case home, spot, config, app, unknown

    public static let unknownValue = LocationZoneSource.unknown
}

/// A place the iPhone watches (`GET /location/zones`, docs/hub-api.md §15): home, a wing
/// spot or a named place. Entering or leaving it is told to the hub.
public struct LocationZone: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var latitude: Double
    public var longitude: Double
    public var radiusM: Double
    public var home: Bool
    public var source: LocationZoneSource
    /// Only the places added in the app are changed or deleted there.
    public var editable: Bool

    public init(
        id: String, name: String, latitude: Double, longitude: Double, radiusM: Double, home: Bool,
        source: LocationZoneSource = .config, editable: Bool = false
    ) {
        self.id = id
        self.name = name
        self.latitude = latitude
        self.longitude = longitude
        self.radiusM = radiusM
        self.home = home
        self.source = source
        self.editable = editable
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        latitude = try container.decode(Double.self, forKey: .latitude)
        longitude = try container.decode(Double.self, forKey: .longitude)
        radiusM = try container.decode(Double.self, forKey: .radiusM)
        home = try container.decode(Bool.self, forKey: .home)
        source = try container.decodeIfPresent(LocationZoneSource.self, forKey: .source) ?? (home ? .home : .config)
        editable = try container.decodeIfPresent(Bool.self, forKey: .editable) ?? false
    }

    enum CodingKeys: String, CodingKey {
        case id, name, latitude, longitude, home, source, editable
        case radiusM = "radius_m"
    }
}

/// `POST /location/zones`, `PUT /location/zones/{id}`: a place of the app's own.
public struct LocationPlaceForm: Codable, Hashable, Sendable {
    public var name: String
    public var latitude: Double
    public var longitude: Double
    public var radiusM: Double

    public init(name: String, latitude: Double, longitude: Double, radiusM: Double) {
        self.name = name
        self.latitude = latitude
        self.longitude = longitude
        self.radiusM = radiusM
    }

    enum CodingKeys: String, CodingKey {
        case name, latitude, longitude
        case radiusM = "radius_m"
    }
}

public struct LocationZoneResponse: Codable, Hashable, Sendable {
    public var zone: LocationZone

    public init(zone: LocationZone) { self.zone = zone }
}

/// A task the assistant runs when the iPhone enters or leaves a place (`GET /location/tasks`).
public struct ZoneTask: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var rev: String?
    /// The first place's id; nil when no place has the task's first place name any more.
    public var zone: String?
    public var zoneName: String
    /// Every place of the task that still exists; nil from a hub that knows one place only.
    public var zones: [String]?
    public var zoneNames: [String]?
    public var kind: ZoneTransitionKind
    public var title: String
    public var request: String
    public var until: String?
    /// Off, the task stays but no crossing starts it; nil from an older hub (on).
    public var enabled: Bool?
    /// The hub's own departure check: it can be turned off, not changed.
    public var builtin: Bool?

    public init(
        id: String, rev: String? = nil, zone: String?, zoneName: String, zones: [String]? = nil,
        zoneNames: [String]? = nil, kind: ZoneTransitionKind, title: String, request: String,
        until: String? = nil, enabled: Bool? = nil, builtin: Bool? = nil
    ) {
        self.id = id
        self.rev = rev
        self.zone = zone
        self.zoneName = zoneName
        self.zones = zones
        self.zoneNames = zoneNames
        self.kind = kind
        self.title = title
        self.request = request
        self.until = until
        self.enabled = enabled
        self.builtin = builtin
    }

    public var placeIDs: [String] { zones ?? [zone].compactMap { $0 } }
    public var placeNames: [String] { zoneNames ?? [zoneName] }
    public var isEnabled: Bool { enabled ?? true }
    public var isBuiltin: Bool { builtin ?? false }

    enum CodingKeys: String, CodingKey {
        case id, rev, zone, zones, kind, title, request, until, enabled, builtin
        case zoneName = "zone_name"
        case zoneNames = "zone_names"
    }
}

/// `POST /location/tasks`, `PUT /location/tasks/{id}`. `zone` repeats the first of `zones`
/// for a hub that knows one place only.
public struct ZoneTaskForm: Codable, Hashable, Sendable {
    public var zone: String
    public var zones: [String]
    public var kind: ZoneTransitionKind
    public var title: String
    public var request: String
    public var until: String?
    public var enabled: Bool

    public init(
        zones: [String], kind: ZoneTransitionKind, title: String, request: String, until: String? = nil,
        enabled: Bool = true
    ) {
        zone = zones.first ?? ""
        self.zones = zones
        self.kind = kind
        self.title = title
        self.request = request
        self.until = until
        self.enabled = enabled
    }
}

/// `PUT /location/tasks/{id}/enabled`: the switch alone.
public struct ZoneTaskSwitch: Codable, Hashable, Sendable {
    public var enabled: Bool

    public init(enabled: Bool) { self.enabled = enabled }
}

public struct ZoneTasksResponse: Codable, Hashable, Sendable {
    public var tasks: [ZoneTask]

    public init(tasks: [ZoneTask]) { self.tasks = tasks }
}

public struct ZoneTaskResponse: Codable, Hashable, Sendable {
    public var task: ZoneTask

    public init(task: ZoneTask) { self.task = task }
}

public struct LocationZonesResponse: Codable, Hashable, Sendable {
    public var zones: [LocationZone]

    public init(zones: [LocationZone]) { self.zones = zones }
}

/// How the iPhone got a position: a significant location change, a zone's boundary, or the user.
public enum LocationSource: String, Codable, Hashable, Sendable {
    case significant, region, manual
}

/// `PUT /location`: the position to keep, replacing the previous one.
public struct LocationFix: Codable, Hashable, Sendable {
    public var latitude: Double
    public var longitude: Double
    public var accuracyM: Double?
    public var recordedAt: Date
    public var source: LocationSource

    public init(latitude: Double, longitude: Double, accuracyM: Double?, recordedAt: Date, source: LocationSource) {
        self.latitude = latitude
        self.longitude = longitude
        self.accuracyM = accuracyM
        self.recordedAt = recordedAt
        self.source = source
    }

    enum CodingKeys: String, CodingKey {
        case latitude, longitude, source
        case accuracyM = "accuracy_m"
        case recordedAt = "recorded_at"
    }
}

public enum ZoneTransitionKind: String, Codable, Hashable, Sendable {
    case enter, exit
}

/// `POST /location/transitions`: the iPhone crossed a zone's boundary, with where it was then.
public struct ZoneTransitionIn: Codable, Hashable, Sendable {
    public var zone: String
    public var kind: ZoneTransitionKind
    public var at: Date
    public var position: LocationFix?

    public init(zone: String, kind: ZoneTransitionKind, at: Date, position: LocationFix?) {
        self.zone = zone
        self.kind = kind
        self.at = at
        self.position = position
    }
}

/// What the hub kept: the last position and the latest transitions, newest first.
public struct LocationState: Codable, Hashable, Sendable {
    public struct Last: Codable, Hashable, Sendable {
        public var latitude: Double
        public var longitude: Double
        public var accuracyM: Double?
        public var recordedAt: Date
        public var receivedAt: Date
        public var source: String

        public init(
            latitude: Double, longitude: Double, accuracyM: Double?, recordedAt: Date, receivedAt: Date, source: String
        ) {
            self.latitude = latitude
            self.longitude = longitude
            self.accuracyM = accuracyM
            self.recordedAt = recordedAt
            self.receivedAt = receivedAt
            self.source = source
        }

        enum CodingKeys: String, CodingKey {
            case latitude, longitude, source
            case accuracyM = "accuracy_m"
            case recordedAt = "recorded_at"
            case receivedAt = "received_at"
        }
    }

    public struct Transition: Codable, Hashable, Sendable {
        public var zone: String
        public var name: String
        public var home: Bool
        public var kind: String
        public var at: Date

        public init(zone: String, name: String, home: Bool, kind: String, at: Date) {
            self.zone = zone
            self.name = name
            self.home = home
            self.kind = kind
            self.at = at
        }
    }

    public var last: Last?
    public var transitions: [Transition]

    public init(last: Last? = nil, transitions: [Transition] = []) {
        self.last = last
        self.transitions = transitions
    }
}

public struct LocationResponse: Codable, Hashable, Sendable {
    public var location: LocationState

    public init(location: LocationState) { self.location = location }
}

/// `POST /location/tasks/{id}/run`: the task started now, by hand; the assistant answers in the chat.
public struct ZoneTaskRunResponse: Codable, Hashable, Sendable {
    public var task: ZoneTask
    public var startedAt: Date

    public init(task: ZoneTask, startedAt: Date) {
        self.task = task
        self.startedAt = startedAt
    }

    enum CodingKeys: String, CodingKey {
        case task
        case startedAt = "started_at"
    }
}

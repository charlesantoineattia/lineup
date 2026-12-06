import Foundation

// Reminders (docs/hub-api.md §6.1). Their times are local, as the notes write them.

public enum ReminderState: String, LenientEnum, CaseIterable {
    case due
    case later
    case expired
    case past
    case unknown

    public static let unknownValue = ReminderState.unknown
}

public struct Reminder: Codable, Hashable, Sendable, Identifiable, SpaceScoped {
    public var id: String
    /// The git blob sha of its file, sent back as `If-Match`.
    public var rev: String
    public var space: Space
    public var state: ReminderState
    public var title: String
    /// `YYYY-MM-DD` or `YYYY-MM-DD HH:MM`; empty for a note without front matter.
    public var on: String
    public var until: String?
    /// `day`, `weekday`, `month`, `N days`, or weekday names (`monday, thursday`).
    public var every: String?
    public var times: [String]?
    public var next: String?
    public var done: String?
    public var closed: String?
    public var group: String?
    public var `where`: String?
    public var machine: String?
    public var editable: Bool
    public var details: String

    public init(
        id: String, rev: String = "", space: Space = .perso, state: ReminderState = .later, title: String,
        on: String, until: String? = nil, every: String? = nil, times: [String]? = nil, next: String? = nil,
        done: String? = nil, closed: String? = nil, group: String? = nil, where place: String? = nil,
        machine: String? = nil, editable: Bool = true, details: String = ""
    ) {
        self.id = id
        self.rev = rev
        self.space = space
        self.state = state
        self.title = title
        self.on = on
        self.until = until
        self.every = every
        self.times = times
        self.next = next
        self.done = done
        self.closed = closed
        self.group = group
        self.where = place
        self.machine = machine
        self.editable = editable
        self.details = details
    }

    public var onMoment: LocalMoment? { LocalMoment(on) }
    public var untilDay: LocalDay? { until.flatMap { LocalDay($0) } }
    public var nextMoment: LocalMoment? { next.flatMap { LocalMoment($0) } }
    public var doneDay: LocalDay? { done.flatMap { LocalDay($0) } }
    public var closedMoment: LocalMoment? { closed.flatMap { LocalMoment($0) } }
    public var localTimes: [LocalTime] { (times ?? []).compactMap { LocalTime($0) } }
    public var repeats: Bool { every != nil }
    /// The last path part of `where` (`dev/shop` → `shop`), its badge in the list.
    public var folderName: String? {
        `where`.flatMap { $0.split(separator: "/").last.map(String.init) }
    }
}

/// `GET /reminders`
public struct RemindersResponse: Codable, Hashable, Sendable {
    public var reminders: [Reminder]
    /// The groups the open reminders use, for the form's suggestions.
    public var groups: [String]
    public var sources: Sources

    public init(reminders: [Reminder] = [], groups: [String] = [], sources: Sources = Sources()) {
        self.reminders = reminders
        self.groups = groups
        self.sources = sources
    }
}

/// `GET /reminders/{id}` and every reminder write.
public struct ReminderResponse: Codable, Hashable, Sendable {
    public var reminder: Reminder

    public init(reminder: Reminder) {
        self.reminder = reminder
    }
}

/// `POST /reminders`, `PUT /reminders/{id}`. A `nil` field is left out of the body.
public struct ReminderForm: Codable, Hashable, Sendable {
    public var title: String
    public var on: String
    public var until: String?
    public var every: String?
    public var times: [String]?
    public var group: String?
    public var details: String?
    public var space: Space?

    public init(
        title: String, on: String, until: String? = nil, every: String? = nil, times: [String]? = nil,
        group: String? = nil, details: String? = nil, space: Space? = nil
    ) {
        self.title = title
        self.on = on
        self.until = until
        self.every = every
        self.times = times
        self.group = group
        self.details = details
        self.space = space
    }

    public init(_ reminder: Reminder) {
        self.init(
            title: reminder.title, on: reminder.on, until: reminder.until, every: reminder.every,
            times: reminder.times, group: reminder.group, details: reminder.details, space: reminder.space)
    }
}

/// `POST /reminders/{id}/done`: `stop` ends a repeating reminder for good.
public struct ReminderDone: Codable, Hashable, Sendable {
    public var stop: Bool

    public init(stop: Bool = false) {
        self.stop = stop
    }
}

/// `POST /reminders/{id}/snooze`: the new `on`.
public struct ReminderSnooze: Codable, Hashable, Sendable {
    public var on: String

    public init(on: String) {
        self.on = on
    }

    public init(_ moment: LocalMoment) {
        self.on = moment.description
    }
}

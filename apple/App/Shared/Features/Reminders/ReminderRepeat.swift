import Foundation
import HubCore

/// A reminder's `every` (docs/hub-api.md §6.1), read into what the form offers:
/// `day`, `weekday`, `month`, `N days`, or weekday names (`monday, thursday`).
/// A value this build does not understand is kept as it is and written back unchanged.
enum ReminderRepeat: Hashable, Sendable {
    case never
    case daily
    case weekdays
    /// Weekdays, 0 for Monday through 6 for Sunday.
    case weekly(Set<Int>)
    case monthly
    case everyDays(Int)
    case unknown(String)

    static let weekdayNames = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]

    init(every: String?) {
        guard let raw = every?.trimmingCharacters(in: .whitespaces), !raw.isEmpty else {
            self = .never
            return
        }
        let value = raw.lowercased()
        switch value {
        case "day", "daily", "1 day", "1 days": self = .daily
        case "weekday", "weekdays": self = .weekdays
        case "month", "monthly": self = .monthly
        default:
            if let match = value.wholeMatch(of: /(\d+)\s*days?/), let count = Int(match.output.1), count > 0 {
                self = count == 1 ? .daily : .everyDays(count)
                return
            }
            let names = value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            let days = names.compactMap(Self.weekday(named:))
            self = !days.isEmpty && days.count == names.count ? .weekly(Set(days)) : .unknown(raw)
        }
    }

    /// The value the API takes; `nil` for no repetition.
    var every: String? {
        switch self {
        case .never: nil
        case .daily: "day"
        case .weekdays: "weekday"
        case .monthly: "month"
        case .everyDays(let count): count == 1 ? "day" : "\(count) days"
        case .weekly(let days): days.sorted().map { Self.weekdayNames[$0] }.joined(separator: ", ")
        case .unknown(let raw): raw
        }
    }

    var repeats: Bool { self != .never }

    private static func weekday(named name: String) -> Int? {
        if let index = weekdayNames.firstIndex(of: name) { return index }
        return weekdayNames.firstIndex { $0.hasPrefix(name) && name.count >= 3 }
    }
}

/// What the reminder form edits (DESIGN §6.5), kept apart from the view so the sheet keeps the
/// draft when the Duo folds or unfolds (DESIGN §19.5) and the rules can be tested.
struct ReminderDraft: Equatable {
    enum RepeatChoice: Hashable {
        case never, daily, weekdays, startWeekday, monthly, custom, asIs
    }

    enum CustomMode: Hashable {
        case days, interval
    }

    enum Field: String, Hashable {
        case title, on, until, times, group, details
    }

    static let titleLimit = 200
    static let groupLimit = 80
    static let detailsLimit = 4000

    var title = ""
    var start: LocalDay
    var hasTime = false
    var time = LocalTime(hour: 9, minute: 0)
    var choice: RepeatChoice = .never
    var customMode: CustomMode = .days
    var customDays: Set<Int> = []
    var interval = 2
    var times: [LocalTime] = []
    var hasUntil = false
    var until: LocalDay
    var space: Space
    var group = ""
    var details = ""
    /// The `every` of an existing reminder that the form cannot show, kept as it is.
    var unknownEvery: String?
    /// Read-only on the device: preserved on save by the server.
    var folder: String?
    var machine: String?

    init(today: LocalDay, space: Space) {
        start = today
        until = today
        self.space = space
    }

    init(_ reminder: Reminder, today: LocalDay) {
        let moment = reminder.onMoment
        start = moment?.day ?? today
        until = reminder.untilDay ?? start
        hasUntil = reminder.untilDay != nil
        space = reminder.space
        title = reminder.title
        details = reminder.details
        group = reminder.group ?? ""
        folder = reminder.where
        machine = reminder.machine
        if let time = moment?.time {
            hasTime = true
            self.time = time
        }
        times = reminder.localTimes
        apply(ReminderRepeat(every: reminder.every))
    }

    /// The repetition the choices stand for.
    var repetition: ReminderRepeat {
        switch choice {
        case .never: .never
        case .daily: .daily
        case .weekdays: .weekdays
        case .startWeekday: .weekly([start.weekdayFromMonday])
        case .monthly: .monthly
        case .custom:
            switch customMode {
            case .days: customDays.isEmpty ? .weekly([start.weekdayFromMonday]) : .weekly(customDays)
            case .interval: .everyDays(max(interval, 2))
            }
        case .asIs: unknownEvery.map(ReminderRepeat.unknown) ?? .never
        }
    }

    var repeats: Bool { repetition.repeats }

    mutating func apply(_ repetition: ReminderRepeat) {
        switch repetition {
        case .never: choice = .never
        case .daily: choice = .daily
        case .weekdays: choice = .weekdays
        case .monthly: choice = .monthly
        case .weekly(let days):
            if days == [start.weekdayFromMonday] {
                choice = .startWeekday
            } else {
                choice = .custom
                customMode = .days
            }
            customDays = days
        case .everyDays(let count):
            choice = .custom
            customMode = .interval
            interval = count
        case .unknown(let raw):
            choice = .asIs
            unknownEvery = raw
        }
    }

    var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// The checks of DESIGN §6.5, before anything is sent.
    var problems: [Field: String] {
        var found: [Field: String] = [:]
        if trimmedTitle.isEmpty { found[.title] = RemindersCopy.string("reminders.form.title.error") }
        if hasUntil, until < start { found[.until] = RemindersCopy.string("reminders.form.until.error") }
        return found
    }

    var onText: String {
        hasTime ? LocalMoment(day: start, time: time).description : start.description
    }

    /// The body of `POST /reminders` and `PUT /reminders/{id}`.
    var form: ReminderForm {
        let every = repetition.every
        let cleanTimes = Array(Set(times)).sorted().map(\.description)
        let trimmedGroup = group.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedDetails = details.trimmingCharacters(in: .whitespacesAndNewlines)
        return ReminderForm(
            title: String(trimmedTitle.prefix(Self.titleLimit)),
            on: onText,
            until: hasUntil ? until.description : nil,
            every: every,
            times: every != nil && !cleanTimes.isEmpty ? cleanTimes : nil,
            group: trimmedGroup.isEmpty ? nil : String(trimmedGroup.prefix(Self.groupLimit)),
            details: String(trimmedDetails.prefix(Self.detailsLimit)),
            space: space)
    }
}

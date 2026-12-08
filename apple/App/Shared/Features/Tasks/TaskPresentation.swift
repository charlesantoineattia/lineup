import Foundation
import HubCore
import HubDesign

/// The words of Tâches de l’assistant (`Tasks.xcstrings`).
enum TasksCopy {
    static func string(_ key: String.LocalizationValue) -> String {
        String(localized: key, table: "Tasks", bundle: Bundle.main.inAppLanguage, locale: .hub)
    }

    static func toast(_ change: TasksStore.Change) -> String {
        switch change {
        case .skip: string("tasks.toast.skipped")
        case .cancel: string("tasks.toast.canceled")
        case .move(let space): string("tasks.toast.moved \(SpaceKind(rawValue: space.rawValue)?.name ?? space.rawValue)")
        }
    }

    static func toastSymbol(_ change: TasksStore.Change) -> String {
        switch change {
        case .skip: "forward.end"
        case .cancel: "xmark"
        case .move: "arrow.right.arrow.left"
        }
    }

    static func outboxLabel(_ change: TasksStore.Change, title: String) -> String {
        switch change {
        case .skip: string("tasks.outbox.skip \(title)")
        case .cancel: string("tasks.outbox.cancel \(title)")
        case .move: string("tasks.outbox.move \(title)")
        }
    }

    static func moveTitle(to space: Space) -> String {
        space == .pro ? string("tasks.action.move_pro") : string("tasks.action.move_perso")
    }

    private static let weekdays: [String: Int] = [
        "monday": 1, "tuesday": 2, "wednesday": 3, "thursday": 4, "friday": 5, "saturday": 6, "sunday": 7,
    ]

    /// "chaque jour", "en semaine", "chaque mois", "tous les 3 jours", "chaque lundi et jeudi";
    /// a value this build does not know is shown as written.
    static func repeatLabel(_ every: String) -> String {
        let value = every.trimmingCharacters(in: .whitespaces).lowercased()
        switch value {
        case "day": return string("tasks.repeat.day")
        case "weekday": return string("tasks.repeat.weekday")
        case "month": return string("tasks.repeat.month")
        default: break
        }
        let pieces = value.split(separator: " ")
        if pieces.count == 2, let count = Int(pieces[0]), pieces[1].hasPrefix("day") {
            return string("tasks.repeat.days \(count)")
        }
        let days = value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        let numbers = days.compactMap { weekdays[$0] }
        guard !numbers.isEmpty, numbers.count == days.count else { return every }
        let names = numbers.sorted().map { number in
            let key: String = "tasks.weekday.\(number)"
            return String(localized: String.LocalizationValue(key), table: "Tasks", bundle: Bundle.main.inAppLanguage, locale: .hub)
        }
        let list = names.formatted(.list(type: .and).locale(.hub))
        return string("tasks.repeat.weekdays \(list)")
    }
}

enum TaskSection: String, CaseIterable, Identifiable {
    case today
    case later
    case past

    var id: String { rawValue }

    var title: String {
        switch self {
        case .today: TasksCopy.string("tasks.section.today")
        case .later: TasksCopy.string("tasks.section.later")
        case .past: TasksCopy.string("tasks.section.past")
        }
    }
}

/// A task as the list shows it: under its digest when it is folded into one shown nearby.
struct TaskLine: Identifiable, Hashable {
    let task: AssistantTask
    /// Drawn under its digest, one step in.
    let isNested: Bool
    var id: String { task.id }
}

extension AssistantTask {
    /// The moment of its next run, else its start.
    var runMoment: LocalMoment? { nextMoment ?? onMoment }

    var skippedToday: Bool { repeats && done == NoteDates.today.description }

    func section(today: LocalDay = NoteDates.today) -> TaskSection {
        if state == .past { return .past }
        if skippedToday { return .today }
        if state == .due && !repeats { return .today }
        // Data older than the day: a one-off dated before today is overdue, not ahead.
        if isOverdue(today: today) { return .today }
        return runMoment?.day == today ? .today : .later
    }

    /// A one-off whose day has passed and that nothing has closed yet.
    func isOverdue(today: LocalDay = NoteDates.today) -> Bool {
        guard state != .past, !repeats, let day = onMoment?.day else { return false }
        return day < today
    }

    /// The time it runs at: its times, else the time of `on`.
    var timeText: String? {
        if let times, !times.isEmpty {
            return times.compactMap { LocalTime($0).map(Formatters.time) }.joined(separator: ", ")
        }
        return onMoment?.time.map(Formatters.time)
    }

    /// "chaque jour · prochaine : demain", or the day of a one-off. A task closed here says
    /// "annulée", one the server closed "terminée".
    func contextWords(today: LocalDay = NoteDates.today, canceledHere: Bool = false) -> [String] {
        var words: [String] = []
        if state == .past {
            if let closed = NoteDates.moment(closed, today: today) {
                words.append(canceledHere ? TasksCopy.string("tasks.row.canceled \(closed)") : TasksCopy.string("tasks.row.closed \(closed)"))
            }
            if let every { words.append(TasksCopy.repeatLabel(every)) }
            return words
        }
        if let every {
            words.append(TasksCopy.repeatLabel(every))
            if skippedToday {
                words.append(TasksCopy.string("tasks.row.skipped_today"))
            }
            if let next = nextWord(today: today) {
                words.append(next)
            }
        } else if let day = onMoment?.day {
            words.append(isOverdue(today: today)
                ? TasksCopy.string("tasks.row.overdue \(NoteDates.day(day, today: today))")
                : NoteDates.day(day, today: today))
        }
        if let until, let day = LocalDay(until.prefix(10)) {
            words.append(TasksCopy.string("tasks.row.until \(Formatters.dayAndMonth(day, today: today))"))
        }
        return words
    }

    /// The next run without what the row already says: the trailing time gives the hour of a
    /// task that runs once a day, and the section says "Aujourd'hui". A next run before today
    /// only means the data is old (the stale banner says so): it is left out.
    private func nextWord(today: LocalDay) -> String? {
        guard let moment = nextMoment, moment.day >= today else { return nil }
        let trailingGivesTime = timeText != nil && (times?.count ?? 1) <= 1
        guard trailingGivesTime else {
            return NoteDates.moment(next, today: today).map { TasksCopy.string("tasks.row.next \($0)") }
        }
        if moment.day == today { return nil }
        return TasksCopy.string("tasks.row.next \(NoteDates.day(moment.day, today: today))")
    }
}

extension [AssistantTask] {
    /// A section's tasks by next run; tasks folded into a digest of the same section follow it.
    func lines(in section: TaskSection, today: LocalDay = NoteDates.today) -> [TaskLine] {
        let tasks = filter { $0.section(today: today) == section }
            .sorted { lhs, rhs in
                if section == .past { return (lhs.closed ?? "") > (rhs.closed ?? "") }
                switch (lhs.runMoment, rhs.runMoment) {
                case let (l?, r?) where l != r: return l < r
                case (nil, _?): return false
                case (_?, nil): return true
                default: return lhs.title < rhs.title
                }
            }
        let ids = Set(tasks.map(\.id))
        var lines: [TaskLine] = []
        for task in tasks {
            if let digest = task.foldedInto, ids.contains(digest) { continue }
            lines.append(TaskLine(task: task, isNested: false))
            for folded in tasks where folded.foldedInto == task.id {
                lines.append(TaskLine(task: folded, isNested: true))
            }
        }
        return lines
    }

    var mixesSpaces: Bool { Set(map(\.space)).count > 1 }
}

import Foundation
import HubAPI
import HubCore
import HubDesign

/// The words of Rappels (`Reminders.xcstrings`, owned by A10).
enum RemindersCopy {
    static func string(_ key: String.LocalizationValue) -> String {
        String(localized: key, table: "Reminders", bundle: Bundle.main.inAppLanguage, locale: .hub)
    }

    static var title: String { string("reminders.title") }
    static var new: String { string("reminders.new") }

    /// "Rappel « Appeler le comptable »", the outbox label of a write (ARCHITECTURE §5).
    static func outboxLabel(_ reminder: String) -> String { string("reminders.outbox.label \(reminder)") }
}

/// How a reminder's dates, times and repetition read in French (DESIGN §6.5): "ven. · 9 h 00",
/// "chaque lundi et jeudi", "jusqu'au 5 déc.", "prochain : demain 9 h 00".
struct ReminderText {
    let today: LocalDay

    init(today: LocalDay = LocalDay.today(now: HubClock.now)) {
        self.today = today
    }

    /// A repeating reminder marked done today: checked until its next time.
    func isDoneToday(_ reminder: Reminder) -> Bool {
        reminder.repeats && reminder.state != .past && reminder.doneDay == today
    }

    /// "aujourd'hui", "demain", "hier", "ven." within the coming week, else "5 déc." (with the
    /// year outside this one).
    func day(_ day: LocalDay) -> String {
        let offset = today.days(until: day)
        switch offset {
        case 0: return RemindersCopy.string("reminders.day.today")
        case 1: return RemindersCopy.string("reminders.day.tomorrow")
        case -1: return RemindersCopy.string("reminders.day.yesterday")
        case 2...6: return Self.format(day, .dateTime.weekday(.abbreviated))
        default: return Formatters.dayAndMonth(day, today: today)
        }
    }

    /// "jeudi 26 novembre", for the detail's start line.
    func longDay(_ day: LocalDay) -> String {
        let style = Date.FormatStyle.dateTime.weekday(.wide).day().month(.wide)
        return Self.format(day, day.year == today.year ? style : style.year())
    }

    func time(_ time: LocalTime) -> String { Formatters.time(time) }

    /// "demain 9 h 00", or the day alone.
    func moment(_ moment: LocalMoment) -> String {
        guard let time = moment.time else { return day(moment.day) }
        return "\(day(moment.day)) \(self.time(time))"
    }

    /// "8 h 00 et 20 h 00".
    func times(_ times: [LocalTime]) -> String {
        times.sorted().map(time).formatted(.list(type: .and).locale(.hub))
    }

    /// "chaque jour", "en semaine", "chaque lundi et jeudi", "tous les 3 jours", or the raw value.
    func repetition(_ repetition: ReminderRepeat) -> String? {
        switch repetition {
        case .never: return nil
        case .daily: return RemindersCopy.string("reminders.repeat.day")
        case .weekdays: return RemindersCopy.string("reminders.repeat.weekday")
        case .monthly: return RemindersCopy.string("reminders.repeat.month")
        case .everyDays(let count): return RemindersCopy.string("reminders.repeat.every_days \(count)")
        case .weekly(let days):
            let names = days.sorted().map(Self.weekdayName).formatted(.list(type: .and).locale(.hub))
            return RemindersCopy.string("reminders.repeat.weekly \(names)")
        case .unknown(let raw): return raw
        }
    }

    /// The pieces of a row's context line, in order.
    func context(for reminder: Reminder) -> [String] {
        var parts: [String] = []
        let repetition = ReminderRepeat(every: reminder.every)
        switch reminder.state {
        case .past:
            if let closed = reminder.closedMoment { parts.append(closedText(closed.day)) }
            if let text = self.repetition(repetition) { parts.append(text) }
            return parts
        case .expired:
            if let until = reminder.untilDay {
                parts.append(RemindersCopy.string("reminders.context.expired \(Formatters.dayAndMonth(until, today: today))"))
            }
            if let text = self.repetition(repetition) { parts.append(text) }
            return parts
        default:
            break
        }
        if repetition.repeats {
            // The first part of a due row takes the "needs you" tone: a repetition rule is no state.
            if reminder.state == .due { parts.append(RemindersCopy.string("reminders.context.due")) }
            if let text = self.repetition(repetition) { parts.append(text) }
            // "prochain : …" says more than the list of times, and two lines may cut the end of
            // the line: it comes right after the rule, and the times stay in the detail.
            if let next = reminder.nextMoment {
                parts.append(RemindersCopy.string("reminders.context.next \(moment(next))"))
            } else if !reminder.localTimes.isEmpty {
                parts.append(times(reminder.localTimes))
            } else if let time = reminder.onMoment?.time {
                parts.append(self.time(time))
            }
            if reminder.doneDay == today { parts.append(RemindersCopy.string("reminders.context.done_today")) }
            if let until = reminder.untilDay { parts.append(untilText(until)) }
        } else if let on = reminder.onMoment {
            parts.append(day(on.day))
            if let time = on.time { parts.append(self.time(time)) }
            if let until = reminder.untilDay { parts.append(untilText(until)) }
        }
        return parts
    }

    /// "Demain" of "Reporter", at the reminder's own time.
    func tomorrow(keeping reminder: Reminder) -> LocalMoment {
        LocalMoment(day: today.adding(days: 1), time: reminder.onMoment?.time)
    }

    /// "Lundi prochain" (a week from today when today is a Monday), at the reminder's own time.
    func nextMonday(keeping reminder: Reminder) -> LocalMoment {
        LocalMoment(day: today.adding(days: 7 - today.weekdayFromMonday), time: reminder.onMoment?.time)
    }

    func untilText(_ day: LocalDay) -> String {
        RemindersCopy.string("reminders.context.until \(Formatters.dayAndMonth(day, today: today))")
    }

    /// "terminé aujourd'hui", "terminé hier", "terminé le 24 nov.".
    func closedText(_ day: LocalDay) -> String {
        let offset = today.days(until: day)
        if offset == 0 || offset == -1 {
            return RemindersCopy.string("reminders.context.closed.relative \(self.day(day))")
        }
        return RemindersCopy.string("reminders.context.closed.on \(Formatters.dayAndMonth(day, today: today))")
    }

    /// "lundi", from the French calendar.
    static func weekdayName(_ index: Int) -> String {
        let symbols = Calendar.hub.weekdaySymbols
        return symbols[(index + 1) % 7]
    }

    /// "L", "M", "M", "J", "V", "S", "D".
    static func weekdayLetter(_ index: Int) -> String {
        let symbols = Calendar.hub.veryShortWeekdaySymbols
        return symbols[(index + 1) % 7]
    }

    private static func format(_ day: LocalDay, _ style: Date.FormatStyle) -> String {
        var style = style
        style.locale = .hub
        style.timeZone = .gmt
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        style.calendar = calendar
        return day.noon(in: .gmt).formatted(style)
    }
}

/// The French message of a failed write or load (DESIGN §10), from `ErrorCopy`.
enum RemindersErrors {
    static func errorCase(_ error: APIError, lastSync: Date? = nil) -> ErrorCase {
        switch error {
        case .unauthorized, .notPaired: .unauthorized
        case .notFound: .notFound
        case .runsByItself: .runsByItself
        case .hostUnreachable: .hostUnreachable
        case .hostRefused(let detail): .hostRefused(detail: detail)
        case .nameTaken: .nameTaken
        case .changedElsewhere: .changedElsewhere
        case .tooLarge: .tooLarge
        case .invalid(let field, let detail): .invalid(field: field, detail: fieldMessage(field) ?? detail)
        case .rateLimited: .rateLimited
        case .upstream: .upstream(dataFrom: lastSync)
        case .offline: .offline
        case .timedOut, .server, .disabled: .server(lastSync: lastSync)
        default: .unknown
        }
    }

    static func message(_ error: APIError, lastSync: Date? = nil) -> String {
        ErrorCopy.message(for: errorCase(error, lastSync: lastSync), now: HubClock.now)
    }

    /// The server's `detail` is English; the form shows its own words for the fields it knows.
    static func fieldMessage(_ field: String?) -> String? {
        switch field {
        case "title": RemindersCopy.string("reminders.form.title.error")
        case "on": RemindersCopy.string("reminders.form.start.error")
        case "until": RemindersCopy.string("reminders.form.until.error")
        case "times", "every": RemindersCopy.string("reminders.form.repeat.error")
        case nil: RemindersCopy.string("reminders.detail.read_only")
        default: nil
        }
    }
}

import Foundation

/// The sentence that opens Aujourd'hui (DESIGN §5), the same on the small widget and in the
/// menu bar popover: "Rien ne t'attend.", "Une chose t'attend.", "3 choses t'attendent.", and
/// when nothing waits, when the app last checked and the next reminder.
public struct TodaySentence: Hashable, Sendable {
    public let count: Int
    public let headline: String
    /// Only when nothing waits: "Dernière vérification à 14:32. Prochain rappel demain à 9 h."
    public let detail: String?

    public init(count: Int, checkedAt: Date?, nextReminder: Date?, now: Date = HubClock.now, timeZone: TimeZone = .current) {
        self.count = max(0, count)
        headline = self.count == 0
            ? TodayText.string("today.sentence.none")
            : TodayText.string("today.sentence.count \(self.count)")
        guard self.count == 0 else {
            detail = nil
            return
        }
        var lines: [String] = []
        if let checkedAt {
            lines.append(TodayText.string("today.sentence.checked \(TodayText.clock(checkedAt, in: timeZone))"))
        }
        if let nextReminder, nextReminder > now {
            lines.append(TodayText.string("today.sentence.next_reminder \(Self.when(nextReminder, now: now, timeZone: timeZone))"))
        }
        detail = lines.isEmpty ? nil : lines.joined(separator: " ")
    }

    /// The sentence of an overview: its "À traiter" count, the time it was checked, and the next
    /// reminder. The overview only lists the reminders of later today, so `upcoming` (the next
    /// one of the reminders list, tomorrow or later) speaks when today has none. Only the rows of
    /// `scope` count: a Tout overview can stand in for Pro or Perso while theirs loads.
    public init(
        _ overview: Overview, scope: Scope = .all, checkedAt: Date?, upcoming: Date? = nil, now: Date = HubClock.now,
        timeZone: TimeZone = .current
    ) {
        var today = overview.today
        today.remindersLater = today.remindersLater.inScope(scope)
        self.init(
            count: overview.attention.inScope(scope).count, checkedAt: checkedAt,
            nextReminder: today.nextReminder(after: now, in: timeZone) ?? upcoming, now: now, timeZone: timeZone)
    }

    /// "aujourd'hui à 17 h 30", "demain à 9 h", "lundi à 9 h", "le 3 déc. à 9 h".
    public static func when(_ date: Date, now: Date, timeZone: TimeZone) -> String {
        let today = LocalDay(now, in: timeZone)
        let day = LocalDay(date, in: timeZone)
        let time = TodayText.time(LocalTime(date, in: timeZone))
        let gap = today.days(until: day)
        if (0...6).contains(gap) {
            return TodayText.string("today.when.day \(TodayText.relativeDay(day, today: today)) \(time)")
        }
        return TodayText.string("today.when.date \(Formatters.dayAndMonth(day, today: today)) \(time)")
    }
}

extension TodayBlock {
    /// The first reminder of "plus tard aujourd'hui" still ahead of `now`.
    public func nextReminder(after now: Date, in timeZone: TimeZone) -> Date? {
        remindersLater
            .compactMap { ($0.nextMoment ?? $0.onMoment)?.date(in: timeZone) }
            .filter { $0 > now }
            .min()
    }
}

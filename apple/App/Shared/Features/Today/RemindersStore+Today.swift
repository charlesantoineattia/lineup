import Foundation
import HubCore

/// What Aujourd'hui reads from Rappels (A10's store): the next reminder for the sentence when
/// today has none left, and whether a reminder repeats, for "Fait pour aujourd'hui" and "Arrêter".
extension RemindersStore {
    func nextUpcoming(after now: Date, in scope: Scope, timeZone: TimeZone = .current) -> Date? {
        (state.value?.reminders ?? [])
            .filter { scope.contains($0.space) && ($0.state == .later || $0.state == .due) }
            .compactMap { ($0.nextMoment ?? $0.onMoment)?.date(in: timeZone) }
            .filter { $0 > now }
            .min()
    }

    /// The reminder behind a row of Aujourd'hui: the overview's own copy (later today) first,
    /// then this store's list.
    func todayReminder(for item: AttentionItem, in overview: Overview?) -> Reminder? {
        guard item.kind == .reminder else { return nil }
        return overview?.today.remindersLater.first { $0.id == item.itemID } ?? reminder(id: item.itemID)
    }

    /// Whether the row's reminder repeats; nil while neither source knows it.
    func todayRepeats(_ item: AttentionItem, in overview: Overview?) -> Bool? {
        todayReminder(for: item, in: overview)?.repeats
    }

    /// The row's reminder's own hour, which "Reporter" keeps.
    func todayTime(_ item: AttentionItem, in overview: Overview?) -> LocalTime? {
        todayReminder(for: item, in: overview).flatMap { ($0.nextMoment ?? $0.onMoment)?.time }
    }
}

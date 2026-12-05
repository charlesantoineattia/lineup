import HubCore
import XCTest

@testable import Lineup

/// Table tests of the rules of Rappels kept apart from the views: `every`, the form's draft,
/// the list's sections and the optimistic writes. The store's flows are in `RemindersLogicTests`.
@MainActor
final class RemindersRulesTests: XCTestCase {
    private let today = LocalDay(year: 2026, month: 11, day: 26)
    private var now: Date { LocalMoment(day: today, time: LocalTime(hour: 15, minute: 30)).date(in: .current)! }

    // MARK: ReminderRepeat

    func testRepeatParsing() {
        let cases: [(String?, ReminderRepeat)] = [
            (nil, .never),
            ("", .never),
            ("  ", .never),
            ("day", .daily),
            ("Daily", .daily),
            ("1 day", .daily),
            ("weekday", .weekdays),
            ("weekdays", .weekdays),
            ("month", .monthly),
            ("3 days", .everyDays(3)),
            ("10days", .everyDays(10)),
            ("monday", .weekly([0])),
            ("monday, thursday", .weekly([0, 3])),
            ("Sun,mon", .weekly([6, 0])),
            ("tue, fri, sat", .weekly([1, 4, 5])),
            ("0 days", .unknown("0 days")),
            ("monday, someday", .unknown("monday, someday")),
            ("every other week", .unknown("every other week")),
        ]
        for (raw, expected) in cases {
            XCTAssertEqual(ReminderRepeat(every: raw), expected, "every: \(raw ?? "nil")")
        }
    }

    func testRepeatWritesBack() {
        let cases: [(ReminderRepeat, String?)] = [
            (.never, nil),
            (.daily, "day"),
            (.weekdays, "weekday"),
            (.monthly, "month"),
            (.everyDays(1), "day"),
            (.everyDays(4), "4 days"),
            (.weekly([3, 0]), "monday, thursday"),
            (.unknown("Every Other Week"), "Every Other Week"),
        ]
        for (repetition, expected) in cases {
            XCTAssertEqual(repetition.every, expected, "\(repetition)")
        }
        for raw in ["day", "weekday", "month", "5 days", "monday, wednesday, friday", "fortnightly"] {
            XCTAssertEqual(ReminderRepeat(every: ReminderRepeat(every: raw).every), ReminderRepeat(every: raw), raw)
        }
    }

    // MARK: ReminderDraft

    func testDraftFromReminderAndBack() {
        let reminder = Reminder(
            id: "a", space: .pro, title: "  Point d'équipe ", on: "2026-11-23 09:15", until: "2026-12-18",
            every: "monday, thursday", times: ["14:00", "09:15", "14:00"], group: " Boulot ", where: "dev/shop-api",
            details: " Ordre du jour ")
        let draft = ReminderDraft(reminder, today: today)
        XCTAssertEqual(draft.start, LocalDay(year: 2026, month: 11, day: 23))
        XCTAssertTrue(draft.hasTime)
        XCTAssertEqual(draft.time, LocalTime(hour: 9, minute: 15))
        XCTAssertEqual(draft.choice, .custom)
        XCTAssertEqual(draft.customDays, [0, 3])
        XCTAssertTrue(draft.hasUntil)
        XCTAssertEqual(draft.folder, "dev/shop-api")

        let form = draft.form
        XCTAssertEqual(form.title, "Point d'équipe")
        XCTAssertEqual(form.on, "2026-11-23 09:15")
        XCTAssertEqual(form.until, "2026-12-18")
        XCTAssertEqual(form.every, "monday, thursday")
        XCTAssertEqual(form.times, ["09:15", "14:00"])
        XCTAssertEqual(form.group, "Boulot")
        XCTAssertEqual(form.details, "Ordre du jour")
        XCTAssertEqual(form.space, .pro)
    }

    func testDraftChoices() {
        var draft = ReminderDraft(today: today, space: .perso)
        XCTAssertEqual(draft.form.on, "2026-11-26")
        XCTAssertNil(draft.form.every)
        XCTAssertNil(draft.form.until)

        draft.choice = .startWeekday
        XCTAssertEqual(draft.form.every, "thursday")
        draft.choice = .custom
        draft.customMode = .interval
        draft.interval = 1
        XCTAssertEqual(draft.form.every, "2 days", "an interval is at least two days")
        draft.times = [LocalTime(hour: 8, minute: 0)]
        XCTAssertEqual(draft.form.times, ["08:00"])
        draft.choice = .never
        XCTAssertNil(draft.form.times, "times only go with a repetition")

        let kept = ReminderDraft(Reminder(id: "b", title: "x", on: "2026-11-26", every: "fortnightly"), today: today)
        XCTAssertEqual(kept.choice, .asIs)
        XCTAssertEqual(kept.form.every, "fortnightly")

        let sameDay = ReminderDraft(Reminder(id: "c", title: "x", on: "2026-11-26", every: "thursday"), today: today)
        XCTAssertEqual(sameDay.choice, .startWeekday)
    }

    func testDraftProblems() {
        var draft = ReminderDraft(today: today, space: .perso)
        XCTAssertEqual(Set(draft.problems.keys), [.title])
        draft.title = "   "
        XCTAssertEqual(Set(draft.problems.keys), [.title])
        draft.title = "Appeler"
        XCTAssertTrue(draft.problems.isEmpty)
        draft.hasUntil = true
        draft.until = today.adding(days: -1)
        XCTAssertEqual(Set(draft.problems.keys), [.until])
        draft.until = today
        XCTAssertTrue(draft.problems.isEmpty)
        draft.title = String(repeating: "a", count: ReminderDraft.titleLimit + 20)
        XCTAssertEqual(draft.form.title.count, ReminderDraft.titleLimit)
    }

    // MARK: ReminderSections

    func testSectionsGroupingAndOrder() {
        let reminders = [
            Reminder(id: "later-b", state: .later, title: "B", on: "2026-11-28"),
            Reminder(id: "later-a", state: .later, title: "A", on: "2026-11-28"),
            Reminder(id: "due-folder", state: .due, title: "Déployer", on: "2026-11-26 09:00", where: "dev/shop-api"),
            Reminder(id: "due-general", state: .due, title: "Appeler", on: "2026-11-26 10:00"),
            Reminder(id: "due-group", state: .due, title: "Arroser", on: "2026-11-25", group: "Maison"),
            Reminder(id: "expired", state: .expired, title: "Vieux", on: "2026-10-01", until: "2026-10-31"),
            Reminder(id: "repeat", state: .later, title: "Vitamines", on: "2026-11-01", every: "day", next: "2026-11-27 08:00"),
            Reminder(id: "unknown", state: .unknown, title: "Inconnu", on: "2026-12-01"),
            Reminder(id: "past-old", state: .past, title: "Ancien", on: "2026-11-01", closed: "2026-11-02 10:00"),
            Reminder(id: "past-new", state: .past, title: "Récent", on: "2026-11-01", closed: "2026-11-24 10:00"),
        ]
        let sections = ReminderSections(reminders)
        XCTAssertEqual(sections.open.map(\.kind), [.now, .later, .expired])

        let now = sections.open[0]
        XCTAssertEqual(now.count, 3)
        XCTAssertEqual(now.groups.map(\.key), ["general", "group:maison", "folder:shop-api"], "Général first")
        XCTAssertEqual(now.groups.map(\.id), ["0-general", "0-group:maison", "0-folder:shop-api"])

        let later = sections.open[1]
        XCTAssertEqual(later.groups.flatMap(\.reminders).map(\.id), ["repeat", "later-a", "later-b", "unknown"])
        XCTAssertEqual(later.groups.first?.id, "1-general")

        XCTAssertEqual(sections.past.map(\.id), ["past-new", "past-old"], "latest closed first")
        XCTAssertTrue(ReminderSections([]).open.isEmpty)
    }

    func testGroupKeys() {
        XCTAssertEqual(ReminderSections.groupKey(Reminder(id: "a", title: "x", on: "", group: "Maison", where: "dev/a")).id, "group:maison")
        XCTAssertEqual(ReminderSections.groupKey(Reminder(id: "b", title: "x", on: "", group: "", where: "dev/a")).id, "folder:a")
        XCTAssertEqual(ReminderSections.groupKey(Reminder(id: "c", title: "x", on: "", machine: "mac")).id, "machine:mac")
        XCTAssertEqual(ReminderSections.groupKey(Reminder(id: "d", title: "x", on: "")).id, "general")
    }

    // MARK: RemindersStore.applying and timing

    func testApplyingDone() {
        let oneOff = Reminder(id: "a", state: .due, title: "x", on: "2026-11-26 09:00", next: "2026-11-26 09:00")
        let done = RemindersStore.applying(.done(stop: false), to: oneOff, now: now)
        XCTAssertEqual(done.state, .past)
        XCTAssertEqual(done.closed, "2026-11-26 15:30")
        XCTAssertNil(done.next)

        let repeating = Reminder(id: "b", state: .due, title: "x", on: "2026-11-01 08:00", every: "day")
        let today = RemindersStore.applying(.done(stop: false), to: repeating, now: now)
        XCTAssertEqual(today.state, .later)
        XCTAssertEqual(today.done, "2026-11-26")
        XCTAssertTrue(ReminderText(today: self.today).isDoneToday(today))
        XCTAssertFalse(ReminderText(today: self.today.adding(days: 1)).isDoneToday(today))
        XCTAssertFalse(ReminderText(today: self.today).isDoneToday(done), "a one-off is past, not done today")

        let stopped = RemindersStore.applying(.done(stop: true), to: repeating, now: now)
        XCTAssertEqual(stopped.state, .past)
        XCTAssertNotNil(stopped.closed)
    }

    func testApplyingSnoozeRestoreUpdate() {
        let reminder = Reminder(id: "a", state: .due, title: "x", on: "2026-11-26 09:00")
        let snoozed = RemindersStore.applying(.snooze("2026-11-27 09:00"), to: reminder, now: now)
        XCTAssertEqual(snoozed.on, "2026-11-27 09:00")
        XCTAssertEqual(snoozed.state, .later)
        XCTAssertNil(snoozed.next)
        let repeating = Reminder(id: "r", state: .due, title: "x", on: "2026-11-26 09:00", every: "day")
        XCTAssertEqual(RemindersStore.applying(.snooze("2026-11-27 09:00"), to: repeating, now: now).next, "2026-11-27 09:00")

        let past = Reminder(id: "b", state: .past, title: "x", on: "2026-11-20", closed: "2026-11-21 10:00")
        let restored = RemindersStore.applying(.restore, to: past, now: now)
        XCTAssertNil(restored.closed)
        XCTAssertEqual(restored.state, .due)

        let weekly = Reminder(id: "c", state: .later, title: "x", on: "2026-11-30", every: "monday", times: ["09:00"], done: "2026-11-23")
        let form = ReminderForm(title: "y", on: "2026-11-25", space: .pro)
        let updated = RemindersStore.applying(.update(form, rev: "r1"), to: weekly, now: now)
        XCTAssertEqual(updated.title, "y")
        XCTAssertNil(updated.every)
        XCTAssertNil(updated.times)
        XCTAssertNil(updated.done)
        XCTAssertEqual(updated.space, .pro)
        XCTAssertEqual(updated.state, .due)

        XCTAssertEqual(RemindersStore.applying(.delete, to: weekly, now: now), weekly)
    }

    func testTiming() {
        func state(on: String, until: String? = nil) -> ReminderState {
            RemindersStore.timing(of: Reminder(id: "t", title: "x", on: on, until: until), now: now)
        }
        XCTAssertEqual(state(on: "2026-11-26"), .due, "a bare day is its start")
        XCTAssertEqual(state(on: "2026-11-26 15:30"), .due)
        XCTAssertEqual(state(on: "2026-11-26 15:31"), .later)
        XCTAssertEqual(state(on: "2026-11-27"), .later)
        XCTAssertEqual(state(on: "2026-11-01", until: "2026-11-25"), .expired)
        XCTAssertEqual(state(on: "2026-11-01", until: "2026-11-26"), .due)
        XCTAssertEqual(state(on: "not a date"), .due)
    }
}

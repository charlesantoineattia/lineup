import Foundation
import HubAPI
import HubCore
import HubStore
import Observation

/// A reversible or one-tap write on a reminder (docs/hub-api.md §6.1).
enum ReminderWrite: Hashable, Sendable {
    case done(stop: Bool)
    /// The new `on`, `YYYY-MM-DD` or `YYYY-MM-DD HH:MM`.
    case snooze(String)
    case restore
    case delete
    /// An edit, a move to the other space; `rev` is sent as `If-Match` when given.
    case update(ReminderForm, rev: String?)
}

/// Rappels in both spaces; screens filter by space. Writes are optimistic: `stage` shows the
/// change at once (while the undo toast lives), `commit` sends it, `unstage` takes it back. A
/// write that cannot reach the server stays shown and waits in the outbox (ARCHITECTURE §4).
@Observable @MainActor
final class RemindersStore {
    enum Outcome: Sendable {
        case sent(Reminder?)
        case queued
    }

    private(set) var state: Loadable<RemindersResponse> = .empty
    /// When the shown list was last confirmed by the server, for "Hors ligne · données de 14:32".
    private(set) var checkedAt: Date?
    private(set) var isRefreshing = false
    /// Reminders shown as they will be once their staged or queued write lands.
    private(set) var overrides: [String: Reminder] = [:]
    /// Deleted, waiting for the toast or the outbox.
    private(set) var hidden: Set<String> = []
    /// Ids whose write waits in the outbox: their rows say "En attente d'envoi".
    private(set) var queued: Set<String> = []
    /// Reminders created while offline, until the outbox sends them.
    private(set) var created: [Reminder] = []
    /// Outbox labels of writes the hub refused once replayed, for "Échec de l'envoi"; the
    /// screens show them and call `acknowledgeFailures()`.
    private(set) var failedSends: [String] = []

    /// Outbox entry id → the reminder id it writes (`local-…` for a creation).
    private var entries: [String: String] = [:]
    /// Sent by the outbox, shown as written until a fresh list holds the server's copy.
    private var sent: Set<String> = []
    private var restoredFromOutbox = false

    private let repository: Repository

    init(repository: Repository) {
        self.repository = repository
    }

    /// Loads the list, and settles the writes the outbox has replayed since: a sent entry drops
    /// its optimistic values once the fresh list holds the server's copy, a refused one reverts.
    func refresh() async {
        isRefreshing = true
        defer { isRefreshing = false }
        await restoreFromOutbox()
        await settleOutbox()
        await repository.load(.reminders, Routes.Reminders.list(includePast: true), current: state) { value in
            if value.isFresh {
                self.forget(self.sent)
                self.sent = []
            }
            self.publish(value)
        }
    }

    func acknowledgeFailures() {
        failedSends = []
    }

    private func publish(_ value: Loadable<RemindersResponse>) {
        state = value
        if let at = value.fetchedAt { checkedAt = at }
    }

    // MARK: Outbox

    /// After a relaunch the optimistic values are gone but the outbox still holds the writes:
    /// their rows keep "En attente d'envoi", a queued delete stays hidden and a queued creation
    /// is shown from its body.
    private func restoreFromOutbox() async {
        guard !restoredFromOutbox else { return }
        restoredFromOutbox = true
        for entry in await repository.stores.outbox.pending where entries[entry.id] == nil {
            guard let id = Self.reminderID(of: entry) else { continue }
            entries[entry.id] = id
            queued.insert(id)
            if entry.method == .delete { hidden.insert(id) }
            if id.hasPrefix("local-"), let body = entry.body,
               let form = try? HubJSON.decoder().decode(ReminderForm.self, from: body),
               !created.contains(where: { $0.id == id }) {
                created.append(Self.localReminder(id: id, form: form, now: repository.now()))
            }
        }
    }

    /// Reverts the writes the hub refused; the ones it took lose their "En attente d'envoi"
    /// at once, and their optimistic values with the next fresh list (`sent`).
    private func settleOutbox() async {
        guard !entries.isEmpty else { return }
        let outbox = repository.stores.outbox
        let pending = Set(await outbox.pending.map(\.id))
        let failed = await outbox.failed.filter { entries[$0.id] != nil }
        for entry in failed {
            guard let id = entries.removeValue(forKey: entry.id) else { continue }
            revert(id)
            failedSends.append(entry.label)
        }
        for (entry, id) in entries where !pending.contains(entry) {
            entries[entry] = nil
            if !entries.values.contains(id) {
                queued.remove(id)
                sent.insert(id)
            }
        }
    }

    /// The server's list now has these reminders as written: their local values go.
    private func forget(_ ids: Set<String>) {
        for id in ids where !entries.values.contains(id) {
            overrides[id] = nil
            hidden.remove(id)
            queued.remove(id)
            created.removeAll { $0.id == id }
        }
    }

    private func revert(_ id: String) {
        forget([id])
    }

    private func track(_ entry: Outbox.Entry, for id: String) {
        entries[entry.id] = id
        queued.insert(id)
    }

    /// `/reminders/{id}…` gives the id; a creating `POST /reminders` its `local-<key>`.
    private static func reminderID(of entry: Outbox.Entry) -> String? {
        let parts = entry.path.split(separator: "/").map(String.init)
        guard parts.first == "reminders" else { return nil }
        if parts.count == 1 {
            guard entry.method == .post, let key = entry.idempotencyKey else { return nil }
            return "local-\(key)"
        }
        return parts[1].removingPercentEncoding ?? parts[1]
    }

    private static func localReminder(id: String, form: ReminderForm, now: Date) -> Reminder {
        var reminder = Reminder(
            id: id, space: form.space ?? .perso, title: form.title, on: form.on, until: form.until,
            every: form.every, times: form.times, group: form.group, details: form.details ?? "")
        reminder.state = timing(of: reminder, now: now)
        return reminder
    }

    /// A reminder created offline exists only on this device until the outbox sends it.
    static func isLocal(_ id: String) -> Bool { id.hasPrefix("local-") }

    // MARK: Reading

    /// Every reminder as the screens show it: the server's list with the staged changes on top.
    var reminders: [Reminder] {
        let base = state.value?.reminders ?? []
        let known = Set(base.map(\.id))
        return (base + created.filter { !known.contains($0.id) })
            .filter { !hidden.contains($0.id) }
            .map { overrides[$0.id] ?? $0 }
    }

    func reminder(id: String) -> Reminder? {
        guard !hidden.contains(id) else { return nil }
        if let override = overrides[id] { return override }
        return state.value?.reminders.first { $0.id == id } ?? created.first { $0.id == id }
    }

    var groups: [String] { state.value?.groups ?? [] }

    var notesSource: SourceFreshness? { state.value?.sources.notes }

    /// A `502` from the config repo makes the list read-only until it answers (DESIGN §10).
    var isReadOnly: Bool {
        if case .upstream = state.error { return true }
        return false
    }

    /// `GET /reminders/{id}`, for a deep link to a reminder the list does not hold yet.
    func load(id: String) async throws(APIError) -> Reminder {
        let reminder = try await repository.client.send(Routes.Reminders.get(id)).reminder
        patch(reminder)
        return reminder
    }

    // MARK: Writing

    /// Shows `write` applied to `reminder` right away.
    func stage(_ write: ReminderWrite, on reminder: Reminder, now: Date = HubClock.now) {
        if case .delete = write {
            hidden.insert(reminder.id)
        } else {
            overrides[reminder.id] = Self.applying(write, to: reminder, now: now)
        }
    }

    /// Takes a staged write back (the toast's "Annuler", or a failure).
    func unstage(_ id: String) {
        overrides[id] = nil
        hidden.remove(id)
    }

    /// Sends a staged write. On a failure the change is taken back and the error thrown; on a
    /// connectivity failure it stays shown and waits in the outbox.
    @discardableResult
    func commit(_ write: ReminderWrite, on reminder: Reminder) async throws(APIError) -> Outcome {
        let id = reminder.id
        let label = RemindersCopy.outboxLabel(reminder.title)
        if Self.isLocal(id) {
            // Deleting a reminder the outbox has not created yet abandons that creation;
            // nothing else can be sent for an id the server has never seen.
            guard case .delete = write else { unstage(id); throw .notFound }
            await abandonLocal(id)
            return .sent(nil)
        }
        do throws(APIError) {
            switch write {
            case .delete:
                switch try await repository.send(Routes.Reminders.delete(id), label: label) {
                case .sent:
                    remove(id)
                    await settleAfterSend()
                    return .sent(nil)
                case .queued(let entry):
                    track(entry, for: id)
                    return .queued
                }
            default:
                switch try await repository.send(endpoint(write, id: id), label: label) {
                case .sent(let response):
                    patch(response.reminder)
                    if !entries.values.contains(id) {
                        overrides[id] = nil
                        queued.remove(id)
                    }
                    await settleAfterSend()
                    return .sent(response.reminder)
                case .queued(let entry):
                    track(entry, for: id)
                    return .queued
                }
            }
        } catch {
            unstage(id)
            throw error
        }
    }

    /// Stages and sends at once, for writes with no undo toast (restore, move, edit).
    @discardableResult
    func perform(_ write: ReminderWrite, on reminder: Reminder) async throws(APIError) -> Outcome {
        stage(write, on: reminder)
        return try await commit(write, on: reminder)
    }

    /// `POST /reminders` with an idempotency key, so a retry from the outbox never duplicates.
    @discardableResult
    func create(_ form: ReminderForm, now: Date = HubClock.now) async throws(APIError) -> Outcome {
        let key = UUID().uuidString
        switch try await repository.send(Routes.Reminders.create(form, idempotencyKey: key), label: RemindersCopy.outboxLabel(form.title)) {
        case .sent(let response):
            insert(response.reminder)
            await settleAfterSend()
            return .sent(response.reminder)
        case .queued(let entry):
            let reminder = Self.localReminder(id: "local-\(key)", form: form, now: now)
            created.append(reminder)
            track(entry, for: reminder.id)
            return .queued
        }
    }

    /// A request went through, so the outbox may have been replayed meanwhile: when one of
    /// this store's entries has left it, the list is fetched again to settle them.
    private func settleAfterSend() async {
        guard !entries.isEmpty else { return }
        let pending = Set(await repository.stores.outbox.pending.map(\.id))
        if entries.keys.contains(where: { !pending.contains($0) }) { await refresh() }
    }

    private func abandonLocal(_ id: String) async {
        let outbox = repository.stores.outbox
        for (entry, owner) in entries where owner == id {
            try? await outbox.abandon(entry)
            entries[entry] = nil
        }
        remove(id)
    }

    // MARK: Helpers

    private func endpoint(_ write: ReminderWrite, id: String) -> Endpoint<ReminderResponse> {
        switch write {
        case .done(let stop): Routes.Reminders.done(id, stop: stop)
        case .snooze(let on): Routes.Reminders.snooze(id, until: on)
        case .restore: Routes.Reminders.restore(id)
        case .update(let form, let rev): Routes.Reminders.update(id, form, rev: rev)
        case .delete: preconditionFailure("delete has no reminder body")
        }
    }

    /// Replaces the reminder in the list with the server's copy.
    private func patch(_ reminder: Reminder) {
        mutateValue { response in
            if let index = response.reminders.firstIndex(where: { $0.id == reminder.id }) {
                response.reminders[index] = reminder
            } else {
                response.reminders.append(reminder)
            }
        }
    }

    private func insert(_ reminder: Reminder) {
        patch(reminder)
        if let group = reminder.group, !groups.contains(group) {
            mutateValue { $0.groups.append(group) }
        }
    }

    private func remove(_ id: String) {
        mutateValue { $0.reminders.removeAll { $0.id == id } }
        created.removeAll { $0.id == id }
        hidden.remove(id)
        queued.remove(id)
        overrides[id] = nil
    }

    private func mutateValue(_ change: (inout RemindersResponse) -> Void) {
        switch state {
        case .empty:
            var value = RemindersResponse()
            change(&value)
            state = .fresh(value, at: repository.now())
        case .cached(var value, let at):
            change(&value)
            state = .cached(value, at: at)
        case .fresh(var value, let at):
            change(&value)
            state = .fresh(value, at: at)
        case .failed(let error, let last):
            var value = last ?? RemindersResponse()
            change(&value)
            state = .failed(error, lastValue: value)
        }
    }

    /// What the server will answer, near enough to show before it does; its answer replaces it.
    static func applying(_ write: ReminderWrite, to reminder: Reminder, now: Date) -> Reminder {
        var result = reminder
        let today = LocalDay(now, in: .current)
        switch write {
        case .done(let stop):
            if reminder.repeats, !stop {
                result.done = today.description
                result.state = .later
            } else {
                result.state = .past
                result.closed = LocalMoment(day: today, time: LocalTime(now, in: .current)).description
                result.next = nil
            }
        case .snooze(let on):
            result.on = on
            result.next = reminder.repeats ? on : nil
            result.state = timing(of: result, now: now)
        case .restore:
            result.closed = nil
            result.state = timing(of: result, now: now)
        case .update(let form, _):
            result.title = form.title
            result.on = form.on
            result.until = form.until
            result.every = form.every
            result.times = form.every == nil ? nil : form.times
            if form.every == nil { result.done = nil }
            result.group = form.group
            result.details = form.details ?? ""
            if let space = form.space { result.space = space }
            if reminder.state != .past { result.state = timing(of: result, now: now) }
        case .delete:
            break
        }
        return result
    }

    /// `due` from `on` (a bare day is its start), `expired` after `until`, else `later`.
    static func timing(of reminder: Reminder, now: Date) -> ReminderState {
        let today = LocalDay(now, in: .current)
        if let until = reminder.untilDay, until < today { return .expired }
        guard let start = reminder.onMoment?.date(in: .current) else { return .due }
        return start <= now ? .due : .later
    }
}

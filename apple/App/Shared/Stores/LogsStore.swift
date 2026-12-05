import Foundation
import HubAPI
import HubCore
import HubStore
import Observation

/// Workout logs by week, for Historique, the programme's "Dernières séances" and the Sport home.
/// A13 owns this file; A14 sends the Bilan's log through `add(_:guideID:guideTitle:)`.
///
/// Writes are optimistic: the log shows at once, in every loaded week that holds its day, and a
/// write that cannot reach the server stays shown, marked, while it waits in the outbox.
@Observable @MainActor
final class LogsStore {
    /// `GET /logs` for one Monday-to-Sunday week, keyed by its Monday. `weeks` in each answer
    /// are the twelve latest weeks with sessions up to that Sunday (docs/hub-api.md §9.1).
    private(set) var weeks: [LocalDay: Loadable<LogsPeriod>] = [:]
    /// Logs waiting in the outbox, by the local id they show under.
    private(set) var queued: Set<String> = []
    /// The outbox entry each queued log waits on: once it leaves the outbox, the log is sent.
    private var queuedEntries: [String: String] = [:]
    /// Logs taken off the screen while their delete waits behind the undo toast.
    private(set) var hidden: Set<String> = []
    /// Logs deleted from this device, sent or queued.
    private var deleted: Set<String> = []
    /// "1 séance en attente d'envoi": the log writes in the outbox, from any launch.
    private(set) var pendingCount = 0
    private(set) var exerciseHistories: [String: Loadable<ExerciseHistory>] = [:]
    private var fetchedAt: [LocalDay: Date] = [:]
    private let repository: Repository

    init(repository: Repository) {
        self.repository = repository
    }

    enum SaveOutcome: Equatable {
        case saved(WorkoutLog)
        /// Offline: kept on the device and sent when the network returns.
        case queued(WorkoutLog)
        case failed(APIError)
    }

    func state(week start: LocalDay) -> Loadable<LogsPeriod> {
        weeks[start.weekStart] ?? .empty
    }

    func refresh(week day: LocalDay = HubClock.today(in: .current)) async {
        let start = day.weekStart
        let endpoint = Routes.Guides.logs(from: start.description, to: start.adding(days: 6).description)
        await repository.load(.logs(weekStart: start), endpoint, current: state(week: start)) {
            self.weeks[start] = $0
            if let at = $0.fetchedAt { self.fetchedAt[start] = at }
        }
        await refreshPending()
    }

    /// When a week was last fetched, kept through a failure for "données de 14:32".
    func fetched(week day: LocalDay) -> Date? { fetchedAt[day.weekStart] }

    // MARK: Reading

    /// The logs of the week that holds `day`, newest first, without those waiting to be deleted.
    func logs(inWeekOf day: LocalDay) -> [WorkoutLog]? {
        let start = day.weekStart
        return state(week: start).value.map { visible($0.logs.filter { $0.day >= start && $0.day <= start.adding(days: 6) }) }
    }

    func logs(on day: LocalDay) -> [WorkoutLog]? {
        logs(inWeekOf: day)?.filter { $0.day == day }
    }

    /// The latest weeks with sessions up to `day`, newest first: what the server said with the
    /// week of `day`, completed by the last nine weeks of `refreshRecent()`.
    func recentWeeks(before day: LocalDay) -> [WeekCount] {
        var counts: [LocalDay: Int] = [:]
        for week in (state(week: day).value?.weeks ?? []) + (recent.value?.weeks ?? []) where week.start <= day {
            counts[week.start] = max(counts[week.start] ?? 0, week.sessions)
        }
        return counts.filter { $0.value > 0 }.map { WeekCount(start: $0.key, sessions: $0.value) }.sorted { $0.start > $1.start }
    }

    /// The last nine weeks up to today, uncached: the Sport home's "latest session" of each
    /// programme and Historique's "Semaines précédentes" (one `GET /logs` holds 62 days at most).
    private(set) var recent: Loadable<LogsPeriod> = .empty

    func refreshRecent() async {
        let today = HubClock.today(in: .current)
        let endpoint = Routes.Guides.logs(from: today.adding(days: -62).description, to: today.description)
        await repository.load(endpoint, current: recent) { self.recent = $0 }
    }

    /// Every loaded log, newest first, each id once.
    var allLogs: [WorkoutLog] {
        var seen: Set<String> = []
        let periods = weeks.values.compactMap(\.value) + (recent.value.map { [$0] } ?? [])
        let all = periods.flatMap { $0.logs + ($0.latest.map { [$0] } ?? []) }
        return visible(all.filter { seen.insert($0.id).inserted })
    }

    func log(id: String) -> WorkoutLog? {
        allLogs.first { $0.id == id }
    }

    /// The latest log of a programme among what is loaded.
    func latest(guideID: String) -> WorkoutLog? {
        allLogs.first { $0.guideID == guideID }
    }

    func isQueued(_ id: String) -> Bool { queued.contains(id) }

    /// A day the log form asked the Historique already on screen to move to, after a save.
    struct Reveal: Equatable {
        let day: LocalDay
        let id = UUID()
    }

    private(set) var revealed: Reveal?

    func reveal(_ day: LocalDay) { revealed = Reveal(day: day) }

    /// A log that is not in a loaded week, with its programme when it still exists (`GET /logs/{id}`).
    func detail(_ id: String) async -> Result<LogDetail, APIError> {
        do {
            return .success(try await repository.client.send(Routes.Guides.log(id)))
        } catch {
            return .failure(error)
        }
    }

    /// What a list shows of `logs`: without those hidden behind the undo toast or deleted.
    func visible(_ logs: [WorkoutLog]) -> [WorkoutLog] {
        logs.filter { !hidden.contains($0.id) && !deleted.contains($0.id) }.sorted { $0.sortDate > $1.sortDate }
    }

    // MARK: Writing

    private static let localPrefix = "local-"
    private static var waitingToBeCreated: APIError { .invalid(field: nil, detail: SportCopy.string("sport.log.waiting")) }

    /// "Séance faite" or the Bilan: shown at once, then `POST /guides/{id}/logs`.
    func add(_ input: LogIn, guideID: String, guideTitle: String) async -> SaveOutcome {
        let local = WorkoutLog.optimistic(input, id: "\(Self.localPrefix)\(UUID().uuidString.lowercased())", guideID: guideID, guideTitle: guideTitle)
        insert(local)
        let endpoint = Routes.Guides.addLog(guide: guideID, input)
        do {
            switch try await repository.send(endpoint, label: SportCopy.outboxLabel(local.day)) {
            case .sent(let response):
                remove(local.id)
                insert(response.log)
                await refresh(week: response.log.day)
                return .saved(response.log)
            case .queued(let entry):
                queued.insert(local.id)
                queuedEntries[local.id] = entry.id
                await refreshPending()
                return .queued(local)
            }
        } catch {
            remove(local.id)
            return .failed(error)
        }
    }

    /// Saves an edited log, sent again in full (`PUT /logs/{id}`). `old` is the log as the form
    /// opened it, so a log outside the loaded weeks (an old one from a programme) saves too.
    func update(_ old: WorkoutLog, with input: LogIn) async -> SaveOutcome {
        guard !isWaitingToBeCreated(old.id) else { return .failed(Self.waitingToBeCreated) }
        let edited = WorkoutLog.optimistic(input, id: old.id, guideID: old.guideID, guideTitle: old.guideTitle, keeping: old)
        replace(old, with: edited)
        do {
            switch try await repository.send(Routes.Guides.updateLog(old.id, input), label: SportCopy.outboxLabel(edited.day)) {
            case .sent(let response):
                replace(edited, with: response.log)
                await refresh(week: response.log.day)
                if response.log.day.weekStart != old.day.weekStart { await refresh(week: old.day) }
                return .saved(response.log)
            case .queued(let entry):
                queued.insert(old.id)
                queuedEntries[old.id] = entry.id
                await refreshPending()
                return .queued(edited)
            }
        } catch {
            replace(edited, with: old)
            return .failed(error)
        }
    }

    /// Takes a log off the screen while the undo toast runs; `restore` puts it back.
    func hide(_ id: String) { hidden.insert(id) }

    func restore(_ id: String) { hidden.remove(id) }

    /// The write behind "Séance supprimée · Annuler", sent once the toast expires, whether or
    /// not a loaded week holds the log.
    func delete(_ log: WorkoutLog) async -> APIError? {
        let id = log.id
        guard !isWaitingToBeCreated(id) else {
            hidden.remove(id)
            return Self.waitingToBeCreated
        }
        do {
            switch try await repository.send(Routes.Guides.deleteLog(id), label: SportCopy.outboxLabel(log.day)) {
            case .sent:
                forget(id)
                await refresh(week: log.day)
            case .queued:
                forget(id)
                await refreshPending()
            }
            return nil
        } catch {
            hidden.remove(id)
            return error
        }
    }

    /// A log created on this device whose `POST` still waits in the outbox: it has no server id
    /// yet, so it cannot be edited or deleted until it is sent.
    func isWaitingToBeCreated(_ id: String) -> Bool {
        id.hasPrefix(Self.localPrefix) && queued.contains(id)
    }

    /// Whether a log was deleted from this device: kept out of every list, the programme's
    /// "Dernières séances" included, until the server's answers no longer hold it.
    func isDeleted(_ id: String) -> Bool { deleted.contains(id) }

    private func forget(_ id: String) {
        remove(id)
        deleted.insert(id)
        hidden.remove(id)
    }

    #if DEBUG
    /// A log shown as waiting in the outbox, for the screenshots of "En attente d'envoi": the
    /// mock cannot fail one route as offline from the command line.
    func showQueuedForScreenshots(_ input: LogIn, guideID: String, guideTitle: String) {
        let local = WorkoutLog.optimistic(input, id: "\(Self.localPrefix)\(UUID().uuidString.lowercased())", guideID: guideID, guideTitle: guideTitle)
        insert(local)
        queued.insert(local.id)
        pendingCount = 1
    }
    #endif

    /// Reads the outbox again: the pending count, the logs whose write left it (sent), and the
    /// logs created on this device before a relaunch that still wait there. Returns the sent ids.
    @discardableResult
    func refreshPending() async -> Set<String> {
        let pending = await repository.stores.outbox.pending.filter(Self.isLogWrite)
        pendingCount = pending.count
        let waiting = Set(pending.map(\.id))
        let sent = queued.filter { id in
            guard let entry = queuedEntries[id] else { return pending.isEmpty }
            return !waiting.contains(entry)
        }
        queued.subtract(sent)
        for id in sent { queuedEntries[id] = nil }
        restoreQueuedCreations(pending)
        return sent
    }

    /// When the scene comes back or the outbox may have been flushed: what was sent leaves the
    /// "en attente" state, and the weeks that held it are fetched again so a created log takes
    /// its server id (and can be edited or deleted).
    func syncWithOutbox() async {
        let before = pendingCount
        // Until the shell flushes on a network path, the scene coming back is the next chance.
        if before > 0 { _ = await repository.stores.outbox.flush(using: repository.client) }
        let sent = await refreshPending()
        guard !sent.isEmpty || pendingCount < before else { return }
        var starts = Set(sent.compactMap { log(id: $0)?.day.weekStart })
        for id in sent where id.hasPrefix(Self.localPrefix) { remove(id) }
        if starts.isEmpty { starts = Set(weeks.keys) }
        for start in starts { await refresh(week: start) }
        await refreshRecent()
    }

    /// Optimistic inserts live in memory only: after a relaunch, a `POST` still in the outbox is
    /// shown again from the entry's body, in the loaded week that holds its day.
    private func restoreQueuedCreations(_ pending: [Outbox.Entry]) {
        let tracked = Set(queuedEntries.values)
        for entry in pending where entry.method == .post && !tracked.contains(entry.id) {
            let parts = entry.path.split(separator: "/")
            guard parts.count == 3, parts[0] == "guides", parts[2] == "logs",
                  let guideID = String(parts[1]).removingPercentEncoding,
                  let body = entry.body, let input = try? HubJSON.decoder().decode(LogIn.self, from: body)
            else { continue }
            let id = "\(Self.localPrefix)\(entry.id)"
            let title = allLogs.first { $0.guideID == guideID }?.guideTitle ?? ""
            let local = WorkoutLog.optimistic(input, id: id, guideID: guideID, guideTitle: title)
            guard weeks[local.day.weekStart]?.value != nil else { continue }
            insert(local)
            queued.insert(id)
            queuedEntries[id] = entry.id
        }
    }

    static func isLogWrite(_ entry: Outbox.Entry) -> Bool {
        (entry.path.hasPrefix("/guides/") && entry.path.hasSuffix("/logs")) || entry.path.hasPrefix("/logs/")
    }

    // MARK: Exercise history

    /// "Dernières fois" of the exercise sheet.
    func loadHistory(of name: String, guideID: String?) async {
        let key = Self.historyKey(name, guideID)
        await repository.load(Routes.Guides.exerciseHistory(name: name, guideId: guideID, limit: 3), current: exerciseHistories[key] ?? .empty) {
            self.exerciseHistories[key] = $0
        }
    }

    func history(of name: String, guideID: String?) -> Loadable<ExerciseHistory> {
        exerciseHistories[Self.historyKey(name, guideID)] ?? .empty
    }

    private static func historyKey(_ name: String, _ guideID: String?) -> String { "\(guideID ?? "*")/\(name)" }

    // MARK: Optimistic edits of the loaded weeks

    private func insert(_ log: WorkoutLog) {
        mutate(holding: log.day) { period in
            period.logs.removeAll { $0.id == log.id }
            period.logs.append(log)
        }
    }

    private func remove(_ id: String) {
        let drop = { (period: LogsPeriod) -> LogsPeriod in
            var period = period
            period.logs.removeAll { $0.id == id }
            if period.latest?.id == id { period.latest = nil }
            return period
        }
        for start in weeks.keys {
            weeks[start] = weeks[start]?.map(drop)
        }
        recent = recent.map(drop)
        queued.remove(id)
        queuedEntries[id] = nil
    }

    private func replace(_ old: WorkoutLog, with new: WorkoutLog) {
        let wasQueued = queued.contains(old.id)
        let entry = queuedEntries[old.id]
        remove(old.id)
        insert(new)
        if wasQueued { queued.insert(new.id) }
        if let entry { queuedEntries[new.id] = entry }
    }

    private func mutate(holding day: LocalDay, _ change: @escaping (inout LogsPeriod) -> Void) {
        let start = day.weekStart
        if weeks[start] == nil {
            weeks[start] = .cached(LogsPeriod(from: start, to: start.adding(days: 6)), at: HubClock.now)
        }
        let apply = { (period: LogsPeriod) -> LogsPeriod in
            guard period.from <= day, period.to >= day else { return period }
            var period = period
            change(&period)
            return period
        }
        for key in weeks.keys {
            weeks[key] = weeks[key]?.map(apply)
        }
        recent = recent.map(apply)
    }
}

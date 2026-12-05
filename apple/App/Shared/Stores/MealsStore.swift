import Foundation
import HubAPI
import HubCore
import HubStore
import Observation

/// The food journal, one day at a time (DESIGN §7.10, API §9.2). Writes are optimistic: a new
/// meal shows at once as a pending card, an edit or a correction changes the day before the
/// server answers, a delete hides the card behind the undo toast. A write that cannot reach the
/// server goes to the outbox and the card says "En attente d'envoi".
@Observable @MainActor
final class MealsStore {
    /// A meal noted on this device that the server has not confirmed yet.
    struct PendingMeal: Identifiable, Hashable, Sendable {
        enum Phase: Hashable, Sendable {
            case sending
            case queued
            case failed(APIError)
        }

        let id: String
        let idempotencyKey: String
        var input: MealIn
        /// The resized JPEG, shown from memory until the server has the photo.
        var photo: Data?
        var phase: Phase
        var outboxEntry: String?
    }

    private(set) var days: [LocalDay: Loadable<MealsDay>] = [:]
    private(set) var pending: [PendingMeal] = []
    /// Meals deleted behind the undo toast, or whose delete waits in the outbox.
    private(set) var hidden: Set<String> = []
    /// Meals whose edit is on its way: the card shows a ring while it uploads.
    private(set) var saving: Set<String> = []
    /// Meals whose edit, correction or estimate request waits in the outbox, by outbox entry.
    private(set) var queuedWrites: [String: String] = [:]
    /// Photos picked for an edit, shown from memory until the server has them.
    private(set) var localPhotos: [String: Data] = [:]
    /// When each day was last checked against the server: the age of the offline banner.
    private(set) var checkedAt: [LocalDay: Date] = [:]

    private let repository: Repository
    @ObservationIgnored private var pollers: [LocalDay: Task<Void, Never>] = [:]
    /// Deletes waiting in the outbox, by outbox entry: the meal stays hidden until it is sent.
    @ObservationIgnored private var queuedDeletes: [String: String] = [:]
    @ObservationIgnored private var restoredOutbox = false

    init(repository: Repository) {
        self.repository = repository
    }

    var queued: Set<String> { Set(queuedWrites.keys) }

    func state(day: LocalDay) -> Loadable<MealsDay> {
        days[day] ?? .empty
    }

    func pending(on day: LocalDay) -> [PendingMeal] {
        pending.filter { $0.input.date == day }
    }

    /// What the day screen draws. Without a loaded day (the first open offline) it is built on an
    /// empty day, so the add row and the meals noted on this device still show.
    func content(day: LocalDay) -> MealsDayContent {
        MealsDayContent(
            day: state(day: day).value ?? MealsDay(date: day), pending: pending(on: day), hidden: hidden,
            saving: saving, queued: queued, knownDaysWithMeals: daysWithMeals)
    }

    /// Every day with meals that any loaded day knows of, for the calendar's dots. A loaded day
    /// speaks for itself, so a meal added or deleted here shows at once.
    var daysWithMeals: Set<LocalDay> {
        var known: Set<LocalDay> = []
        for value in days.values.compactMap(\.value) {
            known.formUnion(value.days.filter { $0.meals > 0 }.map(\.date))
        }
        for (day, state) in days {
            guard let value = state.value else { continue }
            let shown = value.meals.contains { !hidden.contains($0.id) } || !pending(on: day).isEmpty
            if shown { known.insert(day) } else { known.remove(day) }
        }
        for item in pending { known.insert(item.input.date) }
        return known
    }

    func refresh(day: LocalDay = .today()) async {
        await restoreFromOutbox()
        let settled = await settleQueued()
        await load(day)
        for other in settled where other != day && days[other]?.value != nil {
            await load(other)
        }
        keepPolling(day)
    }

    /// Called once the outbox has been flushed: what was sent stops saying "En attente d'envoi",
    /// and the days it touched are read again.
    func outboxDidChange() async {
        for day in await settleQueued() where days[day] != nil {
            await load(day)
        }
    }

    private func load(_ day: LocalDay) async {
        await repository.load(.meals(day: day), Routes.Meals.day(day.description), current: state(day: day)) {
            self.days[day] = $0
            if let at = $0.fetchedAt { self.checkedAt[day] = at }
        }
    }

    // MARK: Create

    func create(_ input: MealIn, photo: Data?) {
        let meal = PendingMeal(
            id: UUID().uuidString, idempotencyKey: UUID().uuidString, input: input, photo: photo, phase: .sending)
        pending.append(meal)
        Task { await send(meal.id) }
    }

    func retry(pending id: String) {
        guard let index = pending.firstIndex(where: { $0.id == id }) else { return }
        let entry = pending[index].outboxEntry
        pending[index].phase = .sending
        pending[index].outboxEntry = nil
        Task {
            if let entry { try? await repository.stores.outbox.abandon(entry) }
            await send(id)
        }
    }

    func discard(pending id: String) {
        let entry = pending.first { $0.id == id }?.outboxEntry
        pending.removeAll { $0.id == id }
        if let entry { Task { try? await repository.stores.outbox.abandon(entry) } }
    }

    private func send(_ id: String) async {
        guard let item = pending.first(where: { $0.id == id }) else { return }
        let endpoint = Routes.Meals.create(item.input, idempotencyKey: item.idempotencyKey)
        do {
            switch try await repository.send(endpoint, label: MealsCopy.outboxLabel(item.input.time)) {
            case .sent(let response):
                pending.removeAll { $0.id == id }
                insert(response.meal, estimating: true)
                adviceOutdated(on: response.meal.date)
            case .queued(let entry):
                update(pending: id) {
                    $0.phase = .queued
                    $0.outboxEntry = entry.id
                }
            }
        } catch {
            update(pending: id) { $0.phase = .failed(error) }
        }
    }

    // MARK: Edit

    /// Applies the edit at once; a failure puts the meal back as it was and throws.
    func update(_ meal: Meal, with input: MealIn, photo: Data?) async throws(APIError) {
        var changed = meal
        changed.time = input.time.description
        changed.moment = input.moment
        changed.text = input.text
        switch input.photo {
        case .remove, .empty: changed.photo = ""
        case .jpeg: localPhotos[meal.id] = photo
        case .keep: break
        }
        let restartsEstimate = changed.text != meal.text || input.photo != .keep
        if restartsEstimate, meal.estimate?.by != .user { changed.estimate = nil }
        replace(changed, estimating: restartsEstimate && meal.estimate?.by != .user)
        saving.insert(meal.id)
        defer { saving.remove(meal.id) }
        do {
            switch try await repository.send(Routes.Meals.update(meal.id, input), label: MealsCopy.outboxLabel(input.time)) {
            case .sent(let response):
                replace(response.meal, estimating: restartsEstimate && response.meal.estimate == nil)
                localPhotos[meal.id] = nil
                adviceOutdated(on: meal.date)
            case .queued(let entry):
                queuedWrites[meal.id] = entry.id
            }
        } catch {
            localPhotos[meal.id] = nil
            replace(meal, estimating: isEstimating(meal))
            throw error
        }
    }

    // MARK: Delete, behind the undo toast

    func hide(_ meal: Meal) {
        hidden.insert(meal.id)
    }

    func unhide(_ meal: Meal) {
        hidden.remove(meal.id)
    }

    /// Sends the delete once the undo toast has gone. A failure shows the meal again and throws.
    func commitDelete(_ meal: Meal) async throws(APIError) {
        do {
            switch try await repository.send(Routes.Meals.delete(meal.id), label: MealsCopy.outboxLabel(meal.localTime)) {
            case .sent:
                hidden.remove(meal.id)
                remove(meal)
                adviceOutdated(on: meal.date)
            case .queued(let entry):
                queuedDeletes[meal.id] = entry.id
                remove(meal)
            }
        } catch {
            hidden.remove(meal.id)
            throw error
        }
    }

    // MARK: Estimates

    /// "Réessayer" under an unavailable estimate.
    func requestEstimate(_ meal: Meal) async throws(APIError) {
        replace(meal, estimating: true)
        do {
            switch try await repository.send(Routes.Meals.estimate(meal.id), label: MealsCopy.outboxLabel(meal.localTime)) {
            case .sent(let response):
                replace(response.meal, estimating: response.estimating ?? true)
                adviceOutdated(on: meal.date)
            case .queued(let entry):
                queuedWrites[meal.id] = entry.id
            }
        } catch {
            replace(meal, estimating: false)
            throw error
        }
    }

    /// "Corriger l'estimation…": the person's own figures replace the assistant's.
    func correctEstimate(_ meal: Meal, _ correction: EstimateCorrection) async throws(APIError) {
        var corrected = meal
        corrected.estimate = MealEstimate(
            proteinG: correction.proteinG, kcal: correction.kcal, fatG: correction.fatG, carbsG: correction.carbsG,
            comment: correction.comment ?? meal.estimate?.comment ?? "", at: HubClock.now, by: .user)
        replace(corrected, estimating: false)
        do {
            switch try await repository.send(
                Routes.Meals.correctEstimate(meal.id, correction), label: MealsCopy.outboxLabel(meal.localTime))
            {
            case .sent(let response):
                replace(response.meal, estimating: false)
                adviceOutdated(on: meal.date)
            case .queued(let entry): queuedWrites[meal.id] = entry.id
            }
        } catch {
            replace(meal, estimating: isEstimating(meal))
            throw error
        }
    }

    // MARK: The day's advice

    /// The server answered that the advice is off (`503 disabled`): "Demander l'avis de l’assistant" goes.
    private(set) var adviceOff = false

    /// "Redemander" or "Demander l'avis de l’assistant": not through the outbox, as an advice asked
    /// offline would be stale once sent. A failure puts the day back and throws.
    func requestAdvice(day: LocalDay) async throws(APIError) {
        let wasAdvising = state(day: day).value?.advising ?? false
        mutate(day) { $0.advising = true }
        do {
            let response = try await repository.client.send(Routes.Meals.advise(day.description))
            mutate(day) { value in
                if let advice = response.advice { value.advice = advice }
                value.advising = response.advising
            }
            keepPolling(day)
        } catch {
            if case .disabled = error { adviceOff = true }
            mutate(day) { $0.advising = wasAdvising }
            throw error
        }
    }

    func meal(id: String) -> Meal? {
        for state in days.values {
            if let meal = state.value?.meals.first(where: { $0.id == id }) { return meal }
        }
        return nil
    }

    // MARK: Keeping the day in step

    private func isEstimating(_ meal: Meal) -> Bool {
        state(day: meal.date).value?.estimating.contains(meal.id) ?? false
    }

    /// While the assistant estimates or advises, the day is asked again every few seconds, for two minutes at most.
    private func keepPolling(_ day: LocalDay) {
        guard pollers[day] == nil, let value = state(day: day).value, value.assistantIsWorking else { return }
        pollers[day] = Task { [weak self] in
            for _ in 0..<40 {
                try? await Task.sleep(for: .seconds(3))
                guard let self, !Task.isCancelled else { return }
                await self.repository.load(
                    .meals(day: day), Routes.Meals.day(day.description), current: self.state(day: day)
                ) { loaded in
                    if case .failed = loaded { return }
                    self.days[day] = loaded
                    if let at = loaded.fetchedAt { self.checkedAt[day] = at }
                }
                await self.settleQueued()
                if !(self.state(day: day).value?.assistantIsWorking ?? false) { break }
            }
            self?.pollers[day] = nil
        }
    }

    /// A write whose outbox entry has gone was sent: its card stops waiting. Returns the days to
    /// read again, so the server's copy takes the place of the local one.
    @discardableResult
    private func settleQueued() async -> Set<LocalDay> {
        guard !pending.allSatisfy({ $0.outboxEntry == nil }) || !queuedWrites.isEmpty || !queuedDeletes.isEmpty else {
            return []
        }
        let left = Set(await repository.stores.outbox.all.map(\.id))
        var touched: Set<LocalDay> = []
        pending.removeAll { item in
            guard let entry = item.outboxEntry, !left.contains(entry) else { return false }
            touched.insert(item.input.date)
            return true
        }
        for (id, entry) in queuedWrites where !left.contains(entry) {
            queuedWrites[id] = nil
            if let meal = meal(id: id) { touched.insert(meal.date) }
        }
        for (id, entry) in queuedDeletes where !left.contains(entry) {
            queuedDeletes[id] = nil
            hidden.remove(id)
            touched.formUnion(days.compactMap { $0.value.value?.meals.contains { $0.id == id } == true ? $0.key : nil })
        }
        return touched
    }

    /// Pending meals and hidden deletes live in memory: after a relaunch they are rebuilt from
    /// the outbox, so a queued meal keeps its card and a queued delete keeps its meal hidden.
    private func restoreFromOutbox() async {
        guard !restoredOutbox else { return }
        restoredOutbox = true
        for entry in await repository.stores.outbox.all {
            let parts = entry.path.split(separator: "/").map { $0.removingPercentEncoding ?? String($0) }
            guard parts.first == "meals" else { continue }
            switch (entry.method, parts.count) {
            case (.post, 1):
                guard let restored = PendingMeal(restoring: entry), !pending.contains(where: { $0.outboxEntry == entry.id })
                else { continue }
                pending.append(restored)
            case (.delete, 2):
                hidden.insert(parts[1])
                queuedDeletes[parts[1]] = entry.id
            case (_, 2), (_, 3):
                queuedWrites[parts[1]] = entry.id
            default:
                continue
            }
        }
    }

    private func update(pending id: String, _ change: (inout PendingMeal) -> Void) {
        guard let index = pending.firstIndex(where: { $0.id == id }) else { return }
        change(&pending[index])
    }

    private func mutate(_ day: LocalDay, _ change: (inout MealsDay) -> Void) {
        guard let current = days[day] else { return }
        switch current {
        case .empty:
            return
        case .cached(var value, let at):
            change(&value)
            days[day] = .cached(value.withTotals(), at: at)
        case .fresh(var value, let at):
            change(&value)
            days[day] = .fresh(value.withTotals(), at: at)
        case .failed(let error, var value?):
            change(&value)
            days[day] = .failed(error, lastValue: value.withTotals())
        case .failed:
            return
        }
    }

    private func insert(_ meal: Meal, estimating: Bool) {
        mutate(meal.date) { day in
            day.meals.removeAll { $0.id == meal.id }
            day.meals.append(meal)
            day.meals.sort { $0.time < $1.time }
            if estimating, meal.estimate == nil, !day.estimating.contains(meal.id) { day.estimating.append(meal.id) }
        }
    }

    private func replace(_ meal: Meal, estimating: Bool) {
        mutate(meal.date) { day in
            if let index = day.meals.firstIndex(where: { $0.id == meal.id }) {
                day.meals[index] = meal
            } else {
                day.meals.append(meal)
            }
            day.meals.sort { $0.time < $1.time }
            day.estimating.removeAll { $0 == meal.id }
            if estimating { day.estimating.append(meal.id) }
        }
    }

    private func remove(_ meal: Meal) {
        mutate(meal.date) { day in
            day.meals.removeAll { $0.id == meal.id }
            day.estimating.removeAll { $0 == meal.id }
        }
    }

    /// A write on the day's meals reached the server, which makes a new advice.
    private func adviceOutdated(on day: LocalDay) {
        mutate(day) { $0.outdateAdvice() }
        keepPolling(day)
    }
}

extension MealsStore.PendingMeal {
    private struct Body: Decodable {
        var date: LocalDay
        var time: LocalTime
        var moment: MealMoment
        var text: String
        var photo: String?
        var tz: String?
    }

    /// A `POST /meals` left in the outbox by an earlier launch.
    init?(restoring entry: Outbox.Entry) {
        guard let data = entry.body, let body = try? JSONDecoder().decode(Body.self, from: data) else { return nil }
        let jpeg = body.photo.flatMap { url -> Data? in
            guard let comma = url.firstIndex(of: ",") else { return nil }
            return Data(base64Encoded: String(url[url.index(after: comma)...]))
        }
        self.init(
            id: entry.id, idempotencyKey: entry.idempotencyKey ?? entry.id,
            input: MealIn(
                date: body.date, time: body.time, moment: body.moment, text: body.text,
                photo: jpeg.map(MealIn.Photo.jpeg) ?? .empty, tz: body.tz),
            photo: jpeg,
            phase: entry.failure.map { .failed(.transport(description: $0.code)) } ?? .queued,
            outboxEntry: entry.id)
    }
}

extension MealsDay {
    /// The assistant is still estimating a meal or making the day's advice: the day is read again soon.
    var assistantIsWorking: Bool { !estimating.isEmpty || advising }

    /// The server starts a new advice when the day's meals change, once nothing is being
    /// estimated (API §9.2): the card dims at once instead of at the next read.
    mutating func outdateAdvice() {
        guard advice != nil else { return }
        advice?.fresh = false
        if !meals.isEmpty, estimating.isEmpty { advising = true }
    }

    /// The totals and this day's summary recomputed from its meals, after a local change.
    func withTotals() -> MealsDay {
        var copy = self
        let estimates = meals.compactMap(\.estimate)
        copy.totals = MealTotals(
            proteinG: estimates.reduce(0) { $0 + $1.proteinG },
            kcal: estimates.reduce(0) { $0 + $1.kcal },
            fatG: estimates.reduce(0) { $0 + ($1.fatG ?? 0) },
            carbsG: estimates.reduce(0) { $0 + ($1.carbsG ?? 0) },
            meals: meals.count,
            estimated: estimates.count)
        let summary = MealDaySummary(
            date: date, proteinG: copy.totals.proteinG, kcal: copy.totals.kcal, fatG: copy.totals.fatG,
            carbsG: copy.totals.carbsG, meals: copy.totals.meals, estimated: copy.totals.estimated)
        copy.days.removeAll { $0.date == date }
        if summary.meals > 0 {
            copy.days.append(summary)
            copy.days.sort { $0.date > $1.date }
        }
        return copy
    }
}

import Foundation
import HubAPI
import HubCore
import Observation

/// The draft behind the log form (DESIGN §7.6), held for as long as the sheet is presented so
/// folding the phone or a failed send never loses what was typed (§19.5).
@Observable @MainActor
final class LogFormModel {
    enum Mode: Hashable {
        case new(guideID: String?)
        case edit(logID: String)
    }

    enum Phase: Equatable {
        case loading
        case ready
        /// Nothing to log against: no programme, or none reachable.
        case unavailable(APIError?)
        case missing
        /// A log created on this device and still in the outbox: editable once it is sent.
        case waitingToBeSent
    }

    let mode: Mode
    private(set) var phase: Phase = .loading
    private(set) var guideID: String?
    private(set) var guideTitle = ""
    private(set) var sessionIndex = 0
    private(set) var sessions: [SessionPlan] = []
    private(set) var editing: WorkoutLog?
    var form = LogForm(draft: LogDraft(session: "", circuits: []), day: HubClock.today(in: .current), time: nil)
    private var initial: LogForm?
    /// A 422's `detail`, under the field it names.
    var fieldErrors: [String: String] = [:]
    private(set) var isSaving = false

    init(mode: Mode) {
        self.mode = mode
    }

    var isNew: Bool {
        if case .new = mode { return true }
        return false
    }

    var isDirty: Bool { initial != nil && form != initial }

    var source: LogSource { editing?.source ?? .later }

    // MARK: Loading

    func prepare(guides: GuidesStore, logs: LogsStore) async {
        guard phase == .loading else { return }
        switch mode {
        case .new(let preferred):
            await prepareNew(preferred: preferred, guides: guides, logs: logs)
        case .edit(let id):
            await prepareEdit(id: id, guides: guides, logs: logs)
        }
    }

    private func prepareNew(preferred: String?, guides: GuidesStore, logs: LogsStore) async {
        if guides.workouts == nil { await guides.refresh() }
        guard let workouts = guides.workouts, !workouts.isEmpty else {
            phase = .unavailable(guides.state.error)
            return
        }
        let latest = logs.allLogs.first { log in workouts.contains { $0.id == log.guideID } }
        let id = preferred.flatMap { id in workouts.first { $0.id == id }?.id } ?? latest?.guideID ?? workouts[0].id
        await choose(programme: id, guides: guides, logs: logs)
    }

    private func prepareEdit(id: String, guides: GuidesStore, logs: LogsStore) async {
        guard !logs.isWaitingToBeCreated(id) else {
            phase = .waitingToBeSent
            return
        }
        var log = logs.log(id: id)
        if log == nil {
            for summary in guides.workouts ?? [] {
                if let found = guides.recentLogs(summary.id).first(where: { $0.id == id }) {
                    log = found
                    break
                }
            }
        }
        if log == nil, case .success(let detail) = await logs.detail(id) {
            log = detail.log
        }
        guard let log else {
            phase = .missing
            return
        }
        editing = log
        guideID = log.guideID
        guideTitle = log.guideTitle
        form = log.form
        initial = form
        phase = .ready
        if guides.guide(log.guideID) == nil { await guides.load(guide: log.guideID) }
        sessions = guides.guide(log.guideID)?.sessions ?? []
    }

    // MARK: Choosing what was done (new logs only)

    func choose(programme id: String, guides: GuidesStore, logs: LogsStore) async {
        guideID = id
        guideTitle = guides.workouts?.first { $0.id == id }?.title ?? ""
        if guides.guide(id) == nil { await guides.load(guide: id) }
        guard let guide = guides.guide(id), !guide.sessions.isEmpty else {
            phase = .unavailable(guides.guides[id]?.error)
            return
        }
        guideTitle = guide.title
        sessions = guide.sessions
        let latest = logs.latest(guideID: id) ?? guides.recentLogs(id).first
        choose(session: guides.nextSession(of: guide, after: latest))
        phase = .ready
    }

    func choose(session index: Int) {
        guard sessions.indices.contains(index) else { return }
        sessionIndex = index
        let session = sessions[index]
        // `initial` is the untouched form of the session shown: what differs from it was typed.
        let base = initial
        var pristine = LogForm.adding(session, day: base?.day ?? HubClock.today(in: .current), time: base?.time ?? LocalTime(HubClock.now))
        pristine.minutes = max(1, Int((Double(session.estimatedSeconds) / 60).rounded()))
        var next = pristine
        if let base {
            if form.day != base.day { next.day = form.day }
            if form.time != base.time { next.time = form.time }
            if form.minutes != base.minutes { next.minutes = form.minutes }
        }
        next.feeling = form.feeling
        next.notes = form.notes
        form = next
        initial = pristine
    }

    // MARK: Editing

    func tapRound(_ round: Int, circuit c: Int) {
        guard form.draft.circuits.indices.contains(c) else { return }
        form.draft.circuits[c].tapRound(round)
    }

    func setEffort(circuit c: Int, exercise e: Int, round: Int, rpe: Int?, note: String?) {
        guard form.draft.circuits.indices.contains(c), form.draft.circuits[c].exercises.indices.contains(e) else { return }
        form.draft.circuits[c].exercises[e].setEffort(round: round, rpe: rpe, note: note)
    }

    func effort(circuit c: Int, exercise e: Int, round: Int) -> Effort? {
        guard form.draft.circuits.indices.contains(c), form.draft.circuits[c].exercises.indices.contains(e) else { return nil }
        return form.draft.circuits[c].exercises[e].efforts.effort(round: round)
    }

    // MARK: Errors under their field

    /// Where a 422 shows: the row of the field it names.
    enum Anchor: Hashable {
        case what
        case day
        case time
        case duration
        case circuit(Int)
        case feeling
        case notes
    }

    /// `notes`, `local_time`, `duration_seconds`, `circuits[1].exercises[0].reps`…
    static func anchor(of field: String) -> Anchor {
        let name = field.lowercased()
        if name.hasPrefix("notes") { return .notes }
        if name.hasPrefix("feeling") { return .feeling }
        if name.contains("duration") { return .duration }
        if name.contains("time") { return .time }
        if name.contains("day") || name == "tz" { return .day }
        if name.hasPrefix("circuits") {
            let digits = name.dropFirst("circuits".count).drop { !$0.isNumber }.prefix { $0.isNumber }
            return .circuit(Int(digits) ?? 0)
        }
        return .what
    }

    func error(at anchor: Anchor) -> String? {
        fieldErrors.sorted { $0.key < $1.key }.first { placed(Self.anchor(of: $0.key)) == anchor }?.value
    }

    /// The row to scroll to after a refused save.
    var firstErrorAnchor: Anchor? {
        fieldErrors.keys.sorted().first.map { placed(Self.anchor(of: $0)) }
    }

    /// A circuit the form does not hold shows its error on the last one.
    private func placed(_ anchor: Anchor) -> Anchor {
        guard case .circuit(let index) = anchor else { return anchor }
        let count = form.draft.circuits.count
        return count == 0 ? .what : .circuit(min(index, count - 1))
    }

    // MARK: Saving

    func save(logs: LogsStore) async -> LogsStore.SaveOutcome? {
        guard phase == .ready, let guideID, !isSaving else { return nil }
        fieldErrors = [:]
        isSaving = true
        defer { isSaving = false }
        let input = form.logIn(source: isNew ? .later : source)
        let outcome = if let editing {
            await logs.update(editing, with: input)
        } else {
            await logs.add(input, guideID: guideID, guideTitle: guideTitle)
        }
        if case .failed(.invalid(let field?, let detail)) = outcome {
            fieldErrors[field] = detail
        }
        if case .failed = outcome {} else { initial = form }
        return outcome
    }
}

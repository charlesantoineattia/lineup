import Foundation
import HubCore
import HubStore
import Observation

/// The runner's state machine over `HubCore.Timeline` (ARCHITECTURE §4, DESIGN §7.3), saved
/// through `LocalState` at every step. The Now bar (A15), the Perso hero (A8), the Live
/// Activity (A20), the menu bar (A21) and the intents (A19) read `live`; the runner and its
/// Bilan drive the rest.
///
/// A countdown step keeps the instant it ends, so a pause stores the time left and a resume
/// recomputes the end; the ticker sleeps until the next whole second or the end, whichever
/// comes first, and a return from the background catches up every step that ended meanwhile
/// without replaying their cues. Folding the Duo only redraws the views: nothing here is tied
/// to a view.
@Observable @MainActor
final class WorkoutEngine {
    struct Live: Hashable, Sendable {
        var guide: Guide
        var session: Int
        var timeline: Timeline
        var run: RunState
        /// When the current step ends; `nil` on a reps step or while paused.
        var stepEndsAt: Date?
        var pausedRemaining: TimeInterval?
    }

    enum Outcome: Hashable, Sendable {
        /// Next past the last step, or the last countdown ran out.
        case completed
        /// "Fin", then "Terminer".
        case stopped
    }

    /// A run that ended and waits in the Bilan to be saved or dropped.
    struct Finished: Hashable, Sendable {
        var guide: Guide
        var session: Int
        var timeline: Timeline
        var run: RunState
        var finishedAt: Date
        var outcome: Outcome

        var plan: SessionPlan? { guide.sessions.indices.contains(session) ? guide.sessions[session] : nil }
    }

    /// The effort bar (DESIGN §7.3): the work step just done, waiting for its rating. It stays
    /// for the whole rest that follows; with no rest after the step it leaves after 8 s.
    struct Prompt: Hashable, Sendable {
        static let window: TimeInterval = 8

        var step: Int
        var ref: ExerciseRef
        var round: Int
        /// `nil` while it lasts until the next work step starts.
        var leavesAt: Date?
        var pausedLeft: TimeInterval?
    }

    private(set) var live: Live?
    private(set) var finished: Finished?
    private(set) var prompt: Prompt?
    /// When the current step started, for the count-up chrono of a reps step.
    private(set) var stepStartedAt: Date?
    /// The current countdown's full length, "Ajouter 30 s de repos" included, for the ring.
    private(set) var stepLength: TimeInterval = 0
    /// The runner's sound toggle (`Preferences.sound`): tones and speech, not haptics.
    private(set) var soundOn = true
    /// Bumped at 3, 2 and 1 s left, so the digits can beat once each.
    private(set) var beat = 0
    /// Bumped once at 10 s left on a countdown longer than that, for VoiceOver (DESIGN §14).
    private(set) var tenSecondsLeft = 0

    @ObservationIgnored private let local: LocalState
    @ObservationIgnored private var tenSecondsAnnounced = false
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private var lastCountdown: Int?
    @ObservationIgnored private var cues: Cues?
    @ObservationIgnored private var voiceOn = true
    @ObservationIgnored private let phaseNotifications = PhaseNotifications()
    /// Off in tests: nothing moves by itself.
    @ObservationIgnored var autoTicks = true
    @ObservationIgnored var now: () -> Date = { Date() }

    private struct Cues {
        let audio: AudioCues
        let speech: Speech
        let haptics: Haptics
        let preferences: PreferencesStore
    }

    init(local: LocalState) {
        self.local = local
    }

    var isRunning: Bool { live != nil }

    var step: Timeline.Step? { live.flatMap { $0.timeline[$0.run.index] } }

    var plan: SessionPlan? {
        guard let live, live.guide.sessions.indices.contains(live.session) else { return nil }
        return live.guide.sessions[live.session]
    }

    /// A countdown that is not running.
    var isPaused: Bool { live?.pausedRemaining != nil }

    func remaining(at date: Date) -> TimeInterval? {
        guard let live else { return nil }
        if let paused = live.pausedRemaining { return paused }
        return live.stepEndsAt.map { max(0, $0.timeIntervalSince(date)) }
    }

    /// The elapsed share of the current countdown, 0 to 1; 1 on a reps step.
    func elapsedFraction(at date: Date) -> Double {
        guard let remaining = remaining(at: date), stepLength > 0 else { return 1 }
        return min(max(1 - remaining / stepLength, 0), 1)
    }

    /// How much of the effort bar's stay is left, 1 to 0, for its draining line.
    func promptLeft(at date: Date) -> Double {
        guard let prompt else { return 0 }
        if let paused = prompt.pausedLeft { return paused / Prompt.window }
        if let leavesAt = prompt.leavesAt { return min(max(leavesAt.timeIntervalSince(date) / Prompt.window, 0), 1) }
        return 1 - elapsedFraction(at: date)
    }

    // MARK: Wiring

    /// Gives the engine its sound, voice and haptics and reads their settings. The runner calls
    /// it when it appears; until then the engine runs silently.
    func attach(audio: AudioCues, speech: Speech, haptics: Haptics, preferences: PreferencesStore) async {
        cues = Cues(audio: audio, speech: speech, haptics: haptics, preferences: preferences)
        let values = await preferences.value
        soundOn = values.sound
        voiceOn = values.voice
        haptics.isEnabled = values.haptics
        applySound()
    }

    func setSound(_ on: Bool) {
        soundOn = on
        applySound()
        if !on { cues?.speech.stop() }
        guard let preferences = cues?.preferences else { return }
        Task.detached { try? await preferences.update { $0.sound = on } }
    }

    private func applySound() {
        cues?.audio.isEnabled = soundOn
        cues?.speech.isEnabled = soundOn && voiceOn
    }

    // MARK: Starting

    /// Enters a session: the run already on screen stays, a saved run of the same session
    /// under 6 hours old is taken up again (paused on its step), anything else starts over.
    /// One run at a time: while another run is live nothing changes, so it is never replaced
    /// without its Bilan (the runner keeps showing it).
    func open(guide: Guide, session: Int) async {
        if live != nil { return }
        if let finished, finished.guide.id == guide.id, finished.session == session { return }
        let timeline = Self.timeline(of: guide, session: session)
        if let saved = await local.run(for: guide.id, at: now()), saved.session == session,
           let run = saved.resumed(in: timeline, sessionCount: guide.sessions.count, at: now())
        {
            resume(guide: guide, session: session, timeline: timeline, run: run)
        } else {
            start(guide: guide, session: session)
        }
    }

    func start(guide: Guide, session: Int) {
        let timeline = Self.timeline(of: guide, session: session)
        guard !timeline.isEmpty else { return }
        finished = nil
        prompt = nil
        live = Live(guide: guide, session: session, timeline: timeline, run: RunState(session: session, startedAt: now()))
        enter(0, at: now(), cue: true)
        save()
    }

    private func resume(guide: Guide, session: Int, timeline: Timeline, run: RunState) {
        finished = nil
        prompt = nil
        live = Live(guide: guide, session: session, timeline: timeline, run: run)
        enter(run.index, at: now(), cue: false)
        if let step, step.isCountdown { pause() }
    }

    /// The run of `guide` that ended, read back from the device when the app was closed on the
    /// Bilan (a tap on the finished Live Activity opens it).
    func restoreFinished(guide: Guide, session: Int) async {
        if let finished, finished.guide.id == guide.id, finished.session == session { return }
        guard let saved = await local.run(for: guide.id, at: now()), saved.session == session else { return }
        let timeline = Self.timeline(of: guide, session: session)
        guard let run = saved.resumed(in: timeline, sessionCount: guide.sessions.count, at: now()) else { return }
        let completed = run.index >= timeline.count - 1 && run.done.contains(timeline.workIndices.last ?? -1)
        finished = Finished(
            guide: guide, session: session, timeline: timeline, run: run, finishedAt: run.updated,
            outcome: completed ? .completed : .stopped)
    }

    // MARK: Controls

    func pause() {
        guard var live, let ends = live.stepEndsAt else { return }
        live.pausedRemaining = max(0, ends.timeIntervalSince(now()))
        live.stepEndsAt = nil
        self.live = live
        if var prompt, let leavesAt = prompt.leavesAt {
            prompt.pausedLeft = max(0, leavesAt.timeIntervalSince(now()))
            prompt.leavesAt = nil
            self.prompt = prompt
        }
        schedule()
    }

    func resume() {
        guard var live, let left = live.pausedRemaining else { return }
        live.stepEndsAt = now().addingTimeInterval(left)
        live.pausedRemaining = nil
        self.live = live
        if var prompt, let left = prompt.pausedLeft {
            prompt.leavesAt = now().addingTimeInterval(left)
            prompt.pausedLeft = nil
            self.prompt = prompt
        }
        schedule()
    }

    func togglePause() {
        isPaused ? resume() : pause()
    }

    /// "Exercice suivant", or "Fait, exercice suivant" on a reps step: a work step counts as
    /// done. Past the last step the session is complete.
    func next() {
        guard let live else { return }
        if let step = live.timeline[live.run.index], step.kind == .work, !step.isCountdown {
            cues?.haptics.play(.repsDone)
        }
        advance(markingDone: true, at: now(), cue: true)
    }

    /// "Passer cet exercice": on to the next step, this one not done.
    func skip() {
        advance(markingDone: false, at: now(), cue: true)
    }

    func previous() {
        guard let live, live.run.index > 0 else { return }
        move(to: live.run.index - 1, at: now(), cue: true)
    }

    /// A step picked in the outline.
    func jump(to index: Int) {
        guard let live, live.timeline.steps.indices.contains(index), index != live.run.index else { return }
        move(to: index, at: now(), cue: true)
    }

    /// "Ajouter 30 s de repos", during a rest only.
    func addRest(_ seconds: TimeInterval = 30) {
        guard var live, step?.kind.isRest == true else { return }
        if let ends = live.stepEndsAt {
            live.stepEndsAt = ends.addingTimeInterval(seconds)
        } else if let paused = live.pausedRemaining {
            live.pausedRemaining = paused + seconds
        } else {
            return
        }
        stepLength += seconds
        self.live = live
        lastCountdown = nil
        tenSecondsAnnounced = false
        schedule()
    }

    /// "Fin", then "Terminer": the run stops early and goes to the Bilan.
    func finish() {
        end(.stopped, at: now())
    }

    // MARK: Efforts

    /// The effort bar's rating of the round it shows. A value is kept only with a rating or a note.
    func ratePrompt(rpe: Int?, note: String = "") {
        guard let prompt else { return }
        rate(prompt.ref, round: prompt.round, rpe: rpe, note: note)
        cues?.haptics.play(.effortSaved)
    }

    func dismissPrompt() {
        prompt = nil
        schedule()
    }

    func rate(_ ref: ExerciseRef, round: Int, rpe: Int?, note: String) {
        if var live {
            live.run.rate(ref, round: round, rpe: rpe, note: note, at: now())
            self.live = live
            save()
        } else if var finished {
            // `updated` stays the end of the run: a Bilan read back after a relaunch takes it as `finishedAt`.
            finished.run.rate(ref, round: round, rpe: rpe, note: note, at: finished.finishedAt)
            self.finished = finished
            save()
        }
    }

    func effort(_ ref: ExerciseRef, round: Int) -> Effort? {
        (live?.run ?? finished?.run)?.efforts[ref]?.effort(round: round)
    }

    // MARK: Ending

    /// After the Bilan: the log was saved or dropped, so the saved run goes too.
    func discard() {
        let id = finished?.guide.id ?? live?.guide.id
        finished = nil
        live = nil
        prompt = nil
        ticker?.cancel()
        phaseNotifications.update([], soundOn: soundOn)
        cues?.audio.stop()
        cues?.speech.stop()
        guard let id else { return }
        let local = self.local
        let previous = saving
        saving = Task {
            await previous?.value
            try? await local.saveRun(nil, for: id)
        }
    }

    // MARK: Stepping

    private func advance(markingDone: Bool, at date: Date, cue: Bool) {
        guard var live else { return }
        let index = live.run.index
        guard let current = live.timeline[index] else { return }
        if markingDone, current.kind == .work {
            live.run.markDone(index, at: date)
            self.live = live
            let following = live.timeline[index + 1]?.kind
            prompt = Prompt(
                step: index, ref: current.ref, round: current.round,
                leavesAt: following?.isRest == true ? nil : date.addingTimeInterval(Prompt.window))
        }
        if index >= live.timeline.count - 1 {
            end(.completed, at: date)
        } else {
            move(to: index + 1, at: date, cue: cue)
        }
    }

    private func move(to index: Int, at date: Date, cue: Bool) {
        guard var live else { return }
        live.run.move(to: index, at: date)
        self.live = live
        enter(index, at: date, cue: cue)
        save()
    }

    private func enter(_ index: Int, at date: Date, cue: Bool) {
        guard var live, let step = live.timeline[index] else { return }
        live.pausedRemaining = nil
        if step.isCountdown {
            stepLength = TimeInterval(step.seconds)
            live.stepEndsAt = date.addingTimeInterval(stepLength)
        } else {
            stepLength = 0
            live.stepEndsAt = nil
        }
        self.live = live
        stepStartedAt = date
        lastCountdown = nil
        tenSecondsAnnounced = false
        if var paused = prompt, let left = paused.pausedLeft {
            // A new step is never paused, so a prompt paused with the old one starts draining again.
            paused.leavesAt = date.addingTimeInterval(left)
            paused.pausedLeft = nil
            prompt = paused
        }
        if step.kind == .work, prompt?.leavesAt == nil {
            prompt = nil
        }
        if cue { playCues(entering: step, index: index) }
        schedule()
    }

    private func end(_ outcome: Outcome, at date: Date) {
        guard let live else { return }
        finished = Finished(
            guide: live.guide, session: live.session, timeline: live.timeline, run: live.run,
            finishedAt: date, outcome: outcome)
        self.live = nil
        prompt = nil
        stepStartedAt = nil
        ticker?.cancel()
        phaseNotifications.update([], soundOn: soundOn)
        if outcome == .completed {
            cues?.audio.play(.sessionComplete)
            cues?.haptics.play(.success)
            cues?.speech.say(RunnerCopy.string("runner.speech.complete"))
        }
        save()
    }

    // MARK: Ticking

    func tick() {
        let date = now()
        if let leavesAt = prompt?.leavesAt, leavesAt <= date {
            prompt = nil
        }
        var caughtUp = false
        while let live, let ends = live.stepEndsAt, ends.timeIntervalSince(date) <= 0.02 {
            let catchingUp = date.timeIntervalSince(ends) > 1
            advance(markingDone: true, at: catchingUp ? ends : date, cue: !catchingUp)
            caughtUp = caughtUp || catchingUp
            if self.live == nil { break }
        }
        if caughtUp, let live, let step = live.timeline[live.run.index] {
            playCues(entering: step, index: live.run.index)
        }
        if let left = remaining(at: date), live?.stepEndsAt != nil {
            let second = Int(left.rounded(.up))
            if left <= 10.05, left > 8, stepLength > 10, !tenSecondsAnnounced {
                tenSecondsAnnounced = true
                tenSecondsLeft += 1
            }
            if (1...3).contains(second), stepLength > 3, lastCountdown != second, left > Double(second) - 0.5 {
                lastCountdown = second
                beat += 1
                cues?.audio.play(.countdown)
                cues?.haptics.play(.countdown)
            }
        }
        schedule()
    }

    private func schedule() {
        ticker?.cancel()
        phaseNotifications.update(upcomingPhases(), soundOn: soundOn)
        guard autoTicks, let delay = nextWake(at: now()) else { return }
        ticker = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay), tolerance: .milliseconds(15))
            guard !Task.isCancelled else { return }
            self?.tick()
        }
    }

    private func nextWake(at date: Date) -> TimeInterval? {
        var wakes: [TimeInterval] = []
        if let live, let ends = live.stepEndsAt {
            let left = max(0, ends.timeIntervalSince(date))
            let toSecond = left - left.rounded(.down)
            wakes.append(toSecond > 0.01 ? toSecond : min(1, left))
        }
        if let leavesAt = prompt?.leavesAt {
            wakes.append(max(0, leavesAt.timeIntervalSince(date)))
        }
        return wakes.min().map { max($0, 0.01) }
    }

    /// Each phase change from the end of the running countdown, up to the next reps step (it
    /// waits for a tap) or the end of the session. Empty while paused or on a reps step.
    func upcomingPhases() -> [PhaseNotifications.Item] {
        guard let live, var at = live.stepEndsAt, let session = plan else { return [] }
        var items: [PhaseNotifications.Item] = []
        var index = live.run.index + 1
        while items.count < PhaseNotifications.limit {
            guard let step = live.timeline[index] else {
                items.append(.init(at: at, title: RunnerCopy.string("runner.speech.complete"), body: session.name))
                break
            }
            if step.kind == .work {
                let body = session.exercise(of: step).map(RunnerCopy.spokenWork) ?? ""
                items.append(.init(at: at, title: step.kind.label, body: body))
            } else {
                let upcoming = live.timeline.nextWork(after: index).flatMap { live.timeline[$0] }.flatMap(session.exercise(of:))
                let body = upcoming.map { RunnerCopy.string("runner.then \($0.name)") } ?? session.name
                items.append(.init(at: at, title: step.kind.label, body: body))
            }
            guard step.isCountdown else { break }
            at = at.addingTimeInterval(TimeInterval(step.seconds))
            index += 1
        }
        return items
    }

    // MARK: Cues

    private func playCues(entering step: Timeline.Step, index: Int) {
        guard let cues, let live, live.guide.sessions.indices.contains(live.session) else { return }
        let session = live.guide.sessions[live.session]
        switch step.kind {
        case .work:
            cues.audio.play(.workStarts)
            cues.haptics.play(.workStarts)
            if let exercise = session.exercise(of: step) {
                cues.speech.say(RunnerCopy.spokenWork(exercise))
            }
        case .prepare, .rest, .roundRest, .circuitRest:
            cues.audio.play(.restStarts)
            cues.haptics.play(.restStarts)
            let upcoming = live.timeline.nextWork(after: index).flatMap { live.timeline[$0] }.flatMap(session.exercise(of:))
            cues.speech.say(RunnerCopy.spokenRest(step.kind, next: upcoming?.name))
        }
    }

    // MARK: Saving

    private func save() {
        guard let (id, run) = live.map({ ($0.guide.id, $0.run) }) ?? finished.map({ ($0.guide.id, $0.run) }) else { return }
        let local = self.local
        let previous = saving
        saving = Task {
            await previous?.value
            try? await local.saveRun(run, for: id)
        }
    }

    static func timeline(of guide: Guide, session: Int) -> Timeline {
        guard guide.sessions.indices.contains(session) else { return Timeline(steps: []) }
        return Timeline(guide.sessions[session])
    }
}

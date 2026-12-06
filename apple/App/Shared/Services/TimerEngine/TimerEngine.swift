import Foundation
import HubCore
import HubDesign
import HubStore
import Observation

#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// Kitchen timers by end instant, with their alarms, saved through `LocalState` (ARCHITECTURE §4,
/// DESIGN §7.8), and the kitchen's other device state: the ingredients ticked and the step
/// reached in each recipe or guide (`check:` and `cook:` in `local.json`). The Perso hero (A8),
/// the Live Activity (A20), the menu bar (A21), the intents and controls (A19) and the Mac
/// sidebar (A7) read it.
///
/// Time is the wall clock, never `HubClock`: a timer counts down in mock mode too.
@Observable @MainActor
final class TimerEngine {
    /// The recipe or guide followed step by step most recently, while that is under 6 hours old.
    struct Cooking: Hashable, Sendable {
        static let lifetime: TimeInterval = 6 * 3600

        let guideID: String
        let step: Int
        let updated: Date
    }

    /// A timer that ended this recently rings again when the app comes back: the person most
    /// likely opened the app from its alarm. An older one already rang through the system.
    static let ringAgainWindow: TimeInterval = 60

    private(set) var board = TimerBoard()
    /// Counts the alarm's repeats while a timer rings: rows wiggle on each change.
    private(set) var ringPulse = 0
    /// The step saved per guide (`cook:<guideId>`).
    private(set) var cookingSteps: [String: LocalSnapshot.Cooking] = [:]
    /// The ingredients ticked per guide, by index (`check:<guideId>`).
    private(set) var checks: [String: Set<Int>] = [:]

    @ObservationIgnored private let local: LocalState
    @ObservationIgnored private let alarms = TimerAlarms()
    @ObservationIgnored private var audio = AudioCues()
    @ObservationIgnored private var speech = Speech()
    @ObservationIgnored private var haptics = Haptics()
    @ObservationIgnored private weak var toasts: ToastCenter?
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var ringer: Task<Void, Never>?
    @ObservationIgnored private var ringGeneration = 0
    /// The ended timers the app itself is ringing for. An ended timer outside it is shown as
    /// ended but stays silent (it rang through the system while the app was away).
    @ObservationIgnored private var sounding: Set<String> = []
    /// Every write to `local.json`, in order, behind the first read of it.
    @ObservationIgnored private var writes: Task<Void, Never>?
    @ObservationIgnored private var restoring: Task<Void, Never>?
    @ObservationIgnored private var askedForAlarms = false
    @ObservationIgnored private var lifecycle: [any NSObjectProtocol] = []

    init(local: LocalState) {
        self.local = local
        observeLifecycle()
        alarms.onChange = { [weak self] in self?.applySystemStops() }
        let restoring = Task<Void, Never> { [weak self] in await self?.restore() }
        self.restoring = restoring
        writes = restoring
    }

    var hasLive: Bool { !board.timers.isEmpty }

    /// A stepper followed in the last 6 hours: the Now bar shows it.
    var cooking: Cooking? {
        let now = Date()
        return cookingSteps
            .filter { now.timeIntervalSince($0.value.updated) < Cooking.lifetime }
            .max { $0.value.updated < $1.value.updated }
            .map { Cooking(guideID: $0.key, step: $0.value.step, updated: $0.value.updated) }
    }

    var hasLiveCooking: Bool { cooking != nil }

    /// The audio, speech, haptics and toasts of the app model, instead of the engine's own
    /// silent stand-ins. `AppModel` calls it once at launch; calling it again is harmless.
    func connect(audio: AudioCues, speech: Speech, haptics: Haptics, toasts: ToastCenter) {
        self.audio = audio
        self.speech = speech
        self.haptics = haptics
        self.toasts = toasts
    }

    // MARK: Timers

    @discardableResult
    func start(key: String, label: String, guide: String, seconds: TimeInterval) -> TimerBoard.StartResult? {
        guard seconds > 0 else { return nil }
        let result = board.start(key: key, label: label, guide: guide, seconds: seconds, at: Date())
        switch result {
        case .started:
            haptics.play(.success)
            changed()
            if !askedForAlarms {
                askedForAlarms = true
                Task { _ = await requestAlarmAuthorization() }
            }
        case .alreadyRunning(let timer):
            toasts?.show(ToastItem(TimersCopy.alreadyRunning(timer.label), symbol: "timer", symbolColor: .hub.domainRecipes))
        }
        return result
    }

    func pause(_ key: String) {
        board.pause(key, at: Date())
        changed()
    }

    func resume(_ key: String) {
        board.resume(key, at: Date())
        changed()
    }

    /// The board is ticked first: from the Live Activity, a timer past its end may not have
    /// been marked as ringing yet, and "+1 min" must give it a fresh minute.
    func addMinute(_ key: String) {
        let now = Date()
        _ = board.tick(at: now)
        board.add(60, to: key, at: now)
        changed()
    }

    /// Returns once the saved timers are on the board (a launch in the background for a Live
    /// Activity button acts on them).
    func restored() async {
        await restoring?.value
    }

    func cancel(_ key: String) {
        board.remove(key)
        changed()
    }

    /// Stops a ringing timer. The board is ticked first: called from the notification's
    /// "Arrêter" while the app was suspended, the timer has ended without the engine noticing.
    func dismiss(_ key: String) {
        _ = board.tick(at: Date())
        guard board[key]?.done == true else { return }
        board.remove(key)
        changed()
    }

    /// Stops every ringing timer at once (the alarm's own "Arrêter").
    func dismissAll() {
        _ = board.tick(at: Date())
        for timer in board.ringing { board.remove(timer.key) }
        changed()
    }

    /// Puts back a timer cancelled a moment ago ("Minuteur annulé · Annuler").
    func reinstate(_ timer: KitchenTimer) {
        guard board[timer.key] == nil else { return }
        board = TimerBoard(timers: board.timers + [timer])
        changed()
    }

    /// The timers of one guide, by step index, for the overview and the stepper.
    func timer(guideID: String, step: Int) -> KitchenTimer? {
        board[KitchenTimer.stepKey(guideID: guideID, step: step)]
    }

    func timers(of guideID: String) -> [KitchenTimer] {
        board.timers.filter { $0.key.hasPrefix("\(guideID):") }
    }

    /// Asks for AlarmKit, from onboarding (A7) or the first timer.
    func requestAlarmAuthorization() async -> Bool {
        await alarms.requestAuthorization()
    }

    // MARK: Cooking

    func savedStep(for guideID: String) -> Int? {
        cookingSteps[guideID]?.step
    }

    func saveCooking(guideID: String, step: Int) {
        let entry = LocalSnapshot.Cooking(step: step, updated: Date())
        cookingSteps[guideID] = entry
        persist { try await $0.saveCooking(entry, for: guideID) }
    }

    /// "Terminé", "Recommencer" or "Arrêter le pas à pas": the saved step goes.
    func finishCooking(guideID: String) {
        cookingSteps[guideID] = nil
        persist { try await $0.saveCooking(nil, for: guideID) }
    }

    func checks(for guideID: String) -> Set<Int> {
        checks[guideID] ?? []
    }

    func toggleCheck(_ index: Int, for guideID: String) {
        var set = checks(for: guideID)
        if set.contains(index) { set.remove(index) } else { set.insert(index) }
        setChecks(set, for: guideID)
    }

    func setChecks(_ set: Set<Int>, for guideID: String) {
        checks[guideID] = set.isEmpty ? nil : set
        persist { try await $0.saveChecks(set, for: guideID) }
    }

    // MARK: Demo

    /// Fixture state for previews, snapshots and `-HubDemo` screenshots. `.all`: one ringing,
    /// two counting, one paused, and a stepper at step 3. Never called outside mock mode.
    enum DemoContent { case all, timers, cooking }

    func seedDemo(_ content: DemoContent = .all, now: Date = Date()) {
        var demo = TimerBoard()
        if content != .cooking {
            demo.start(key: "poulet-riz-brocoli:1", label: "Riz", guide: "Poulet, riz et brocoli", seconds: 7 * 60 + 42, at: now.addingTimeInterval(-200))
            demo.start(key: "poulet-riz-brocoli:2", label: "Poulet au four", guide: "Poulet, riz et brocoli", seconds: 1200, at: now.addingTimeInterval(-60))
            demo.start(key: "free:demo-oeufs", label: "Œufs mollets", guide: "", seconds: 360, at: now.addingTimeInterval(-61))
            demo.pause("free:demo-oeufs", at: now.addingTimeInterval(-1))
        }
        if content == .all {
            demo.start(key: "detartrer-la-machine-a-cafe:1", label: "Détartrage", guide: "Détartrer la machine à café", seconds: 1200, at: now.addingTimeInterval(-1201))
        }
        _ = demo.tick(at: now)
        board = demo
        if content != .timers {
            cookingSteps["poulet-riz-brocoli"] = LocalSnapshot.Cooking(step: 2, updated: now.addingTimeInterval(-300))
        }
        checks["poulet-riz-brocoli"] = [0, 3]
        scheduleTick()
    }

    // MARK: Running

    /// Runs first in the write chain, so no write can replace the file before it is read. What
    /// changed in the meantime (an intent that started a timer on a cold launch) is kept, and the
    /// saved state fills in around it.
    private func restore() async {
        let saved = await local.value
        let fresh = Set(board.timers.map(\.key))
        board = TimerBoard(timers: saved.timers.timers.filter { !fresh.contains($0.key) } + board.timers)
        cookingSteps = saved.cooking.merging(cookingSteps) { _, new in new }
        checks = saved.checks.merging(checks) { _, new in new }
        let system = alarms.reconcile(ended: endedKeys())
        for key in system.stopped { board.remove(key) }
        if !system.stopped.isEmpty { saveTimers() }
        catchUp(alerting: system.alerting)
        if !isForeground { armSystemAlarms() }
        scheduleTick()
    }

    private func persist(_ write: @escaping @Sendable (LocalState) async throws -> Void) {
        let previous = writes
        let local = local
        writes = Task {
            await previous?.value
            try? await write(local)
        }
    }

    private func saveTimers() {
        let snapshot = board
        persist { try await $0.saveTimers(snapshot) }
    }

    private func changed() {
        sounding.formIntersection(board.ringing.map(\.key))
        saveTimers()
        if sounding.isEmpty { stopRinging() }
        scheduleTick()
        armSystemAlarms()
    }

    private func scheduleTick() {
        ticker?.cancel()
        guard let next = board.alarms.map(\.at).min() else { return }
        ticker = Task { [weak self] in
            // Re-checked at least every 30 s, so a clock change cannot leave a timer silent.
            let delay = min(max(next.timeIntervalSinceNow, 0.02), 30)
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self?.tick()
        }
    }

    private func tick() {
        let expired = board.tick(at: Date())
        if !expired.isEmpty {
            saveTimers()
            // With background runtime the system alarm rings instead; ringing here too would
            // ring twice.
            if isForeground {
                for timer in expired { announce(timer) }
                sounding.formUnion(expired.map(\.key))
                startRinging()
            }
        }
        scheduleTick()
    }

    private func endedKeys() -> Set<String> {
        _ = board.tick(at: Date())
        return Set(board.ringing.map(\.key))
    }

    /// After a time away: the board is ticked, a timer whose system alarm was stopped goes, and
    /// a timer that ended in the last minute, or whose alarm is still ringing, rings here.
    private func catchUp(alerting: Set<String>) {
        let now = Date()
        let expired = board.tick(at: now)
        if !expired.isEmpty { saveTimers() }
        guard isForeground else { return }
        let recent = Set(board.ringing.filter { now.timeIntervalSince($0.end) < Self.ringAgainWindow }.map(\.key))
        for timer in expired where recent.contains(timer.key) { announce(timer) }
        sounding.formUnion(recent.union(alerting).intersection(board.ringing.map(\.key)))
        if !sounding.isEmpty { startRinging() }
    }

    /// A system alarm stopped on the Lock Screen or in the Dynamic Island stops its timer.
    private func applySystemStops() {
        let stopped = alarms.reconcile(ended: endedKeys()).stopped
        guard !stopped.isEmpty else { return }
        for key in stopped { board.remove(key) }
        changed()
    }

    private func announce(_ timer: KitchenTimer) {
        speech.say(TimersCopy.spokenExpiry(timer.label))
        let key = timer.key
        toasts?.show(ToastItem(
            TimersCopy.expiredToast(timer.label),
            symbol: "bell.fill",
            symbolColor: .hub.timerAlarm,
            actionTitle: TimersCopy.stop,
            duration: 6,
            action: { [weak self] in self?.dismiss(key) }
        ))
    }

    private func startRinging() {
        guard ringer == nil else { return }
        ringGeneration &+= 1
        let generation = ringGeneration
        ringer = Task { [weak self] in
            while let self, !Task.isCancelled, !self.sounding.isEmpty {
                self.ringPulse &+= 1
                self.audio.play(.timerAlarm)
                self.haptics.play(.timerAlarm)
                try? await Task.sleep(for: .seconds(2.5))
            }
            if let self, self.ringGeneration == generation { self.ringer = nil }
        }
    }

    private func stopRinging() {
        ringer?.cancel()
        ringer = nil
        audio.stop()
    }

    // MARK: System alarms

    /// Whether the app is on screen and rings by itself. Read from the application state, not
    /// from lifecycle notifications: a launch in the background (a control, an intent, a Live
    /// Activity button) posts none, and its timers must still be armed.
    private var isForeground: Bool {
        #if os(iOS)
        UIApplication.shared.applicationState != .background
        #else
        true
        #endif
    }

    /// In the foreground the app rings by itself; away from it, every running timer, and one
    /// that was ringing when the app left, is handed to AlarmKit (or a time-sensitive
    /// notification), so a locked phone still rings. On the Mac the notifications are always
    /// armed: the app keeps running behind other windows.
    private func armSystemAlarms(handingOff ringing: Set<String> = []) {
        #if os(iOS)
        guard !isForeground else { return }
        #endif
        let now = Date()
        var planned = board.timers.filter { !$0.done && !$0.isPaused }.map { TimerAlarms.Planned(timer: $0, at: $0.end) }
        planned += board.ringing.filter { ringing.contains($0.key) }.map { TimerAlarms.Planned(timer: $0, at: now.addingTimeInterval(2)) }
        alarms.arm(planned)
    }

    private func observeLifecycle() {
        #if os(iOS)
        let center = NotificationCenter.default
        lifecycle.append(center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.didLeaveForeground() }
        })
        lifecycle.append(center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.didReturnToForeground() }
        })
        #endif
    }

    private func didLeaveForeground() {
        let ringing = sounding
        sounding = []
        stopRinging()
        armSystemAlarms(handingOff: ringing)
    }

    private func didReturnToForeground() {
        let system = alarms.reconcile(ended: endedKeys())
        alarms.disarm()
        for key in system.stopped { board.remove(key) }
        if !system.stopped.isEmpty { saveTimers() }
        catchUp(alerting: system.alerting)
        scheduleTick()
    }
}

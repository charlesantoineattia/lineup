import Foundation
import HubCore
import HubIntents
import Observation

/// Starts, updates and ends the workout and timers Live Activities from the two engines' state
/// (ARCHITECTURE §8, DESIGN §11.2), so `WorkoutEngine` and `TimerEngine` need not know
/// ActivityKit, and runs the activities' buttons on the engines. Does nothing on macOS.
@MainActor
final class LiveActivities {
    /// The guide of the run an activity of an earlier launch shows (guide id, session), only
    /// while that run is still saved on the device: the cached copy, else the hub.
    typealias GuideLoader = @MainActor (String, Int) async -> Guide?

    private let workout: WorkoutEngine
    private let timers: TimerEngine
    private let loadGuide: GuideLoader
    private var started = false
    /// Done once the engines hold their saved state and an earlier launch's run was taken up.
    private var ready: Task<Void, Never>?
    #if os(iOS)
        private let driver = LiveActivityDriver()
    #endif

    init(workout: WorkoutEngine, timers: TimerEngine, loadGuide: @escaping GuideLoader = { _, _ in nil }) {
        self.workout = workout
        self.timers = timers
        self.loadGuide = loadGuide
        LiveActivityCommands.shared.setHandler { [weak self] command in
            await self?.perform(command)
        }
        // The shell may call `start()` itself; starting on the next turn covers a shell that
        // does not, and the second call does nothing.
        Task { [weak self] in self?.start() }
    }

    func start() {
        guard !started else { return }
        started = true
        #if os(iOS)
            if let demo = LiveActivityDemo.requested() {
                driver.show(demo)
                return
            }
            driver.adoptRunningActivities()
            observe()
            let adopted = driver.adoptedWorkout
            ready = Task { [weak self] in
                guard let self else { return }
                await self.timers.restored()
                if let adopted { await self.takeUp(adopted) }
                // Before the sweep: the plan must see what the engines hold now, not wait for
                // the observation's next turn.
                self.show(at: .now)
                self.driver.endOrphanTimers()
                self.driver.endOrphanWorkout()
            }
            #if DEBUG
                LiveActivityLifecycleRun.startIfRequested(driver, .init(workout: workout, timers: timers))
            #endif
        #else
            ready = Task { [timers] in await timers.restored() }
        #endif
    }

    /// Runs a button's command once the engines are ready, and returns when the activity shows
    /// what it did.
    func perform(_ command: LiveActivityCommand) async {
        start()
        await ready?.value
        let now = Date()
        switch command {
        case .pauseWorkout: workout.pause()
        case .resumeWorkout: workout.resume()
        case .nextStep, .stepDone: workout.next()
        case .stopTimer(let key):
            // A timer past its end that the engine has not ticked yet rings through the system:
            // "Arrêter" stops it rather than cancelling a running one.
            if let timer = timers.board[key], timer.done || (!timer.isPaused && timer.end <= now) {
                timers.dismiss(key)
            } else {
                timers.cancel(key)
            }
        case .addMinute(let key): timers.addMinute(key)
        }
        #if os(iOS)
            show(at: now)
            await driver.flush()
        #endif
    }

    #if os(iOS)
        private func observe() {
            withObservationTracking {
                show(at: .now)
            } onChange: { [weak self] in
                Task { @MainActor in self?.observe() }
            }
        }

        private func show(at now: Date) {
            driver.showWorkout(live: workout.live, finished: workout.finished, at: now)
            driver.showTimers(timers.board, at: now)
        }

        /// The run the Lock Screen still shows from an earlier launch, taken up again in the
        /// engine (paused on its step, as the runner does), so its buttons act on it.
        private func takeUp(_ attributes: WorkoutActivityAttributes) async {
            guard workout.live == nil, let guide = await loadGuide(attributes.guideID, attributes.session) else { return }
            await workout.open(guide: guide, session: attributes.session)
        }
    #endif
}

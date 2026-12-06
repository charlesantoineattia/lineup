#if os(iOS)
    import ActivityKit
    import Foundation
    import HubCore
    import HubIntents
    import OSLog

    /// The ActivityKit side of `LiveActivities`: `LiveActivityPlan` decides, this sends the
    /// requests, updates and ends in order. It keeps activity ids, not `Activity` values, which
    /// are not `Sendable`: each queued change looks its activity up where it runs.
    @MainActor
    final class LiveActivityDriver {
        private typealias WorkoutContent = ActivityContent<WorkoutActivityAttributes.ContentState>
        private typealias TimersContent = ActivityContent<TimersActivityAttributes.ContentState>

        private static let log = Logger(subsystem: "lineup", category: "LiveActivities")

        private var plan = LiveActivityPlan()
        private var workoutID: String?
        private var timersID: String?
        private var queue: Task<Void, Never>?

        private var enabled: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

        /// The guide and session of an activity left by an earlier launch, for the engine to
        /// take the run up again.
        var adoptedWorkout: WorkoutActivityAttributes? { plan.workout.adopted ? plan.workout.attributes : nil }

        /// ActivityKit calls are async; chaining them keeps an `end` from overtaking an `update`.
        private func enqueue(_ work: @escaping @Sendable () async -> Void) {
            let previous = queue
            queue = Task {
                await previous?.value
                await work()
            }
        }

        /// Returns once every change sent so far has reached the system.
        func flush() async {
            await queue?.value
        }

        private nonisolated static func workoutActivity(_ id: String) -> Activity<WorkoutActivityAttributes>? {
            Activity<WorkoutActivityAttributes>.activities.first { $0.id == id }
        }

        private nonisolated static func timersActivity(_ id: String) -> Activity<TimersActivityAttributes>? {
            Activity<TimersActivityAttributes>.activities.first { $0.id == id }
        }

        private static func isOnScreen(_ state: ActivityState) -> Bool {
            state == .active || state == .stale
        }

        func adoptRunningActivities() {
            let workouts = Activity<WorkoutActivityAttributes>.activities.filter { Self.isOnScreen($0.activityState) }
            let timers = Activity<TimersActivityAttributes>.activities.filter { Self.isOnScreen($0.activityState) }
            let workout = workouts.first { !$0.content.state.isFinished }
            workoutID = workout?.id
            timersID = timers.first?.id
            plan.adopt(workout: workout?.attributes, state: workout?.content.state, timers: timers.first?.content.state)
            let extraWorkouts = workouts.map(\.id).filter { $0 != workoutID }
            let extraTimers = timers.dropFirst().map(\.id)
            Self.log.info("adopted workout \(self.workoutID ?? "none", privacy: .public), timers \(self.timersID ?? "none", privacy: .public)")
            guard !extraWorkouts.isEmpty || !extraTimers.isEmpty else { return }
            enqueue {
                for id in extraWorkouts { await Self.workoutActivity(id)?.end(nil, dismissalPolicy: .immediate) }
                for id in extraTimers { await Self.timersActivity(id)?.end(nil, dismissalPolicy: .immediate) }
            }
        }

        // MARK: Workout

        func showWorkout(live: WorkoutEngine.Live?, finished: WorkoutEngine.Finished?, at now: Date) {
            guard let change = plan.workout(live: live, finished: finished, at: now) else { return }
            apply(change)
        }

        func endOrphanWorkout() {
            if let change = plan.endOrphanWorkout() { apply(change) }
        }

        private func apply(_ change: LiveActivityPlan.WorkoutChange) {
            switch change {
            case .request(let attributes, let state):
                requestWorkout(attributes, state)
            case .replace(let attributes, let state):
                if let old = workoutID {
                    Self.log.info("workout end \(old, privacy: .public) (replaced)")
                    enqueue { await Self.workoutActivity(old)?.end(nil, dismissalPolicy: .immediate) }
                }
                requestWorkout(attributes, state)
            case .update(let state):
                guard let id = workoutID, let attributes = plan.workout.attributes else { return }
                guard Self.workoutActivity(id) != nil else {
                    requestWorkout(attributes, state)
                    return
                }
                let content = Self.workoutContent(state)
                Self.log.info("workout update \(id, privacy: .public): \(state.phase.rawValue, privacy: .public) \(state.exercise, privacy: .public)")
                enqueue { await Self.workoutActivity(id)?.update(content) }
            case .end(let final, let dismissal):
                guard let id = workoutID else { return }
                if dismissal == .immediate { workoutID = nil }
                let content = final.map { WorkoutContent(state: $0, staleDate: nil) }
                let policy = Self.policy(dismissal)
                Self.log.info("workout end \(id, privacy: .public): \(final?.stoppedEarly == true ? "stopped" : (final == nil ? "at once" : "finished"), privacy: .public)")
                enqueue { await Self.workoutActivity(id)?.end(content, dismissalPolicy: policy) }
            }
        }

        private func requestWorkout(_ attributes: WorkoutActivityAttributes, _ state: WorkoutActivityAttributes.ContentState) {
            do {
                guard enabled else { throw CancellationError() }
                let activity = try Activity.request(attributes: attributes, content: Self.workoutContent(state), pushType: nil)
                workoutID = activity.id
                Self.log.info("workout request \(activity.id, privacy: .public): \(state.phase.rawValue, privacy: .public) \(state.exercise, privacy: .public)")
            } catch {
                workoutID = nil
                plan.workoutRequestFailed()
                Self.log.error("workout request failed: \(error.localizedDescription, privacy: .public)")
            }
        }

        private static func workoutContent(_ state: WorkoutActivityAttributes.ContentState) -> WorkoutContent {
            WorkoutContent(state: state, staleDate: LiveActivityContent.staleDate(for: state), relevanceScore: 100)
        }

        // MARK: Timers

        func showTimers(_ board: TimerBoard, at now: Date) {
            guard let change = plan.timers(board, at: now) else { return }
            apply(change)
        }

        func endOrphanTimers() {
            if let change = plan.endOrphanTimers() { apply(change) }
        }

        private func apply(_ change: LiveActivityPlan.TimersChange) {
            switch change {
            case .request(let state):
                requestTimers(state)
            case .update(let state):
                guard let id = timersID, Self.timersActivity(id) != nil else {
                    requestTimers(state)
                    return
                }
                // No alert: the engine rings in the foreground and AlarmKit (or a time-sensitive
                // notification) away from it, and an alert always comes with a sound.
                let content = Self.timersContent(state)
                Self.log.info("timers update \(id, privacy: .public): \(state.timers.count) shown, ringing \(state.isRinging)")
                enqueue { await Self.timersActivity(id)?.update(content) }
            case .end:
                guard let id = timersID else { return }
                timersID = nil
                Self.log.info("timers end \(id, privacy: .public)")
                enqueue { await Self.timersActivity(id)?.end(nil, dismissalPolicy: .immediate) }
            }
        }

        private func requestTimers(_ state: TimersActivityAttributes.ContentState) {
            do {
                guard enabled else { throw CancellationError() }
                let activity = try Activity.request(attributes: TimersActivityAttributes(), content: Self.timersContent(state), pushType: nil)
                timersID = activity.id
                Self.log.info("timers request \(activity.id, privacy: .public): \(state.timers.count) shown")
            } catch {
                timersID = nil
                plan.timersRequestFailed()
                Self.log.error("timers request failed: \(error.localizedDescription, privacy: .public)")
            }
        }

        private static func timersContent(_ state: TimersActivityAttributes.ContentState) -> TimersContent {
            TimersContent(state: state, staleDate: state.lead?.countdown?.upperBound, relevanceScore: state.isRinging ? 100 : 50)
        }

        private static func policy(_ dismissal: LiveActivityPlan.Dismissal) -> ActivityUIDismissalPolicy {
            switch dismissal {
            case .immediate: .immediate
            case .after(let date): .after(date)
            }
        }

        // MARK: Demo

        /// Mock mode only: clears any activity, then puts the requested samples up.
        func show(_ demo: LiveActivityDemo) {
            let workouts = Activity<WorkoutActivityAttributes>.activities.map(\.id)
            let timers = Activity<TimersActivityAttributes>.activities.map(\.id)
            enqueue {
                for id in workouts { await Self.workoutActivity(id)?.end(nil, dismissalPolicy: .immediate) }
                for id in timers { await Self.timersActivity(id)?.end(nil, dismissalPolicy: .immediate) }
            }
            let workout = demo.workout
            let timerState = demo.timers
            enqueue { @MainActor [weak self] in
                guard let self, self.enabled else { return }
                if let workout {
                    self.workoutID = (try? Activity.request(
                        attributes: workout.attributes, content: WorkoutContent(state: workout.state, staleDate: nil),
                        pushType: nil))?.id
                }
                if let timerState {
                    self.timersID = (try? Activity.request(
                        attributes: TimersActivityAttributes(), content: TimersContent(state: timerState, staleDate: nil),
                        pushType: nil))?.id
                }
            }
        }

        /// What is on screen, for the mock lifecycle run's log.
        func logActivities(_ label: String) {
            let workouts = Activity<WorkoutActivityAttributes>.activities.map { "\($0.id.prefix(8)) \($0.activityState)" }
            let timers = Activity<TimersActivityAttributes>.activities.map { "\($0.id.prefix(8)) \($0.activityState)" }
            Self.log.info("\(label, privacy: .public): workout [\(workouts.joined(separator: ", "), privacy: .public)] timers [\(timers.joined(separator: ", "), privacy: .public)]")
        }
    }
#endif

#if DEBUG && os(iOS)
    import Foundation
    import HubCore
    import HubFixtures
    import HubIntents

    /// Mock mode only: drives the real engines through a Live Activity's whole life, the buttons
    /// going through the same command path as a tap, and logs what ActivityKit holds after each
    /// step (category `LiveActivities`). Nothing can tap a simulator from the command line, so
    /// this is how the request, update and end path is run there.
    ///
    /// `-HubMock 1 -HubLiveActivityRun full`: a session and four timers from start to end.
    /// `-HubLiveActivityRun keep`: leaves a session and timers up, for a relaunch to adopt.
    /// `-HubLiveActivityRun cancel`: after a relaunch, cancels the restored timers and the run.
    @MainActor
    enum LiveActivityLifecycleRun {
        struct Engines {
            let workout: WorkoutEngine
            let timers: TimerEngine
        }

        static func startIfRequested(
            _ driver: LiveActivityDriver, _ model: Engines, arguments: [String] = ProcessInfo.processInfo.arguments
        ) {
            guard let i = arguments.firstIndex(of: "-HubLiveActivityRun"), arguments.indices.contains(i + 1),
                  let m = arguments.firstIndex(of: "-HubMock"), arguments.indices.contains(m + 1), arguments[m + 1] == "1"
            else { return }
            let mode = arguments[i + 1]
            Task { await run(mode, driver, model) }
        }

        private static func run(_ mode: String, _ driver: LiveActivityDriver, _ model: Engines) async {
            let commands = LiveActivityCommands.shared
            func step(_ label: String, wait seconds: Double = 1.5) async {
                try? await Task.sleep(for: .seconds(seconds))
                await driver.flush()
                driver.logActivities(label)
            }

            await model.timers.restored()
            switch mode {
            case "cancel":
                await step("relaunched")
                for timer in model.timers.board.timers { model.timers.cancel(timer.key) }
                await step("timers cancelled")
                model.workout.discard()
                await step("run dropped")
                return
            default:
                break
            }

            guard let guide = try? Fixtures.decode(GuideResponse.self, from: "guide-workout").guide else { return }
            model.timers.seedDemo(.timers)
            model.timers.start(key: "free:lifecycle", label: "Test", guide: "", seconds: 4)
            model.workout.start(guide: guide, session: 0)
            await step("started")
            await commands.run(.nextStep)
            await step("next")
            await commands.run(.pauseWorkout)
            await step("paused")
            await commands.run(.resumeWorkout)
            await step("resumed", wait: 3)
            await commands.run(.addMinute(key: "free:lifecycle"))
            await step("+1 min on the ringing timer")
            if mode == "keep" { return }
            await commands.run(.stopTimer(key: "free:lifecycle"))
            await step("timer stopped")
            model.workout.finish()
            await step("session stopped")
            model.workout.discard()
            await step("bilan dropped")
            for timer in model.timers.board.timers { model.timers.cancel(timer.key) }
            await step("timers cancelled")
        }
    }
#endif

import AppIntents
import Foundation

/// The Live Activity buttons' intents run in the app's process on iOS. macOS has no Live
/// Activities; there they are plain intents so the shared views still build for the snapshots.
#if os(iOS)
    public typealias LiveActivityButtonIntent = LiveActivityIntent
#else
    public typealias LiveActivityButtonIntent = AppIntent
#endif

/// What a Live Activity button asks the app to do. The app's `LiveActivities` service maps each
/// command onto `WorkoutEngine` and `TimerEngine`.
public enum LiveActivityCommand: Hashable, Sendable {
    case pauseWorkout
    case resumeWorkout
    case nextStep
    /// "Fait" on a reps step: the round is done, on to the next step.
    case stepDone
    /// "Arrêter": stops a ringing timer, or cancels a running one.
    case stopTimer(key: String)
    case addMinute(key: String)
}

/// The seam between the intents, which run in the app's process when a Live Activity button is
/// tapped, and the engines. `run` returns once the handler has applied the command and the
/// activity shows the result, so the system does not suspend the app with the old state on
/// screen. A command that arrives before the app registered its handler (the system launched
/// the app in the background for it) waits for the handler.
@MainActor
public final class LiveActivityCommands {
    public typealias Handler = @MainActor (LiveActivityCommand) async -> Void

    public static let shared = LiveActivityCommands()

    private var handler: Handler?
    private var pending: [(command: LiveActivityCommand, done: CheckedContinuation<Void, Never>)] = []

    public func setHandler(_ handler: @escaping Handler) {
        self.handler = handler
        let waiting = pending
        pending = []
        guard !waiting.isEmpty else { return }
        Task { @MainActor in
            for entry in waiting {
                await handler(entry.command)
                entry.done.resume()
            }
        }
    }

    public func run(_ command: LiveActivityCommand) async {
        if let handler {
            await handler(command)
            return
        }
        await withCheckedContinuation { pending.append((command, $0)) }
    }
}

public struct PauseWorkoutActivityIntent: LiveActivityButtonIntent {
    public static let title: LocalizedStringResource = LocalizedStringResource(
        "liveactivities.intent.pause", defaultValue: "Mettre la séance en pause", table: "LiveActivities")
    public static let isDiscoverable = false

    public init() {}

    public func perform() async throws -> some IntentResult {
        await LiveActivityCommands.shared.run(.pauseWorkout)
        return .result()
    }
}

public struct ResumeWorkoutActivityIntent: LiveActivityButtonIntent {
    public static let title: LocalizedStringResource = LocalizedStringResource(
        "liveactivities.intent.resume", defaultValue: "Reprendre la séance", table: "LiveActivities")
    public static let isDiscoverable = false

    public init() {}

    public func perform() async throws -> some IntentResult {
        await LiveActivityCommands.shared.run(.resumeWorkout)
        return .result()
    }
}

public struct NextWorkoutStepIntent: LiveActivityButtonIntent {
    public static let title: LocalizedStringResource = LocalizedStringResource(
        "liveactivities.intent.next", defaultValue: "Passer à l’étape suivante", table: "LiveActivities")
    public static let isDiscoverable = false

    public init() {}

    public func perform() async throws -> some IntentResult {
        await LiveActivityCommands.shared.run(.nextStep)
        return .result()
    }
}

public struct CompleteWorkoutStepIntent: LiveActivityButtonIntent {
    public static let title: LocalizedStringResource = LocalizedStringResource(
        "liveactivities.intent.done", defaultValue: "Marquer l’exercice comme fait", table: "LiveActivities")
    public static let isDiscoverable = false

    public init() {}

    public func perform() async throws -> some IntentResult {
        await LiveActivityCommands.shared.run(.stepDone)
        return .result()
    }
}

public struct StopTimerIntent: LiveActivityButtonIntent {
    public static let title: LocalizedStringResource = LocalizedStringResource(
        "liveactivities.intent.stop", defaultValue: "Arrêter le minuteur", table: "LiveActivities")
    public static let isDiscoverable = false

    @Parameter(title: LocalizedStringResource("liveactivities.intent.timer", defaultValue: "Minuteur", table: "LiveActivities"))
    public var key: String

    public init() {}

    public init(key: String) {
        self.key = key
    }

    public func perform() async throws -> some IntentResult {
        await LiveActivityCommands.shared.run(.stopTimer(key: key))
        return .result()
    }
}

public struct AddTimerMinuteIntent: LiveActivityButtonIntent {
    public static let title: LocalizedStringResource = LocalizedStringResource(
        "liveactivities.intent.add-minute", defaultValue: "Ajouter une minute au minuteur", table: "LiveActivities")
    public static let isDiscoverable = false

    @Parameter(title: LocalizedStringResource("liveactivities.intent.timer", defaultValue: "Minuteur", table: "LiveActivities"))
    public var key: String

    public init() {}

    public init(key: String) {
        self.key = key
    }

    public func perform() async throws -> some IntentResult {
        await LiveActivityCommands.shared.run(.addMinute(key: key))
        return .result()
    }
}

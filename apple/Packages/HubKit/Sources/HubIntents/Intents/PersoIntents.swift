import AppIntents
import Foundation
import HubCore

// Meals, workouts and timers (DESIGN §11.3, §11.4): each opens the app where the action is
// done, since the camera, the runner and the timers live there. They run in the foreground
// and hand their link over through `PendingLink`.

public struct MealPhotoIntent: AppIntent {
    public static let title: LocalizedStringResource = "Photo du repas"
    public static let supportedModes: IntentModes = .foreground(.immediate)
    public static let description = IntentDescription("Ouvre l'appareil photo du journal alimentaire pour le repas en cours.")

    public init() {}

    public func perform() async throws -> some IntentResult {
        try IntentRuntime.current().require(.meals)
        return PendingLink.open(HubLinks.meals(LocalDay.today(), new: .photo))
    }
}

public struct LogMealIntent: AppIntent {
    public static let title: LocalizedStringResource = "Noter un repas"
    public static let supportedModes: IntentModes = .foreground(.immediate)
    public static let description = IntentDescription("Ouvre le journal alimentaire sur un nouveau repas à décrire.")

    public init() {}

    public func perform() async throws -> some IntentResult {
        try IntentRuntime.current().require(.meals)
        return PendingLink.open(HubLinks.meals(LocalDay.today(), new: .text))
    }
}

/// "Démarrer la séance <programme>": the next session of the programme, or the one asked for.
public struct StartWorkoutIntent: AppIntent {
    public static let title: LocalizedStringResource = "Démarrer la séance"
    public static let supportedModes: IntentModes = .foreground(.immediate)
    public static let description = IntentDescription("Lance le minuteur de séance sur un programme de sport.")

    @Parameter(title: "Programme")
    public var programme: GuideEntity

    @Parameter(title: "Séance", description: "Le numéro de la séance ; sans numéro, la suivante.", inclusiveRange: (1, 20))
    public var session: Int?

    public init() {}

    public static var parameterSummary: some ParameterSummary {
        Summary("Démarrer \(\.$programme)") {
            \.$session
        }
    }

    public func perform() async throws -> some IntentResult {
        try IntentRuntime.current().require(.guides)
        guard programme.kind == .workout else { throw IntentFailure.notAProgramme(programme.title) }
        guard !programme.sessions.isEmpty else { throw IntentFailure.noSession(programme.title) }
        let index: Int
        if let session {
            index = min(max(session - 1, 0), programme.sessions.count - 1)
        } else {
            let model = await WidgetLoader(runtime: .current()).workout()
            if case .resume(let id, let next, _) = model.next, id == programme.id {
                index = next
            } else if case .start(let id, let next, _) = model.next, id == programme.id {
                index = next
            } else {
                index = 0
            }
        }
        return PendingLink.open(HubLinks.workout(guideID: programme.id, session: index))
    }
}

/// The control "Reprendre la séance": the run left within its 6 hours, else the next session.
public struct ResumeWorkoutIntent: AppIntent {
    public static let title: LocalizedStringResource = "Reprendre la séance"
    public static let supportedModes: IntentModes = .foreground(.immediate)
    public static let description = IntentDescription("Reprend la séance en cours, ou démarre la suivante du programme.")

    public init() {}

    public func perform() async throws -> some IntentResult {
        try IntentRuntime.current().require(.guides)
        let model = await WidgetLoader(runtime: .current()).workout()
        return PendingLink.open(model.link ?? HubLinks.today)
    }
}

/// "Lancer un minuteur de <durée>".
public struct StartTimerIntent: AppIntent {
    public static let title: LocalizedStringResource = "Lancer un minuteur"
    public static let supportedModes: IntentModes = .foreground(.immediate)
    public static let description = IntentDescription("Lance un minuteur de cuisine dans Lineup.")

    /// No default: Siri asks "Combien de temps ?" (DESIGN §11.4); the control passes 5 min.
    @Parameter(title: "Durée", defaultUnit: .minutes, supportsNegativeNumbers: false, requestValueDialog: "Combien de temps ?")
    public var duration: Measurement<UnitDuration>

    public init() {}

    public init(minutes: Double) {
        duration = Measurement(value: minutes, unit: .minutes)
    }

    public static var parameterSummary: some ParameterSummary {
        Summary("Lancer un minuteur de \(\.$duration)")
    }

    public func perform() async throws -> some IntentResult {
        let seconds = Int(duration.converted(to: .seconds).value.rounded())
        return PendingLink.open(HubLinks.newTimer(seconds: seconds))
    }
}

public struct OpenGuideIntent: OpenIntent {
    public static let title: LocalizedStringResource = "Ouvrir un programme ou une recette"
    public static let supportedModes: IntentModes = .foreground(.immediate)
    public static let isDiscoverable = false

    @Parameter(title: "Programme ou recette")
    public var target: GuideEntity

    public init() {}

    public func perform() async throws -> some IntentResult {
        PendingLink.open(HubLinks.guide(target.id))
    }
}

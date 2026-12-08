import Foundation
import HubCore
import HubDesign

/// The runner's and the Bilan's words (`Runner.xcstrings`).
enum RunnerCopy {
    static func string(_ key: String.LocalizationValue) -> String {
        String(localized: key, table: "Runner", bundle: Bundle.main.inAppLanguage, locale: .hub)
    }

    /// "Gainage. 40 secondes", "Pompes. 12 répétitions".
    static func spokenWork(_ exercise: ExercisePlan) -> String {
        var amount: [String] = []
        if !exercise.reps.isEmpty { amount.append(ExercisePlan(name: "", reps: exercise.reps).amount) }
        if exercise.duration > 0 { amount.append(spokenDuration(exercise.duration)) }
        return string("runner.speech.work \(exercise.name) \(amount.joined(separator: ", "))")
    }

    /// "Repos. Ensuite, Rowing haltère", or the phase alone before the last rest.
    static func spokenRest(_ kind: Timeline.Step.Kind, next: String?) -> String {
        guard let next else { return kind.label }
        return string("runner.speech.rest \(kind.label) \(next)")
    }

    /// "40 secondes", "1 minute 30", "2 minutes".
    static func spokenDuration(_ seconds: Int) -> String {
        guard seconds >= 60 else { return string("runner.speech.seconds \(seconds)") }
        let minutes = string("runner.speech.minutes \(seconds / 60)")
        return seconds % 60 == 0 ? minutes : "\(minutes) \(seconds % 60)"
    }

    static let separator = " · "

    /// "Ressenti · Pompes · Tour 2/3".
    static func effortTitle(_ name: String, round: Int, of rounds: Int) -> String {
        rounds > 1 ? string("runner.effort.title \(name) \(round) \(rounds)") : string("runner.effort.title-single \(name)")
    }

    static var isMac: Bool {
        #if os(macOS)
        true
        #else
        false
        #endif
    }
}

import Foundation
import HubCore

/// The words of the workout components (`Workout.xcstrings` in HubDesign).
public enum WorkoutCopy {
    public static func string(_ key: String.LocalizationValue) -> String {
        String(localized: key, table: "Workout", bundle: Bundle.module.inAppLanguage, locale: .hub)
    }

    public static var effortLabel: String { string("workout.effort.label") }
    public static var unrated: String { string("workout.effort.unrated") }
    public static var feelingLabel: String { string("workout.feeling.label") }
    public static var skip: String { string("workout.sheet.skip") }
    public static var save: String { string("workout.sheet.save") }
    public static var clear: String { string("workout.sheet.clear") }
    public static var notePlaceholder: String { string("workout.sheet.note") }
    public static var hint: String { string("workout.sheet.hint") }

    /// "7 sur 10, Dur".
    public static func effortValue(_ rpe: Int) -> String {
        string("workout.effort.value \(rpe) \(EffortScale.word(rpe) ?? "")")
    }

    /// "T1".
    public static func roundShort(_ round: Int) -> String {
        string("workout.round.short \(round)")
    }

    /// "Tour 1, effort 7", "Tour 1, note seulement", "Tour 1, pas noté".
    public static func pillLabel(round: Int, rpe: Int?, hasNote: Bool) -> String {
        if let rpe {
            return hasNote ? string("workout.pill.rated-note \(round) \(rpe)") : string("workout.pill.rated \(round) \(rpe)")
        }
        return hasNote ? string("workout.pill.note \(round)") : string("workout.pill.unrated \(round)")
    }
}

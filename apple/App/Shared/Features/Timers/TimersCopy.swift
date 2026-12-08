import Foundation
import HubCore
import HubDesign

/// The words of Minuteurs, the timer buttons and the Now bar (`Timers.xcstrings`).
enum TimersCopy {
    static func string(_ key: String.LocalizationValue) -> String {
        String(localized: key, table: "Timers", bundle: Bundle.main.inAppLanguage, locale: .hub)
    }

    static var title: String { string("timers.title") }
    static var newTimer: String { string("timers.new") }
    static var empty: String { string("timers.empty") }
    static var emptyDetail: String { string("timers.empty.detail") }
    static var ringingSection: String { string("timers.section.ringing") }
    static var runningSection: String { string("timers.section.running") }
    static var quickSection: String { string("timers.section.quick") }
    static var otherDuration: String { string("timers.quick.custom") }
    static var stop: String { string("timers.stop") }
    static var pause: String { string("timers.pause") }
    static var resume: String { string("timers.resume") }
    static var cancelTimer: String { string("timers.cancel") }
    static var addMinute: String { string("timers.add_minute") }
    static var addMinuteSpoken: String { string("timers.add_minute.spoken") }
    static var cancelled: String { string("timers.cancelled") }
    static var paused: String { string("timers.paused") }
    static var ringing: String { string("timers.ringing") }
    static var freeTimer: String { string("timers.free") }
    static var duration: String { string("timers.new.duration") }
    static var name: String { string("timers.new.label") }
    static var namePlaceholder: String { string("timers.new.label.placeholder") }
    static var start: String { string("timers.new.start") }
    static var presets: String { string("timers.new.presets") }
    static var hoursUnit: String { string("timers.unit.hours") }
    static var minutesUnit: String { string("timers.unit.minutes") }
    static var secondsUnit: String { string("timers.unit.seconds") }
    static var nowBarOpen: String { string("timers.nowbar.open") }

    /// « Cuisson des pâtes » tourne déjà.
    static func alreadyRunning(_ label: String) -> String { string("timers.already_running \(label)") }
    /// Cuisson des pâtes : c'est l'heure !
    static func expiredToast(_ label: String) -> String { string("timers.expired \(label)") }
    /// Cuisson des pâtes, c'est l'heure
    static func spokenExpiry(_ label: String) -> String { string("timers.spoken_expiry \(label)") }
    /// "Minuteur 5 min", the label of a free timer left unnamed.
    static func defaultLabel(seconds: Int) -> String { string("timers.default_label \(Formatters.duration(seconds))") }
    /// "5 min · Riz", the timer button of a step.
    static func button(seconds: Int, label: String) -> String {
        string("timers.button \(Formatters.duration(seconds)) \(label)")
    }
    static func buttonSpoken(seconds: Int, label: String) -> String {
        string("timers.button.spoken \(label) \(Formatters.duration(seconds))")
    }
    /// "7 min 42 restantes".
    static func remaining(_ seconds: TimeInterval) -> String {
        string("timers.remaining \(Formatters.duration(Int(seconds.rounded(.up))))")
    }
    /// "+2": the other live things behind the one the Now bar shows.
    static func more(_ count: Int) -> String { string("timers.more \(count)") }
    static func moreSpoken(_ count: Int) -> String { string("timers.more.spoken \(count)") }
}

import Foundation

/// The French words of Aujourd'hui that the widgets and the menu bar share with the app, read
/// from `Resources/TodayCore.xcstrings`.
enum TodayText {
    static func string(_ value: String.LocalizationValue) -> String {
        String(localized: value, table: "TodayCore", bundle: .module, locale: CoreText.french)
    }

    /// "9 h", "17 h 30".
    static func time(_ time: LocalTime) -> String {
        time.minute == 0
            ? string("today.time.hours \(time.hour)")
            : string("today.time.hours-minutes \(time.hour) \(String(format: "%02d", time.minute))")
    }

    /// "14:32", the time of a check.
    static func clock(_ date: Date, in timeZone: TimeZone) -> String {
        var style = Date.FormatStyle.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)
        style.locale = CoreText.french
        style.timeZone = timeZone
        return date.formatted(style)
    }

    /// "aujourd'hui", "hier", "demain", "mardi" within the week around `today`, else "24 nov.".
    static func relativeDay(_ day: LocalDay, today: LocalDay) -> String {
        switch today.days(until: day) {
        case 0: return string("today.day.today")
        case -1: return string("today.day.yesterday")
        case 1: return string("today.day.tomorrow")
        case -6...6:
            var style = Date.FormatStyle.dateTime.weekday(.wide)
            style.locale = CoreText.french
            style.timeZone = .gmt
            style.calendar = .gregorianGMT
            return day.noon(in: .gmt).formatted(style).lowercased()
        default:
            return Formatters.dayAndMonth(day, today: today)
        }
    }
}

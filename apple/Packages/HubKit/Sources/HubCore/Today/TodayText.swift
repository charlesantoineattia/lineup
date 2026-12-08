import Foundation

/// The words of Aujourd'hui that the widgets and the menu bar share with the app, read
/// from `Resources/TodayCore.xcstrings`.
enum TodayText {
    static func string(_ value: String.LocalizationValue) -> String {
        String(localized: value, table: "TodayCore", bundle: Bundle.module.inAppLanguage, locale: CoreText.locale)
    }

    /// "9 h", "17 h 30" in French; the platform's clock time elsewhere ("9:00 AM").
    static func time(_ time: LocalTime) -> String {
        guard HubLanguage.isFrench else { return Formatters.clockTime(time) }
        return time.minute == 0
            ? string("today.time.hours \(time.hour)")
            : string("today.time.hours-minutes \(time.hour) \(String(format: "%02d", time.minute))")
    }

    /// "14:32", the time of a check ("2:32 PM" where the locale says so).
    static func clock(_ date: Date, in timeZone: TimeZone) -> String {
        var style = HubLanguage.isFrench
            ? Date.FormatStyle.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)
            : Date.FormatStyle.dateTime.hour().minute()
        style.locale = CoreText.locale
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
            style.locale = CoreText.locale
            style.timeZone = .gmt
            style.calendar = .gregorianGMT
            let weekday = day.noon(in: .gmt).formatted(style)
            return HubLanguage.isFrench ? weekday.lowercased() : weekday
        default:
            return Formatters.dayAndMonth(day, today: today)
        }
    }
}

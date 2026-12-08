import Foundation
import HubCore
import HubDesign

/// The words of the widgets, controls and intents (`Widgets.xcstrings`, ARCHITECTURE §10).
public enum WidgetCopy {
    public static func string(_ key: String.LocalizationValue) -> String {
        String(localized: key, table: "Widgets", bundle: Bundle.module.inAppLanguage, locale: .hub)
    }

    /// The Today sentence (DESIGN §5): "Rien ne t'attend.", "Une chose t'attend.",
    /// "3 choses t'attendent.".
    public static func sentence(_ count: Int) -> String {
        switch count {
        case ...0: string("widgets.sentence.none")
        case 1: string("widgets.sentence.one")
        default: string("widgets.sentence.many \(count)")
        }
    }

    /// Under the big count of the small widget: "chose t'attend", "choses t'attendent".
    public static func countCaption(_ count: Int) -> String {
        count == 1 ? string("widgets.count.caption.one") : string("widgets.count.caption.many")
    }

    /// The context phrase of an overview row ("CI à réparer").
    public static func reason(_ reason: AttentionReason) -> String {
        reason == .unknown ? "" : String(localized: String.LocalizationValue(reason.copyKey), table: "Widgets", bundle: Bundle.module.inAppLanguage, locale: .hub)
    }

    /// "14 h", "19 h 30": the spoken-style time of the Lock Screen line; the platform's clock
    /// time outside French ("7:30 PM").
    public static func hour(_ date: Date, calendar: Calendar = .hub) -> String {
        guard HubLanguage.isFrench else { return RelativeAge(calendar: calendar).clock(date) }
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let hour = parts.hour ?? 0
        let minute = parts.minute ?? 0
        return minute == 0 ? string("widgets.hour \(hour)") : string("widgets.hour.minutes \(hour) \(String(format: "%02d", minute))")
    }

    /// "à 19:30", "demain à 9:00", "lun. 1 déc. à 10:00".
    public static func when(_ date: Date, now: Date, calendar: Calendar = .hub) -> String {
        let clock = RelativeAge(calendar: calendar).clock(date)
        if calendar.isDate(date, inSameDayAs: now) { return string("widgets.when.today \(clock)") }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: tomorrow) {
            return string("widgets.when.tomorrow \(clock)")
        }
        var style = Date.FormatStyle(locale: .hub, calendar: calendar).weekday(.abbreviated).day().month(.abbreviated)
        style.timeZone = calendar.timeZone
        return string("widgets.when.day \(date.formatted(style)) \(clock)")
    }

    public static func sourceName(_ source: Source) -> String {
        switch source {
        case .github: CommonCopy.string("source.github")
        case .ado: CommonCopy.string("source.work")
        case .notes: string("widgets.source.notes")
        case .kb: CommonCopy.string("source.kb")
        case .unknown: ""
        }
    }
}

import Foundation
import HubCore

/// Relative ages in the app's language, from the `Common` table: "2 h", "il y a 4 min", "hier".
public struct RelativeAge: Sendable {
    public var calendar: Calendar

    public init(calendar: Calendar = .hub) {
        self.calendar = calendar
    }

    enum Bucket: Equatable {
        case now
        case minutes(Int)
        case hours(Int)
        case yesterday
        case days(Int)
        case date(Date)
    }

    func bucket(_ date: Date, now: Date) -> Bucket {
        let seconds = max(now.timeIntervalSince(date), 0)
        let minutes = Int(seconds / 60)
        let hours = Int(seconds / 3600)
        if minutes < 1 { return .now }
        if minutes < 60 { return .minutes(minutes) }
        if calendar.isDate(date, inSameDayAs: now) || hours < 6 { return .hours(hours) }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) {
            return .yesterday
        }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        if days < 7 { return .days(max(days, 2)) }
        return .date(date)
    }

    /// Trailing meta of a row: "à l'instant", "4 min", "2 h", "hier", "3 j", "26 nov.".
    public func compact(_ date: Date, now: Date = HubClock.now) -> String {
        switch bucket(date, now: now) {
        case .now: CommonCopy.string("age.now")
        case .minutes(let n): CommonCopy.string("age.minutes \(n)")
        case .hours(let n): CommonCopy.string("age.hours \(n)")
        case .yesterday: CommonCopy.string("age.yesterday")
        case .days(let n): CommonCopy.string("age.days \(n)")
        case .date(let d): shortDate(d, now: now)
        }
    }

    /// Freshness and footers: "il y a 4 min", "il y a 3 h", "hier", "il y a 3 j", "26 nov.".
    public func ago(_ date: Date, now: Date = HubClock.now) -> String {
        switch bucket(date, now: now) {
        case .now: CommonCopy.string("age.now")
        case .minutes(let n): CommonCopy.string("age.ago.minutes \(n)")
        case .hours(let n): CommonCopy.string("age.ago.hours \(n)")
        case .yesterday: CommonCopy.string("age.ago.yesterday")
        case .days(let n): CommonCopy.string("age.ago.days \(n)")
        case .date(let d): shortDate(d, now: now)
        }
    }

    /// What VoiceOver reads: "il y a 2 heures".
    public func spoken(_ date: Date, now: Date = HubClock.now) -> String {
        switch bucket(date, now: now) {
        case .now: CommonCopy.string("age.now")
        case .minutes(let n): CommonCopy.string("age.spoken.minutes \(n)")
        case .hours(let n): CommonCopy.string("age.spoken.hours \(n)")
        case .yesterday: CommonCopy.string("age.yesterday")
        case .days(let n): CommonCopy.string("age.spoken.days \(n)")
        case .date(let d): d.formatted(.dateTime.day().month(.wide).locale(.hub))
        }
    }

    /// What VoiceOver reads for a countdown: "4 minutes et 12 secondes".
    public func spokenRemaining(until end: Date, now: Date = HubClock.now) -> String {
        let seconds = max(end.timeIntervalSince(now).rounded(), 0)
        var style = Duration.UnitsFormatStyle(allowedUnits: [.hours, .minutes, .seconds], width: .wide)
        style.locale = .hub
        return Duration.seconds(seconds).formatted(style)
    }

    /// A span in banners: "2 h", "2 jours".
    public func duration(_ seconds: TimeInterval) -> String {
        let hours = Int(seconds / 3600)
        if hours < 24 { return CommonCopy.string("duration.hours \(max(hours, 1))") }
        return CommonCopy.string("duration.days \(hours / 24)")
    }

    /// "14:32", "09:05"; "2:32 PM" where the locale says so.
    public func clock(_ date: Date) -> String {
        let base = Date.FormatStyle(locale: .hub, calendar: calendar)
        var style = HubLanguage.isFrench
            ? base.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)
            : base.hour().minute()
        style.timeZone = calendar.timeZone
        return date.formatted(style)
    }

    /// "26 nov.", or "26 nov. 2025" in another year.
    public func shortDate(_ date: Date, now: Date = HubClock.now) -> String {
        var style = Date.FormatStyle(locale: .hub, calendar: calendar).day().month(.abbreviated)
        if calendar.component(.year, from: date) != calendar.component(.year, from: now) {
            style = style.year()
        }
        style.timeZone = calendar.timeZone
        return date.formatted(style)
    }
}

extension Calendar {
    /// The Gregorian calendar of the app's locale in the device's time zone, weeks starting on Monday.
    public static var hub: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = .hub
        calendar.firstWeekday = 2
        return calendar
    }
}

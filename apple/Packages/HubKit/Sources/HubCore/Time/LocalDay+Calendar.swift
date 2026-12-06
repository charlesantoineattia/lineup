import Foundation

// Day arithmetic runs on a GMT calendar at noon, so a daylight-saving change in the
// phone's zone never moves a day; only `instant(at:in:)` meets the real zone.

extension LocalDay {
    public static func today(in timeZone: TimeZone = .current, now: Date = .now) -> LocalDay {
        LocalDay(now, in: timeZone)
    }

    /// 0 for Monday through 6 for Sunday.
    public var weekdayFromMonday: Int {
        let sundayFirst = Calendar.gregorianGMT.component(.weekday, from: noon(in: .gmt))
        return (sundayFirst + 5) % 7
    }

    public var weekStart: LocalDay { adding(days: -weekdayFromMonday) }

    public var weekDays: [LocalDay] { (0..<7).map { adding(days: $0) } }

    public func days(until other: LocalDay) -> Int {
        Calendar.gregorianGMT.dateComponents([.day], from: noon(in: .gmt), to: other.noon(in: .gmt)).day ?? 0
    }

    /// The instant this day and `time` stand for in `timeZone`, as the server keeps a log's
    /// start. A time skipped by a spring-forward change lands an hour later (02:30 reads
    /// 03:30); a time an autumn change repeats takes its first occurrence.
    public func instant(at time: LocalTime, in timeZone: TimeZone = .current) -> Date {
        let parts = DateComponents(year: year, month: month, day: day, hour: time.hour, minute: time.minute)
        return Calendar.gregorian(timeZone).date(from: parts) ?? .distantPast
    }

    public func noon(in timeZone: TimeZone) -> Date {
        instant(at: LocalTime(hour: 12, minute: 0), in: timeZone)
    }
}

extension LocalTime {
    public init(_ date: Date, in timeZone: TimeZone = .current) {
        let parts = Calendar.gregorian(timeZone).dateComponents([.hour, .minute], from: date)
        self.init(hour: parts.hour ?? 0, minute: parts.minute ?? 0)
    }

    public static let midnight = LocalTime(hour: 0, minute: 0)
}

extension Calendar {
    static let gregorianGMT = Calendar.gregorian(.gmt)

    static func gregorian(_ timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.firstWeekday = 2
        return calendar
    }
}

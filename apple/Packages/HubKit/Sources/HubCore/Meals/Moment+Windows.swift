import Foundation

extension Moment {
    public var label: String {
        switch self {
        case .breakfast: CoreText.string("core.moment.breakfast")
        case .lunch: CoreText.string("core.moment.lunch")
        case .snack: CoreText.string("core.moment.snack")
        case .aperitif: CoreText.string("core.moment.aperitif")
        case .dinner: CoreText.string("core.moment.dinner")
        }
    }

    public var symbolName: String {
        switch self {
        case .breakfast: "cup.and.saucer"
        case .lunch: "fork.knife"
        case .snack: "carrot"
        case .aperitif: "wineglass"
        case .dinner: "moon"
        }
    }

    /// The meal windows, start included and end excluded, in minutes since midnight.
    public static let windows: [(moment: Moment, minutes: Range<Int>)] = [
        (.breakfast, (5 * 60)..<(10 * 60 + 30)),
        (.lunch, (10 * 60 + 30)..<(14 * 60 + 30)),
        (.dinner, (18 * 60 + 30)..<(22 * 60 + 30)),
    ]

    /// The meal whose window `time` is in, nil between meals.
    public static func window(at time: LocalTime) -> Moment? {
        windows.first { $0.minutes.contains(time.minutesSinceMidnight) }?.moment
    }

    /// What a meal noted at `time` most likely is; the person changes it in one tap.
    public static func likely(at time: LocalTime) -> Moment {
        window(at: time) ?? .snack
    }

    public static func likely(at date: Date, in timeZone: TimeZone = .current) -> Moment {
        likely(at: LocalTime(date, in: timeZone))
    }
}

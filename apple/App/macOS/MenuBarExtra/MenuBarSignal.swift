import Foundation
import HubCore
import HubDesign

/// The menu bar extra's own words (`MenuBarExtra.xcstrings`).
enum MenuBarCopy {
    static func string(_ key: String.LocalizationValue) -> String {
        String(localized: key, table: "MenuBarExtra", bundle: Bundle.main.inAppLanguage, locale: .hub)
    }

    static func sentence(count: Int) -> String {
        count == 0 ? string("menubar.sentence.clear") : string("menubar.sentence \(count)")
    }

    /// The phrase of the context line: what the row waits for (DESIGN §4.1, §6.2).
    static func reason(_ reason: AttentionReason) -> String? {
        switch reason {
        case .conflictFix, .ciRequeue, .ciFix, .changesFromUs, .unreadComment, .runFailed, .reviewRequested,
             .due, .needsYou, .failed, .openElsewhere, .running, .merge:
            string(String.LocalizationValue("menubar." + reason.copyKey))
        default:
            nil
        }
    }
}

/// What the icon says (DESIGN §11.5), from the dev band's tone: a red count when a PR or a run
/// needs Sam, a yellow dot when something waits or runs, a green dot when a PR can merge.
/// A ringing timer replaces it all with an orange bell; a running one adds its countdown.
struct MenuBarSignal: Equatable {
    enum Badge: Equatable {
        case none
        case count(Int)
        case pending
        case ready
    }

    var badge: Badge
    var isRinging: Bool
    /// The countdown of the timer ending first, "4:12".
    var countdown: String?

    static let quiet = MenuBarSignal(badge: .none, isRinging: false, countdown: nil)

    init(badge: Badge, isRinging: Bool, countdown: String?) {
        self.badge = badge
        self.isRinging = isRinging
        self.countdown = countdown
    }

    init(overview: Overview?, timers: TimerBoard, now: Date) {
        badge = overview.map(Self.badge(of:)) ?? .none
        isRinging = timers.isRinging
        countdown = timers.isRinging ? nil : timers.running(at: now).first { !$0.isPaused }.map { Formatters.clock($0.remaining(at: now)) }
    }

    static func badge(of overview: Overview) -> Badge {
        let needsAlex = overview.attention.filter { ($0.kind == .pr || $0.kind == .build) && $0.tone == .attention }
        if !needsAlex.isEmpty { return .count(needsAlex.count) }
        let waits = overview.attention.contains { $0.kind == .review }
            || overview.running.contains { $0.kind == .build }
            || overview.news.contains { $0.kind == .issue && $0.reason == .updated }
            || overview.sources.menuBarIsBroken
        if waits { return .pending }
        if overview.ready.contains(where: { $0.kind == .pr }) { return .ready }
        return .none
    }

    var accessibilityLabel: String {
        if isRinging { return MenuBarCopy.string("menubar.icon.ringing") }
        let base: String = switch badge {
        case .count(let count): MenuBarCopy.string("menubar.icon.attention \(count)")
        case .pending: MenuBarCopy.string("menubar.icon.pending")
        case .ready: MenuBarCopy.string("menubar.icon.ready")
        case .none: MenuBarCopy.string("menubar.icon.quiet")
        }
        return countdown.map { "\(base), \($0)" } ?? base
    }
}

extension Sources {
    /// A source reporting errors, or one the server calls stale.
    fileprivate var menuBarIsBroken: Bool {
        [github, ado, notes].contains { source in
            guard let source else { return false }
            return source.hasErrors || source.stale
        }
    }

    /// The chips of the popover's footer: the sources the overview carries.
    var menuBarFreshness: [Freshness] {
        func chip(_ source: SourceFreshness, _ kind: FreshnessSource) -> Freshness {
            Freshness(
                source: kind, refreshedAt: source.refreshedAt, refreshedBy: source.refreshedBy,
                lowPower: source.isLowPower, errors: source.errors
            )
        }
        var chips: [Freshness] = []
        if let github { chips.append(chip(github, .github)) }
        if let ado { chips.append(chip(ado, .work)) }
        if let notes { chips.append(chip(notes, .notes)) }
        return chips
    }
}

/// "rappel demain 9h appeler le comptable": a reminder typed in the field (DESIGN §3.5, §11.5).
/// Stand-in until integration: ⌘K's palette engine (A17, `PaletteEngine`) then reads the field
/// for both, and this type goes.
struct QuickReminder: Equatable {
    var title: String
    var day: LocalDay
    var time: LocalTime?

    /// The `on` of `POST /reminders`: `YYYY-MM-DD` or `YYYY-MM-DD HH:MM`.
    var on: String {
        time.map { "\(day) \($0)" } ?? day.description
    }

    /// "demain 9 h 00", "aujourd'hui", "ven. 4 déc. 18 h 30".
    func when(today: LocalDay) -> String {
        let dayText: String = switch today.days(until: day) {
        case 0: MenuBarCopy.string("menubar.quick.today")
        case 1: MenuBarCopy.string("menubar.quick.tomorrow")
        default: Formatters.shortDay(day, withMonth: true)
        }
        guard let time else { return dayText }
        return "\(dayText) \(Formatters.time(time))"
    }

    enum Parse: Equatable {
        /// Not a reminder: the field searches.
        case notReminder
        /// "rappel demain 9h" with nothing to remind.
        case missingTitle
        case reminder(QuickReminder)
    }

    static func parse(_ text: String, today: LocalDay, now: LocalTime) -> Parse {
        var words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard let first = words.first, ["rappel", "rappelle-moi", "rappelle", "rappeler"].contains(fold(first)) else {
            return .notReminder
        }
        words.removeFirst()
        if fold(words.first ?? "") == "moi" { words.removeFirst() }
        words = joiningSpacedClocks(words)

        var day: LocalDay?
        var time: LocalTime?
        var kept: [String] = []
        var index = 0
        while index < words.count {
            let word = fold(words[index])
            let next = index + 1 < words.count ? fold(words[index + 1]) : nil
            if day == nil, let found = relativeDay(word, today: today) {
                day = found
            } else if day == nil, let weekday = weekdays.firstIndex(of: word) {
                day = upcoming(weekday: weekday, after: today)
            } else if day == nil, word == "le", let next, let found = date(next, following: index + 2 < words.count ? fold(words[index + 2]) : nil, today: today) {
                day = found.day
                index += found.consumed
            } else if day == nil, let found = date(word, following: next, today: today) {
                day = found.day
                index += found.consumed - 1
            } else if time == nil, (word == "a" || word == "vers"), let next, let found = clock(next) {
                time = found
                index += 1
            } else if time == nil, let found = clock(word) {
                time = found
            } else {
                kept.append(words[index])
            }
            index += 1
        }

        let title = kept.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return .missingTitle }
        var resolved = day ?? today
        if day == nil, let time, time <= now { resolved = today.adding(days: 1) }
        return .reminder(QuickReminder(title: title.prefix(1).uppercased() + title.dropFirst(), day: resolved, time: time))
    }

    private static let weekdays = ["lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche"]
    private static let months = [
        "janvier", "fevrier", "mars", "avril", "mai", "juin", "juillet", "aout", "septembre", "octobre", "novembre", "decembre",
    ]

    private static func fold(_ word: String) -> String {
        word.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .hub)
            .replacingOccurrences(of: "’", with: "'")
            .trimmingCharacters(in: CharacterSet(charactersIn: ",.;:!?"))
    }

    private static func relativeDay(_ word: String, today: LocalDay) -> LocalDay? {
        switch word {
        case "aujourd'hui", "auj", "ce-soir": today
        case "demain": today.adding(days: 1)
        case "apres-demain": today.adding(days: 2)
        default: nil
        }
    }

    private static func upcoming(weekday: Int, after today: LocalDay) -> LocalDay {
        let ahead = (weekday - today.weekdayFromMonday + 7) % 7
        return today.adding(days: ahead == 0 ? 7 : ahead)
    }

    /// "5/12", "05/12/2026", or "5" followed by a month name ("5 déc.", "5 decembre").
    private static func date(_ word: String, following: String?, today: LocalDay) -> (day: LocalDay, consumed: Int)? {
        let parts = word.split(separator: "/").compactMap { Int($0) }
        if parts.count >= 2, word.contains("/") {
            let year = parts.count == 3 ? (parts[2] < 100 ? 2000 + parts[2] : parts[2]) : nil
            return resolve(day: parts[0], month: parts[1], year: year, today: today).map { ($0, 1) }
        }
        guard let number = Int(word), let following else { return nil }
        let stem = following.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        guard stem.count >= 3, let month = months.firstIndex(where: { $0.hasPrefix(stem) }) else { return nil }
        return resolve(day: number, month: month + 1, year: nil, today: today).map { ($0, 2) }
    }

    private static func resolve(day: Int, month: Int, year: Int?, today: LocalDay) -> LocalDay? {
        guard (1...12).contains(month), (1...31).contains(day) else { return nil }
        let candidate = LocalDay(year: year ?? today.year, month: month, day: day)
        if year == nil, candidate < today { return LocalDay(year: today.year + 1, month: month, day: day) }
        return candidate
    }

    /// "18 h" and "18 h 30", as the preview writes times, become "18h" and "18h30".
    private static func joiningSpacedClocks(_ words: [String]) -> [String] {
        var joined: [String] = []
        var index = 0
        while index < words.count {
            let word = words[index]
            guard Int(word) != nil, index + 1 < words.count, fold(words[index + 1]) == "h" else {
                joined.append(word)
                index += 1
                continue
            }
            var clock = word + "h"
            index += 2
            if index < words.count, words[index].count == 2, Int(words[index]) != nil {
                clock += words[index]
                index += 1
            }
            joined.append(clock)
        }
        return joined
    }

    /// "9h", "9h30", "09:30".
    private static func clock(_ word: String) -> LocalTime? {
        let separators = CharacterSet(charactersIn: "h:")
        guard let mark = word.rangeOfCharacter(from: separators) else { return nil }
        let hourText = word[..<mark.lowerBound]
        let minuteText = word[mark.upperBound...]
        guard let hour = Int(hourText), (0...23).contains(hour) else { return nil }
        if minuteText.isEmpty { return LocalTime(hour: hour, minute: 0) }
        guard minuteText.count == 2, let minute = Int(minuteText), (0...59).contains(minute) else { return nil }
        return LocalTime(hour: hour, minute: minute)
    }
}

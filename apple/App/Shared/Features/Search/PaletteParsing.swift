import Foundation
import HubCore

/// "rappel appeler le comptable demain 9h": a reminder typed in one line in the palette or
/// Recherche (DESIGN §3.5). The words that say when are taken out of the title.
struct PaletteReminder: Hashable, Sendable {
    var title: String
    var day: LocalDay
    var time: LocalTime?

    /// The `on` of `POST /reminders`: `YYYY-MM-DD` or `YYYY-MM-DD HH:MM`.
    var on: String { LocalMoment(day: day, time: time).description }

    /// "demain 9 h 00", "jeudi 3 décembre", "aujourd'hui".
    func when(today: LocalDay) -> String {
        let dayWord: String = switch today.days(until: day) {
        case 0: SearchCopy.string("search.day.today")
        case 1: SearchCopy.string("search.day.tomorrow")
        case 2: SearchCopy.string("search.day.after_tomorrow")
        default: Formatters.dayTitle(day, today: today).lowercasedFirst
        }
        guard let time else { return dayWord }
        return "\(dayWord) \(Formatters.time(time))"
    }

    /// Reads a reminder from `text` when it starts with "rappel", "rappelle-moi" or "me
    /// rappeler"; `nil` otherwise, or when nothing is left for the title.
    static func parse(_ text: String, now: Date = HubClock.now, timeZone: TimeZone = .current) -> PaletteReminder? {
        var words = PhraseWords(text)
        guard words.dropTrigger() else { return nil }
        let today = LocalDay(now, in: timeZone)
        let clock = clockTime(now, in: timeZone)
        var reader = WhenReader(today: today, clock: clock, now: now, timeZone: timeZone)
        reader.read(&words)
        let title = words.remainingTitle
        guard !title.isEmpty else { return nil }
        var day = reader.day ?? today
        if reader.day == nil, let time = reader.time, time <= clock { day = today.adding(days: 1) }
        return PaletteReminder(title: title, day: day, time: reader.time)
    }
}

/// "minuteur 8 min pâtes": a kitchen timer from the palette.
struct PaletteTimer: Hashable, Sendable {
    var seconds: Int
    /// What the person typed after the duration, or `nil` for the default name.
    var label: String?

    static func parse(_ text: String) -> PaletteTimer? {
        var words = PhraseWords(text)
        guard words.dropTimerTrigger() else { return nil }
        var seconds = 0
        var index = 0
        while index < words.count {
            if words.isUsed(index) {
                index += 1
                continue
            }
            if let (value, used) = Self.duration(at: index, in: words) {
                seconds += value
                for offset in 0..<used { words.use(index + offset) }
                index += used
            } else {
                index += 1
            }
        }
        guard seconds > 0, seconds <= 24 * 3600 else { return nil }
        let label = words.remainingTitle
        return PaletteTimer(seconds: seconds, label: label.isEmpty ? nil : label)
    }

    /// `8 min`, `8min`, `1h30`, `1 h 30`, `90 s`, `2 heures`: the seconds and how many words
    /// they took.
    private static func duration(at index: Int, in words: PhraseWords) -> (Int, Int)? {
        let word = words.plain(index)
        if let match = word.wholeMatch(of: /(\d{1,2})h(\d{1,2})?/) {
            let hours = Int(match.1) ?? 0
            if let minutes = match.2.flatMap({ Int($0) }) { return (hours * 3600 + minutes * 60, 1) }
            let (minutes, used) = trailingMinutes(after: index, in: words)
            return (hours * 3600 + minutes * 60, 1 + used)
        }
        if let match = word.wholeMatch(of: /(\d{1,3})(min|mn|m|s|sec)/) {
            let value = Int(match.1) ?? 0
            return (match.2.hasPrefix("m") ? value * 60 : value, 1)
        }
        guard let value = Int(word), value > 0, index + 1 < words.count else { return nil }
        switch words.plain(index + 1) {
        case "min", "mn", "minute", "minutes": return (value * 60, 2)
        case "s", "sec", "seconde", "secondes": return (value, 2)
        case "h", "heure", "heures":
            let (minutes, used) = trailingMinutes(after: index + 1, in: words)
            return (value * 3600 + minutes * 60, 2 + used)
        default: return nil
        }
    }

    /// The `30` of `1 h 30` or `1h 30 min`: the minutes and how many words they took.
    static func trailingMinutes(after index: Int, in words: PhraseWords) -> (Int, Int) {
        guard let minutes = Int(words.plain(index + 1)), (0..<60).contains(minutes) else { return (0, 0) }
        let unit = words.plain(index + 2)
        return (minutes, ["min", "mn", "minute", "minutes"].contains(unit) ? 2 : 1)
    }
}

/// The words of a typed line, each with its normalized twin and whether a reader took it.
struct PhraseWords {
    private(set) var original: [String]
    private(set) var normalized: [String]
    private var used: [Bool]

    init(_ text: String) {
        original = text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        normalized = original.map { SearchMatcher.normalize($0) }
        used = Array(repeating: false, count: original.count)
    }

    var count: Int { original.count }

    /// The normalized word without the punctuation around it.
    func plain(_ index: Int) -> String {
        guard index >= 0, index < count else { return "" }
        return normalized[index].trimmingCharacters(in: CharacterSet(charactersIn: ",.;:!?()"))
    }

    func isUsed(_ index: Int) -> Bool { used[index] }

    mutating func use(_ index: Int) {
        if index >= 0, index < count { used[index] = true }
    }

    /// The first free word at or after `index`.
    func next(after index: Int) -> Int? {
        var cursor = index + 1
        while cursor < count {
            if !used[cursor] { return cursor }
            cursor += 1
        }
        return nil
    }

    /// "rappel", "rappel :", "nouveau rappel", "rappelle-moi (de)", "me rappeler (de)".
    mutating func dropTrigger() -> Bool {
        var start = 0
        if plain(0) == "nouveau" { start = 1 }
        let first = plain(start)
        var verb = false
        switch first {
        case "rappel", "rappels":
            use(start)
        case "rappelle-moi":
            use(start)
            verb = true
        case "rappelle" where plain(start + 1) == "moi", "me" where plain(start + 1) == "rappeler":
            use(start)
            use(start + 1)
            verb = true
        default:
            return false
        }
        if start == 1 { use(0) }
        if let next = next(after: -1) {
            let word = normalized[next]
            if verb, word == "de" || word == "d'" {
                use(next)
            } else if verb, word.hasPrefix("d'"), word.count > 2 {
                original[next] = String(original[next].dropFirst(2))
                normalized[next] = String(word.dropFirst(2))
            }
            if word == ":" { use(next) }
        }
        return true
    }

    /// "minuteur", "lancer un minuteur", "timer".
    mutating func dropTimerTrigger() -> Bool {
        var index = 0
        if plain(0) == "lancer" {
            index = 1
            if ["un", "le"].contains(plain(1)) { index = 2 }
        }
        guard ["minuteur", "timer", "minuteurs"].contains(plain(index)) else { return false }
        for offset in 0...index { use(offset) }
        return true
    }

    /// The words no reader took, without a dangling "à", "le" or "du" at the end, first letter up.
    var remainingTitle: String {
        var kept = original.indices.filter { !used[$0] }
        let dangling: Set<String> = ["a", "à", "le", "la", "les", "du", "au", "aux", "des", "pour", "vers", "de", "d'", "en", "et", ",", "-", ":"]
        while let last = kept.last, dangling.contains(normalized[last]) { kept.removeLast() }
        while let first = kept.first, [":", "-", ","].contains(normalized[first]) { kept.removeFirst() }
        let text = kept.map { original[$0] }.joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " ,;:-"))
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}

/// Finds the day and the time in a phrase, marking the words it read.
private struct WhenReader {
    let today: LocalDay
    let clock: LocalTime
    let now: Date
    let timeZone: TimeZone
    private(set) var day: LocalDay?
    private(set) var time: LocalTime?

    init(today: LocalDay, clock: LocalTime, now: Date, timeZone: TimeZone) {
        self.today = today
        self.clock = clock
        self.now = now
        self.timeZone = timeZone
    }

    private static let weekdays = ["dimanche", "lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi"]
    private static let months: [String: Int] = [
        "janvier": 1, "janv": 1, "jan": 1, "fevrier": 2, "fevr": 2, "fev": 2, "mars": 3, "avril": 4, "avr": 4,
        "mai": 5, "juin": 6, "juillet": 7, "juil": 7, "aout": 8, "septembre": 9, "sept": 9, "sep": 9,
        "octobre": 10, "oct": 10, "novembre": 11, "nov": 11, "decembre": 12, "dec": 12,
    ]
    private static let parts: [String: LocalTime] = [
        "matin": LocalTime(hour: 9, minute: 0), "midi": LocalTime(hour: 12, minute: 0),
        "apres-midi": LocalTime(hour: 14, minute: 0), "aprem": LocalTime(hour: 14, minute: 0),
        "soir": LocalTime(hour: 19, minute: 0),
    ]

    mutating func read(_ words: inout PhraseWords) {
        var index = 0
        while index < words.count {
            if !words.isUsed(index) {
                index = readDay(at: index, in: &words) ?? readTime(at: index, in: &words) ?? index + 1
            } else {
                index += 1
            }
        }
    }

    /// The index after the day expression starting at `index`, or `nil` when there is none.
    private mutating func readDay(at index: Int, in words: inout PhraseWords) -> Int? {
        guard day == nil else { return nil }
        let word = words.plain(index)
        let next = words.plain(index + 1)
        switch word {
        case "aujourd'hui", "aujourdhui", "auj":
            return take(today, from: index, count: 1, in: &words)
        case "demain":
            let end = take(today.adding(days: 1), from: index, count: 1, in: &words)
            return readPart(at: end, in: &words) ?? end
        case "apres-demain":
            return take(today.adding(days: 2), from: index, count: 1, in: &words)
        case "apres" where next == "demain":
            return take(today.adding(days: 2), from: index, count: 2, in: &words)
        case "ce", "cet", "cette":
            guard let part = Self.parts[next], time == nil else { break }
            time = part
            words.use(index)
            words.use(index + 1)
            day = today
            return index + 2
        case "dans":
            return readRelative(at: index, in: &words)
        default:
            break
        }
        if let weekday = Self.weekdays.firstIndex(of: word) {
            var target = today.adding(days: 1)
            while weekdayIndex(of: target) != weekday { target = target.adding(days: 1) }
            var count = 1
            if next == "prochain" { count = 2 }
            if index > 0, ["ce", "le"].contains(words.plain(index - 1)), !words.isUsed(index - 1) { words.use(index - 1) }
            let end = take(target, from: index, count: count, in: &words)
            return readPart(at: end, in: &words) ?? end
        }
        return readDate(at: index, in: &words)
    }

    /// "matin", "soir" right after a day.
    private mutating func readPart(at index: Int, in words: inout PhraseWords) -> Int? {
        guard time == nil, let part = Self.parts[words.plain(index)] else { return nil }
        time = part
        words.use(index)
        return index + 1
    }

    /// "dans 3 jours", "dans une semaine", "dans 2 h", "dans 30 min", and glued: "dans 1h",
    /// "dans 2h30", "dans 30min", "dans 1 h 30".
    private mutating func readRelative(at index: Int, in words: inout PhraseWords) -> Int? {
        let amountWord = words.plain(index + 1)
        if let match = amountWord.wholeMatch(of: /(\d{1,2})h(\d{1,2})?/), let hours = Int(match.1) {
            if let minutes = match.2.flatMap({ Int($0) }) {
                return inClock(seconds: hours * 3600 + minutes * 60, from: index, count: 2, in: &words)
            }
            let (minutes, used) = PaletteTimer.trailingMinutes(after: index + 1, in: words)
            return inClock(seconds: hours * 3600 + minutes * 60, from: index, count: 2 + used, in: &words)
        }
        if let match = amountWord.wholeMatch(of: /(\d{1,3})(min|mn)/), let minutes = Int(match.1) {
            return inClock(seconds: minutes * 60, from: index, count: 2, in: &words)
        }
        let amount = ["un", "une"].contains(amountWord) ? 1 : Int(amountWord)
        guard let amount, amount > 0 else { return nil }
        let unit = words.plain(index + 2)
        switch unit {
        case "jour", "jours", "j":
            return take(today.adding(days: amount), from: index, count: 3, in: &words)
        case "semaine", "semaines":
            return take(today.adding(days: 7 * amount), from: index, count: 3, in: &words)
        case "heure", "heures", "h":
            let (minutes, used) = PaletteTimer.trailingMinutes(after: index + 2, in: words)
            return inClock(seconds: amount * 3600 + minutes * 60, from: index, count: 3 + used, in: &words)
        case "minute", "minutes", "min", "mn":
            return inClock(seconds: amount * 60, from: index, count: 3, in: &words)
        default:
            return nil
        }
    }

    /// A moment `seconds` from now, read from `count` words.
    private mutating func inClock(seconds: Int, from index: Int, count: Int, in words: inout PhraseWords) -> Int? {
        guard time == nil, seconds > 0 else { return nil }
        let moment = now.addingTimeInterval(TimeInterval(seconds))
        day = LocalDay(moment, in: timeZone)
        time = clockTime(moment, in: timeZone)
        for offset in 0..<count { words.use(index + offset) }
        return index + count
    }

    /// "le 5 décembre", "5 déc 2027", "le 5/12", "le 5".
    private mutating func readDate(at index: Int, in words: inout PhraseWords) -> Int? {
        var start = index
        var cursor = index
        if words.plain(index) == "le" {
            cursor += 1
        }
        let word = words.plain(cursor)
        if let match = word.wholeMatch(of: /(\d{1,2})\/(\d{1,2})(?:\/(\d{2,4}))?/) {
            guard let dayNumber = Int(match.1), let month = Int(match.2) else { return nil }
            let year = match.3.flatMap { Int($0) }.map { $0 < 100 ? 2000 + $0 : $0 }
            guard let date = resolve(day: dayNumber, month: month, year: year) else { return nil }
            return take(date, from: start, count: cursor - start + 1, in: &words)
        }
        guard let dayNumber = Int(word.replacingOccurrences(of: "er", with: "")), (1...31).contains(dayNumber) else { return nil }
        let monthWord = words.plain(cursor + 1).trimmingCharacters(in: CharacterSet(charactersIn: "."))
        if let month = Self.months[monthWord] {
            var count = cursor - start + 2
            var year: Int?
            if let typed = Int(words.plain(cursor + 2)), (2000...2100).contains(typed) {
                year = typed
                count += 1
            }
            guard let date = resolve(day: dayNumber, month: month, year: year) else { return nil }
            return take(date, from: start, count: count, in: &words)
        }
        // "le 5" alone: the next month that has that day, this one included when it has not passed.
        guard cursor > start else { return nil }
        var month = today.month
        var year = today.year
        for _ in 0..<4 {
            let candidate = LocalDay(year: year, month: month, day: dayNumber)
            if candidate >= today, isReal(candidate) {
                start = index
                return take(candidate, from: start, count: 2, in: &words)
            }
            month += 1
            if month > 12 {
                month = 1
                year += 1
            }
        }
        return nil
    }

    /// "9h", "9 h 30", "à 18h", "09:30", "à midi".
    private mutating func readTime(at index: Int, in words: inout PhraseWords) -> Int? {
        guard time == nil else { return nil }
        var cursor = index
        if ["a", "à", "vers"].contains(words.plain(index)) { cursor += 1 }
        let word = words.plain(cursor)
        var found: LocalTime?
        var length = 1
        if word == "midi" {
            found = LocalTime(hour: 12, minute: 0)
        } else if word == "minuit" {
            found = LocalTime(hour: 0, minute: 0)
        } else if let match = word.wholeMatch(of: /(\d{1,2})(?:h|:)(\d{2})?/) {
            found = LocalTime(hour: Int(match.1) ?? 99, minute: match.2.flatMap { Int($0) } ?? 0)
        } else if let hour = Int(word), words.plain(cursor + 1) == "h" {
            let minute = Int(words.plain(cursor + 2))
            found = LocalTime(hour: hour, minute: minute ?? 0)
            length = minute == nil ? 2 : 3
        }
        guard let found, found.hour < 24, found.minute < 60 else { return nil }
        time = found
        for offset in index..<(cursor + length) { words.use(offset) }
        return cursor + length
    }

    private mutating func take(_ value: LocalDay, from index: Int, count: Int, in words: inout PhraseWords) -> Int {
        day = value
        for offset in 0..<count { words.use(index + offset) }
        return index + count
    }

    /// A day without a year is the next one to come.
    private func resolve(day number: Int, month: Int, year: Int?) -> LocalDay? {
        guard (1...12).contains(month), (1...31).contains(number) else { return nil }
        var candidate = LocalDay(year: year ?? today.year, month: month, day: number)
        if year == nil, candidate < today { candidate = LocalDay(year: today.year + 1, month: month, day: number) }
        return isReal(candidate) ? candidate : nil
    }

    private func isReal(_ day: LocalDay) -> Bool {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        guard let date = calendar.date(from: day.components) else { return false }
        return calendar.component(.day, from: date) == day.day
    }

    /// 0 for Sunday, as `weekdays`.
    private func weekdayIndex(of day: LocalDay) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar.component(.weekday, from: day.noon(in: .gmt)) - 1
    }
}

private func clockTime(_ date: Date, in timeZone: TimeZone) -> LocalTime {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    let parts = calendar.dateComponents([.hour, .minute], from: date)
    return LocalTime(hour: parts.hour ?? 0, minute: parts.minute ?? 0)
}

extension String {
    fileprivate var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}

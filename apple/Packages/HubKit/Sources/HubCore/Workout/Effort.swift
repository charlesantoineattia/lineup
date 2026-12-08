import Foundation

extension Array where Element == Effort {
    /// `round` rated anew, or dropped when both rating and note are empty; sorted by round
    /// (`setEffort` of the web app).
    public func setting(round: Int, rpe: Int?, note: String?) -> [Effort] {
        var list = filter { $0.round != round }
        let text = (note ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let rating = rpe.flatMap { $0 == 0 ? nil : $0 }
        if rating != nil || !text.isEmpty {
            list.append(Effort(round: round, rpe: rating, note: text))
        }
        return list.sorted { $0.round < $1.round }
    }

    public func effort(round: Int) -> Effort? { first { $0.round == round } }
}

public enum EffortScale {
    public static let range = 1...10

    private static let words: [(from: Int, key: String.LocalizationValue)] = [
        (1, "core.effort.very-easy"),
        (3, "core.effort.easy"),
        (5, "core.effort.moderate"),
        (7, "core.effort.hard"),
        (9, "core.effort.very-hard"),
        (10, "core.effort.all-out"),
    ]

    /// The word of the highest threshold reached; nil below 1.
    public static func word(_ rpe: Int) -> String? {
        words.last { rpe >= $0.from }.map { CoreText.string($0.key) }
    }

    /// Degrees, from 140 (green) at 1 to 0 (red) at 10: `h = 140 − (n − 1) × 140 / 9`.
    public static func hue(_ rpe: Int) -> Int {
        let clamped = Double(min(10, max(1, rpe)))
        return Int((140 - (clamped - 1) * 140 / 9 + 0.5).rounded(.down))
    }

    /// The rating under a finger on the ten-segment track, `fraction` 0 at the left edge.
    public static func rpe(atFraction fraction: Double) -> Int {
        guard fraction.isFinite else { return range.lowerBound }
        let fraction = min(max(fraction, 0), 1)
        return min(range.upperBound, Int((fraction * 10).rounded(.down)) + 1)
    }

    /// Keys 1 to 9 rate 1 to 9, and 0 rates 10.
    public static func rpe(forDigit digit: Int) -> Int? {
        switch digit {
        case 1...9: digit
        case 0: 10
        default: nil
        }
    }
}

/// The quick notes of the effort sheet, kept in the free note as comma-separated parts.
public enum QuickNote: String, CaseIterable, Sendable {
    case pulls
    case pain
    case tooHeavy
    case tooLight
    case technique

    public var text: String {
        switch self {
        case .pulls: CoreText.string("core.quick-note.pulls")
        case .pain: CoreText.string("core.quick-note.pain")
        case .tooHeavy: CoreText.string("core.quick-note.too-heavy")
        case .tooLight: CoreText.string("core.quick-note.too-light")
        case .technique: CoreText.string("core.quick-note.technique")
        }
    }

    public func isSelected(in note: String) -> Bool {
        Self.parts(of: note).contains(where: matches)
    }

    /// The note with this quick note added at the end, or every copy of it taken out.
    public func toggled(in note: String) -> String {
        var parts = Self.parts(of: note)
        if parts.contains(where: matches) {
            parts.removeAll(where: matches)
        } else {
            parts.append(text)
        }
        return parts.joined(separator: ", ")
    }

    private func matches(_ part: String) -> Bool {
        part.compare(text, options: .caseInsensitive, locale: CoreText.locale) == .orderedSame
    }

    private static func parts(of note: String) -> [String] {
        note.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}

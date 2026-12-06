import Foundation

/// How the whole session felt, the five levels of `FeelingPicker` (`feeling` 1 to 5 in a log).
public enum Feeling: Int, CaseIterable, Hashable, Sendable, Codable, Comparable {
    case veryHard = 1
    case hard
    case okay
    case good
    case easy

    public var label: String {
        switch self {
        case .veryHard: CoreText.string("core.feeling.very-hard")
        case .hard: CoreText.string("core.feeling.hard")
        case .okay: CoreText.string("core.feeling.okay")
        case .good: CoreText.string("core.feeling.good")
        case .easy: CoreText.string("core.feeling.easy")
        }
    }

    /// A log's stored value; 0 and null both mean "not given".
    public init?(logValue: Int?) {
        guard let value = logValue, let feeling = Feeling(rawValue: value) else { return nil }
        self = feeling
    }

    /// A second tap on the chosen level clears it.
    public static func choice(after tapped: Feeling, current: Feeling?) -> Feeling? {
        tapped == current ? nil : tapped
    }

    public static func < (lhs: Feeling, rhs: Feeling) -> Bool { lhs.rawValue < rhs.rawValue }
}

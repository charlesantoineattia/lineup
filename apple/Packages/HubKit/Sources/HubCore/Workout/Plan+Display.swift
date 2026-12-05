import Foundation

extension SessionPlan {
    public var exerciseCount: Int { circuits.reduce(0) { $0 + $1.exercises.count } }
}

extension ExercisePlan {
    /// "12 répétitions", "10 par côté", "40 s", or both joined.
    public var amount: String {
        var parts: [String] = []
        if !reps.isEmpty {
            if reps.allSatisfy(\.isASCIIDigitCharacter), let count = Int(reps) {
                parts.append(CoreText.string("core.amount.reps \(count)"))
            } else {
                parts.append(reps)
            }
        }
        if duration > 0 { parts.append(Formatters.duration(duration)) }
        return parts.joined(separator: CoreText.separator)
    }

    public var amountAndLoad: String {
        [amount, load].filter { !$0.isEmpty }.joined(separator: CoreText.separator)
    }

    /// What the log form starts from: the plan's reps, else the duration ("40 s"). It is
    /// stored in the log's `reps`, so it keeps the web app's plain space, out of the catalog.
    public var plannedReps: String {
        if !reps.isEmpty { return reps }
        return duration > 0 ? "\(duration) s" : ""
    }

    public var repsDisplay: RepsDisplay { RepsDisplay(reps) }
}

/// The centre of the ring on a reps step: "12" over "répétitions", "10" over "par côté",
/// or the text itself (or "Go") when it starts with no number or reads as a range or a
/// multiplier ("12-15", "8 à 10", "2x10").
public struct RepsDisplay: Hashable, Sendable {
    public let value: String
    public let unit: String
    /// A number is shown large, words smaller.
    public let isCount: Bool

    public init(_ reps: String) {
        let digits = reps.prefix(while: \.isASCIIDigitCharacter)
        let rest = reps.dropFirst(digits.count).drop(while: \.isWhitespace)
        if digits.isEmpty || !(rest.isEmpty || Self.isUnit(rest)) {
            value = reps.isEmpty ? CoreText.string("core.reps.go") : reps
            unit = ""
            isCount = false
        } else {
            value = String(digits)
            if !rest.isEmpty {
                unit = String(rest)
            } else if (Int(digits) ?? 2) <= 1 {
                unit = CoreText.string("core.reps.unit.one")
            } else {
                unit = CoreText.string("core.reps.unit.many")
            }
            isCount = true
        }
    }

    /// Words that make the text a range or a multiplier ("8 à 10", "2x10"), not a count
    /// and its unit.
    private static let rangeWords: Set<String> = ["à", "a", "x", "ou"]

    private static func isUnit(_ rest: Substring) -> Bool {
        guard rest.first?.isLetter == true else { return false }
        return !rangeWords.contains(rest.prefix(while: \.isLetter).lowercased())
    }
}

extension Character {
    var isASCIIDigitCharacter: Bool { isASCII && isNumber }
}

import Foundation

/// The moment of a meal, in the order of the meal sheet's chips. A key the app does not
/// know yet reads as a snack rather than failing the whole day.
public enum Moment: String, CaseIterable, Hashable, Sendable, Codable {
    case breakfast
    case lunch
    case snack
    case aperitif
    case dinner

    public init(from decoder: any Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = Moment(rawValue: raw) ?? .snack
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

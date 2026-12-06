import Foundation

/// A daily target, `[lo, hi]` in the API (`targets.protein_g`, `targets.kcal`).
public struct TargetBand: Hashable, Sendable, Codable {
    public var low: Double
    public var high: Double

    public init(low: Double, high: Double) {
        self.low = min(low, high)
        self.high = max(low, high)
    }

    public init(from decoder: any Decoder) throws {
        var container = try decoder.unkeyedContainer()
        let low = try container.decode(Double.self)
        let high = try container.decode(Double.self)
        self.init(low: low, high: high)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.unkeyedContainer()
        try container.encode(low)
        try container.encode(high)
    }
}

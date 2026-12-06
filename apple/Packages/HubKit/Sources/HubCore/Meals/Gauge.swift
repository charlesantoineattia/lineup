import Foundation

/// A value against a daily target band, in percent of a track that runs a quarter past
/// the band's top, so "over" still has room to show.
public struct Gauge: Hashable, Sendable {
    public static let headroom = 1.25

    public enum State: String, Hashable, Sendable, CaseIterable {
        case under
        case within = "in"
        case over

        public var label: String {
            switch self {
            case .under: CoreText.string("core.gauge.under")
            case .within: CoreText.string("core.gauge.in")
            case .over: CoreText.string("core.gauge.over")
            }
        }
    }

    /// 0 to 100, to a tenth.
    public let fill: Double
    public let bandFrom: Double
    public let bandTo: Double
    public let state: State

    public init(value: Double, band: TargetBand) {
        let low = min(band.low, band.high)
        let high = max(band.low, band.high)
        let scale = high * Self.headroom
        func percent(_ x: Double) -> Double {
            guard scale > 0 else { return x > 0 ? 100 : 0 }
            return ((1000 * min(max(x, 0), scale)) / scale + 0.5).rounded(.down) / 10
        }
        fill = percent(value)
        bandFrom = percent(low)
        bandTo = percent(high)
        state = value < low ? .under : value > high ? .over : .within
    }

    public var fillFraction: Double { fill / 100 }
    public var bandFraction: ClosedRange<Double> { (bandFrom / 100)...(bandTo / 100) }
}

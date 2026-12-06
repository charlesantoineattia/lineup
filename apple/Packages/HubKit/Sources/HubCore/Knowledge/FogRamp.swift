import Foundation

/// Depth cueing without a renderer fog (DESIGN §7.12.4, §7.12.5): six tiers by distance behind
/// the focus plane, from full strength to 28% opacity and 40% saturation, so the far side of the
/// map dissolves into the background. Increase Contrast raises the opacity floor to 60%.
public struct FogRamp: Sendable, Hashable {
    public static let tierCount = 6

    public var opacityFloor: Double
    public var saturationFloor: Double
    /// How far behind the focus plane the last tier starts, in map units.
    public var depthSpan: Double

    public init(increasedContrast: Bool = false, mapRadius: Double = 1) {
        opacityFloor = increasedContrast ? 0.6 : 0.28
        saturationFloor = 0.4
        depthSpan = max(mapRadius, 0.1) * 1.6
    }

    /// 0 (on or in front of the focus plane) to 5 (far side).
    public func tier(depth: Double, focusDepth: Double) -> Int {
        let behind = depth - focusDepth
        guard behind > 0 else { return 0 }
        let t = min(behind / depthSpan, 1)
        return min(Int(t * Double(Self.tierCount - 1) + 0.5), Self.tierCount - 1)
    }

    public func opacity(tier: Int) -> Double {
        1 - fraction(tier) * (1 - opacityFloor)
    }

    public func saturation(tier: Int) -> Double {
        1 - fraction(tier) * (1 - saturationFloor)
    }

    private func fraction(_ tier: Int) -> Double {
        Double(min(max(tier, 0), Self.tierCount - 1)) / Double(Self.tierCount - 1)
    }
}

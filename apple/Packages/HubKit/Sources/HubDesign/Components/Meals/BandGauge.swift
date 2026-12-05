import HubCore
import SwiftUI

/// A gauge with its target band (DESIGN §7.10), drawn on the meals day (A16), the Perso hub row
/// (A7), the Repas widget (A19) and the menu bar popover (A21). The track runs to `hi × 1.25`;
/// the band sits behind the fill and its two edges stay drawn above it, so "in the band" reads
/// even once the fill covers it. Labels, values and the state word are the caller's; the bar is
/// hidden from VoiceOver.
public struct BandGauge: View {
    public enum Style: Sendable {
        case regular
        case mini
    }

    let gauge: HubCore.Gauge
    let style: Style
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @ScaledMetric(relativeTo: .body) private var regularHeight: CGFloat = Spacing.m
    @State private var shownFill: Double = 0
    @State private var hasAppeared = false

    public init(_ gauge: HubCore.Gauge, style: Style = .regular) {
        self.gauge = gauge
        self.style = style
    }

    public var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let height = proxy.size.height
            let bandStart = width * gauge.bandFrom / 100
            let bandWidth = max(width * (gauge.bandTo - gauge.bandFrom) / 100, 2)
            ZStack(alignment: .leading) {
                Capsule().fill(.fill.quaternary)
                Rectangle()
                    .fill(Color.hub.gaugeBand)
                    .frame(width: bandWidth)
                    .overlay {
                        if contrast == .increased {
                            Rectangle().strokeBorder(.primary.opacity(0.6), lineWidth: 1)
                        }
                    }
                    .offset(x: bandStart)
                Capsule()
                    .fill(fill.gradient)
                    .frame(width: fillWidth(in: width, height: height))
                if style == .regular {
                    edge(at: bandStart, height: height)
                    edge(at: bandStart + bandWidth, height: height)
                }
            }
            .clipShape(.capsule)
        }
        .frame(height: style == .mini ? Spacing.xs : max(regularHeight, Spacing.s))
        .accessibilityHidden(true)
        .onAppear {
            guard !hasAppeared else { return }
            hasAppeared = true
            if reduceMotion {
                shownFill = gauge.fillFraction
            } else {
                withAnimation(HubMotion.gaugeFill) { shownFill = gauge.fillFraction }
            }
        }
        .onChange(of: gauge.fillFraction) { _, value in
            withAnimation(reduceMotion ? nil : HubMotion.gaugeFill) { shownFill = value }
        }
    }

    /// A value above zero always shows at least a dot, so "a little" never reads as "nothing".
    private func fillWidth(in width: CGFloat, height: CGFloat) -> CGFloat {
        guard shownFill > 0 else { return 0 }
        return max(width * shownFill, height)
    }

    private func edge(at x: CGFloat, height: CGFloat) -> some View {
        Rectangle()
            .fill(Color.hubBackground.opacity(contrast == .increased ? 1 : 0.85))
            .frame(width: 1.5, height: height)
            .offset(x: max(x - 0.75, 0))
    }

    private var fill: Color {
        switch gauge.state {
        case .under: Color.hub.gaugeUnder
        case .within: Color.hub.domainMeals
        case .over: Color.hub.gaugeOver
        }
    }
}

extension HubCore.Gauge.State {
    /// The symbol that goes with the state word: a gauge never speaks by colour alone.
    public var symbolName: String? {
        switch self {
        case .under: nil
        case .within: "checkmark"
        case .over: "arrow.up"
        }
    }

    /// The colour of the state word: green text in the band, the pending text tone above.
    public var textColor: Color {
        switch self {
        case .under: .secondary
        case .within: Color.hub.statusOkText
        case .over: Color.hub.statusPendingText
        }
    }

    /// The fill colour of the gauge in this state, for marks drawn outside a `BandGauge`.
    public var fillColor: Color {
        switch self {
        case .under: Color.hub.gaugeUnder
        case .within: Color.hub.domainMeals
        case .over: Color.hub.gaugeOver
        }
    }
}

#Preview {
    VStack(alignment: .leading, spacing: Spacing.l) {
        BandGauge(HubCore.Gauge(value: 64, band: TargetBand(low: 100, high: 125)))
        BandGauge(HubCore.Gauge(value: 112, band: TargetBand(low: 100, high: 125)))
        BandGauge(HubCore.Gauge(value: 2800, band: TargetBand(low: 2300, high: 2500)))
        BandGauge(HubCore.Gauge(value: 64, band: TargetBand(low: 100, high: 125)), style: .mini)
    }
    .padding()
}

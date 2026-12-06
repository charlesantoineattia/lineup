import HubCore
import SwiftUI

/// The runner's ring in the phase gradient (DESIGN §7.3), also drawn small in the Now bar (A15)
/// and the menu bar popover (A21). The stroke shows the elapsed fraction of the step; a 9 pt
/// ring gets the soft glow, a small one stays flat.
public struct PhaseRing<Center: View>: View {
    let phase: Timeline.Step.Kind
    let progress: Double
    let lineWidth: CGFloat
    let center: Center
    @Environment(\.colorSchemeContrast) private var contrast

    public init(
        phase: Timeline.Step.Kind, progress: Double, lineWidth: CGFloat = HubSize.ringStroke,
        @ViewBuilder center: () -> Center = { EmptyView() }
    ) {
        self.phase = phase
        self.progress = progress
        self.lineWidth = lineWidth
        self.center = center()
    }

    public var body: some View {
        let fraction = progress.isFinite ? min(max(progress, 0), 1) : 0
        let gradient = Self.gradient(for: phase)
        ZStack {
            Circle()
                .stroke(Color.primary.opacity(contrast == .increased ? 0.32 : 0.12), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(
                    AngularGradient(gradient: gradient, center: .center, startAngle: .degrees(0), endAngle: .degrees(360 * max(fraction, 0.001))),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .shadow(color: glowColor.opacity(lineWidth >= 6 ? 0.35 : 0), radius: lineWidth >= 6 ? 9 : 0)
            center
        }
        .padding(lineWidth / 2)
    }

    private var glowColor: Color {
        Self.gradient(for: phase).stops.last?.color ?? .clear
    }

    /// The gradient of a phase: orange to pink for work, mint to blue for the rests, greys
    /// for "Prêt ?".
    nonisolated public static func gradient(for phase: Timeline.Step.Kind) -> Gradient {
        switch phase {
        case .prepare: Color.hub.phasePrepare
        case .work: Color.hub.phaseWork
        case .rest, .roundRest, .circuitRest: Color.hub.phaseRest
        }
    }
}

extension Timeline.Step.Kind {
    /// The phase's leading colour, for washes and small marks.
    public var tone: Color {
        PhaseRing<EmptyView>.gradient(for: self).stops.first?.color ?? .gray
    }
}

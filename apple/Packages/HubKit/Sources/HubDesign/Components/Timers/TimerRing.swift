import SwiftUI

/// A kitchen timer's mini ring (DESIGN §7.8), drawn in Minuteurs and the Now bar (A15), the Perso
/// hero (A8) and the menu bar popover (A21). `progress` is the arc drawn, from 0 to 1, clockwise
/// from the top: callers pass what is left, so the ring drains. A paused timer draws its arc in
/// a quiet tone; a ringing one closes the ring in `timer.alarm`.
public struct TimerRing: View {
    let progress: Double
    let ringing: Bool
    let paused: Bool
    let lineWidth: CGFloat
    @Environment(\.colorSchemeContrast) private var contrast

    public init(progress: Double, ringing: Bool = false, lineWidth: CGFloat = 3) {
        self.init(progress: progress, ringing: ringing, paused: false, lineWidth: lineWidth)
    }

    public init(progress: Double, ringing: Bool, paused: Bool, lineWidth: CGFloat = 3) {
        self.progress = progress
        self.ringing = ringing
        self.paused = paused
        self.lineWidth = lineWidth
    }

    public var body: some View {
        ZStack {
            Circle()
                .stroke(ringing ? AnyShapeStyle(Color.hub.timerAlarm.opacity(0.25)) : AnyShapeStyle(.quaternary), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: ringing ? 1 : max(0, min(1, progress)))
                .stroke(arcColor, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if contrast == .increased {
                Circle()
                    .inset(by: lineWidth / 2 + 0.5)
                    .stroke(.separator, lineWidth: 1)
            }
        }
        .padding(lineWidth / 2)
        .accessibilityHidden(true)
    }

    private var arcColor: Color {
        if ringing { return .hub.timerAlarm }
        if paused { return .secondary }
        return .hub.domainRecipes
    }
}

#Preview("TimerRing") {
    HStack(spacing: Spacing.xl) {
        TimerRing(progress: 0.7).frame(width: 36, height: 36)
        TimerRing(progress: 0.4, ringing: false, paused: true).frame(width: 36, height: 36)
        TimerRing(progress: 0, ringing: true, lineWidth: 4).frame(width: 36, height: 36)
    }
    .padding()
}

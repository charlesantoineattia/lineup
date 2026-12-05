import Foundation
#if os(iOS)
import CoreHaptics
import UIKit
#endif

/// The haptic vocabulary of DESIGN §13.2, following the "Haptique" setting (`isEnabled`). Every
/// feature may call it; on the Mac it does nothing, the runner's sounds stand in.
@MainActor
final class Haptics {
    enum Pattern: Hashable, Sendable {
        /// Two heavy impacts 100 ms apart.
        case workStarts
        /// One soft impact.
        case restStarts
        /// 3, 2, 1: a rigid impact at 0.6.
        case countdown
        /// Session complete: three rising taps.
        case success
        /// Warning notification, repeated by the caller with the alarm.
        case timerAlarm
        /// An effort rated: light impact.
        case effortSaved
        /// "Fait" on a reps step: medium impact.
        case repsDone
        /// A selection changed (segmented control, chip, round pill).
        case selection
        /// A failure or a validation error.
        case error
    }

    var isEnabled = true

    #if os(iOS)
    private var engine: CHHapticEngine?
    #endif

    func play(_ pattern: Pattern) {
        #if os(iOS)
        guard isEnabled else { return }
        switch pattern {
        case .workStarts:
            impact(.heavy)
            Task {
                try? await Task.sleep(for: .milliseconds(100))
                impact(.heavy)
            }
        case .restStarts:
            impact(.soft)
        case .countdown:
            impact(.rigid, intensity: 0.6)
        case .success:
            if !playRisingTaps() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
        case .timerAlarm:
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
        case .effortSaved:
            impact(.light)
        case .repsDone:
            impact(.medium)
        case .selection:
            UISelectionFeedbackGenerator().selectionChanged()
        case .error:
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        }
        #endif
    }

    #if os(iOS)
    private func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle, intensity: CGFloat = 1) {
        UIImpactFeedbackGenerator(style: style).impactOccurred(intensity: intensity)
    }

    private func playRisingTaps() -> Bool {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return false }
        do {
            if engine == nil {
                let made = try CHHapticEngine()
                made.isAutoShutdownEnabled = true
                engine = made
            }
            guard let engine else { return false }
            try engine.start()
            let events = [0.45, 0.7, 1.0].enumerated().map { index, intensity in
                CHHapticEvent(
                    eventType: .hapticTransient,
                    parameters: [
                        CHHapticEventParameter(parameterID: .hapticIntensity, value: Float(intensity)),
                        CHHapticEventParameter(parameterID: .hapticSharpness, value: Float(0.35 + 0.2 * Double(index))),
                    ],
                    relativeTime: Double(index) * 0.12
                )
            }
            let player = try engine.makePlayer(with: CHHapticPattern(events: events, parameters: []))
            try player.start(atTime: CHHapticTimeImmediate)
            return true
        } catch {
            return false
        }
    }
    #endif
}

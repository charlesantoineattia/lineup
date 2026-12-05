import HubCore
import HubDesign
import SwiftUI

/// The timer of a recipe or guide step (DESIGN §7.7): "5 min · Riz" until it starts, then the
/// live countdown with its ring, then orange with "Arrêter" when it rings. Tapping a running one
/// pauses or resumes it; its menu adds "+1 min" and cancel.
struct TimerButton: View {
    enum Size {
        /// The overview's steps.
        case regular
        /// The cooking stepper, read at arm's length.
        case large
    }

    let guideID: String
    let guideTitle: String
    let step: Int
    let seconds: Int
    let label: String
    var size: Size = .regular
    @Environment(TimerEngine.self) private var engine
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var ringSize: CGFloat = 20

    var body: some View {
        Group {
            if let timer = engine.timer(guideID: guideID, step: step) {
                live(timer)
            } else {
                idle
            }
        }
        .animation(HubMotion.adapted(HubMotion.spring, reduceMotion: reduceMotion), value: engine.timer(guideID: guideID, step: step))
    }

    private var key: String { KitchenTimer.stepKey(guideID: guideID, step: step) }

    private var idle: some View {
        Button {
            engine.start(key: key, label: label, guide: guideTitle, seconds: TimeInterval(seconds))
        } label: {
            Label(TimersCopy.button(seconds: seconds, label: label), systemImage: "timer")
                .font(font.weight(.semibold))
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: size == .large ? .infinity : nil, minHeight: minHeight)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .tint(Color.hub.tint)
        .accessibilityLabel(TimersCopy.buttonSpoken(seconds: seconds, label: label))
    }

    private func live(_ timer: KitchenTimer) -> some View {
        Button {
            if timer.done {
                engine.dismiss(timer.key)
            } else if timer.isPaused {
                engine.resume(timer.key)
            } else {
                engine.pause(timer.key)
            }
        } label: {
            HStack(spacing: Spacing.s) {
                TimelineView(.animation(minimumInterval: 0.2, paused: timer.isPaused || timer.done)) { context in
                    TimerRing(progress: 1 - timer.progress(at: context.date), ringing: timer.done, paused: timer.isPaused, lineWidth: size == .large ? 3.5 : 3)
                        .frame(width: ringSize * scale, height: ringSize * scale)
                }
                Text(timer.done ? TimersCopy.expiredToast(timer.label) : timer.label)
                    .font(font.weight(.semibold))
                    .lineLimit(1)
                Spacer(minLength: Spacing.xs)
                    .frame(maxWidth: size == .large ? .infinity : Spacing.xs)
                if timer.done {
                    Label(TimersCopy.stop, systemImage: "checkmark")
                        .font(font.weight(.semibold))
                        .foregroundStyle(Color.hub.tint)
                } else {
                    TimerCountdown(timer: timer, font: .hub.number(size == .large ? .title3 : .body, weight: .medium))
                    Image(systemName: timer.isPaused ? "play.fill" : "pause.fill")
                        .font(font.weight(.bold))
                        .foregroundStyle(Color.hub.tint)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, Spacing.m)
            .frame(maxWidth: size == .large ? .infinity : nil, minHeight: minHeight)
            .background(background(timer), in: .capsule)
            .contentShape(.capsule)
            .modifier(Wiggle(trigger: engine.ringPulse, isOn: timer.done && !reduceMotion))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(timer.done ? TimersCopy.stop : timer.isPaused ? TimersCopy.resume : TimersCopy.pause)
        .contextMenu {
            Button(TimersCopy.addMinute, systemImage: "goforward.60") { engine.addMinute(timer.key) }
            Button(TimersCopy.cancelTimer, systemImage: "xmark", role: .destructive) { engine.cancel(timer.key) }
        }
        .accessibilityActions {
            Button(TimersCopy.addMinuteSpoken) { engine.addMinute(timer.key) }
            Button(TimersCopy.cancelTimer) { engine.cancel(timer.key) }
        }
    }

    private func background(_ timer: KitchenTimer) -> AnyShapeStyle {
        timer.done ? AnyShapeStyle(Color.hub.timerAlarm.opacity(0.18)) : AnyShapeStyle(.fill.tertiary)
    }

    private var font: Font { size == .large ? .title3 : .subheadline }
    private var scale: CGFloat { size == .large ? 1.4 : 1 }

    private var minHeight: CGFloat {
        #if os(iOS)
        size == .large ? HubSize.stepperButton - 4 : HubSize.touchTarget
        #else
        size == .large ? 44 : 28
        #endif
    }
}

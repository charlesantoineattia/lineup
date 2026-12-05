import HubCore
import HubDesign
import SwiftUI

/// One timer of Minuteurs (DESIGN §7.8): the draining ring, the label and its guide, the
/// countdown, and pause / resume and cancel. A ringing timer turns orange, wiggles with each
/// repeat of the alarm and offers "+1 min" and the `checkmark` that stops it.
struct TimerRow: View {
    let timer: KitchenTimer
    @Environment(TimerEngine.self) private var engine
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .title2) private var ringSize: CGFloat = 40

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                stacked
            } else {
                // One line while the label and the controls fit; on the narrow folded column
                // the controls move under the countdown instead of squeezing the label.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Spacing.m) {
                        info(labelLines: 1)
                        controls
                    }
                    HStack(spacing: Spacing.m) {
                        ringAndLabels(labelLines: 2)
                        VStack(alignment: .trailing, spacing: Spacing.xs) {
                            TimerCountdown(timer: timer, font: .hub.number(.title2, weight: .medium))
                            controls
                        }
                    }
                }
            }
        }
        .padding(.vertical, Spacing.xs)
        .modifier(Wiggle(trigger: engine.ringPulse, isOn: timer.done && !reduceMotion))
        .listRowBackground(timer.done ? Color.hub.timerAlarm.opacity(0.14) : nil)
        .animation(HubMotion.adapted(HubMotion.spring, reduceMotion: reduceMotion), value: timer.isPaused)
        .animation(HubMotion.adapted(HubMotion.spring, reduceMotion: reduceMotion), value: timer.done)
        .itemActions(trailing: actions)
    }

    private var stacked: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            ringAndLabels(labelLines: 3)
            HStack(spacing: Spacing.m) {
                TimerCountdown(timer: timer, font: .hub.number(.title2, weight: .medium))
                Spacer(minLength: Spacing.s)
                controls
            }
        }
    }

    private func info(labelLines: Int) -> some View {
        HStack(spacing: Spacing.m) {
            ringAndLabels(labelLines: labelLines)
            TimerCountdown(timer: timer, font: .hub.number(.title2, weight: .medium))
        }
        .accessibilityElement(children: .combine)
    }

    private func ringAndLabels(labelLines: Int) -> some View {
        HStack(spacing: Spacing.m) {
            ring
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(timer.label)
                    .font(.headline)
                    .lineLimit(labelLines)
                    .fixedSize(horizontal: labelLines == 1, vertical: false)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(timer.done ? AnyShapeStyle(Color.hub.timerAlarm) : AnyShapeStyle(.secondary))
                    .lineLimit(labelLines == 1 ? 1 : 2)
                    .fixedSize(horizontal: labelLines == 1, vertical: false)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    private var subtitle: String {
        if timer.done { return TimersCopy.ringing }
        if timer.isPaused { return [timer.guide.isEmpty ? nil : timer.guide, TimersCopy.paused].compactMap { $0 }.joined(separator: " · ") }
        return timer.guide.isEmpty ? TimersCopy.freeTimer : timer.guide
    }

    private var ring: some View {
        TimelineView(.animation(minimumInterval: 0.2, paused: timer.isPaused || timer.done)) { context in
            TimerRing(progress: 1 - timer.progress(at: context.date), ringing: timer.done, paused: timer.isPaused, lineWidth: 4)
                .overlay {
                    Image(systemName: timer.done ? "bell.fill" : timer.isPaused ? "pause.fill" : "timer")
                        .font(.system(size: ringSize * 0.34, weight: .semibold))
                        .foregroundStyle(timer.done ? Color.hub.timerAlarm : timer.isPaused ? Color.secondary : Color.hub.domainRecipes)
                        .symbolEffect(.bounce, value: reduceMotion ? 0 : engine.ringPulse)
                }
                .frame(width: ringSize, height: ringSize)
        }
    }

    @ViewBuilder
    private var controls: some View {
        HStack(spacing: Spacing.s) {
            if timer.done {
                // The pill stays small; its hit area is the full 44 pt (DESIGN §14).
                Button { engine.addMinute(timer.key) } label: {
                    Text(TimersCopy.addMinute)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.hub.tint)
                        .padding(.horizontal, Spacing.m)
                        .padding(.vertical, 6)
                        .background(Color.hub.tint.opacity(0.15), in: .capsule)
                        .hubTouchTarget(width: false)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(TimersCopy.addMinuteSpoken)
                CircleButton(TimersCopy.stop, symbol: "checkmark", prominent: true) { engine.dismiss(timer.key) }
            } else {
                CircleButton(timer.isPaused ? TimersCopy.resume : TimersCopy.pause, symbol: timer.isPaused ? "play.fill" : "pause.fill") {
                    timer.isPaused ? engine.resume(timer.key) : engine.pause(timer.key)
                }
                CircleButton(TimersCopy.cancelTimer, symbol: "xmark") { cancel() }
            }
        }
        .tint(Color.hub.tint)
    }

    private var actions: [ItemAction] {
        if timer.done {
            return [
                ItemAction(TimersCopy.stop, symbol: "checkmark", role: .primary) { engine.dismiss(timer.key) },
                ItemAction(TimersCopy.addMinute, symbol: "goforward.60") { engine.addMinute(timer.key) },
            ]
        }
        return [
            ItemAction(TimersCopy.cancelTimer, symbol: "xmark", role: .destructive) { cancel() },
            ItemAction(TimersCopy.addMinute, symbol: "goforward.60") { engine.addMinute(timer.key) },
            timer.isPaused
                ? ItemAction(TimersCopy.resume, symbol: "play.fill") { engine.resume(timer.key) }
                : ItemAction(TimersCopy.pause, symbol: "pause.fill") { engine.pause(timer.key) },
        ]
    }

    private func cancel() {
        let saved = timer
        engine.cancel(timer.key)
        toasts.show(ToastItem(TimersCopy.cancelled, symbol: "xmark", action: { [engine] in engine.reinstate(saved) }))
    }
}

/// The time left: a live system countdown while running (no per-second redraw of the row),
/// the frozen clock while paused, `0:00` in orange while ringing.
struct TimerCountdown: View {
    let timer: KitchenTimer
    let font: Font

    var body: some View {
        Group {
            if timer.done {
                Text(verbatim: Formatters.clock(0))
                    .foregroundStyle(Color.hub.timerAlarm)
            } else if timer.isPaused {
                Text(verbatim: Formatters.clock(timer.remaining(at: .now)))
                    .foregroundStyle(.secondary)
            } else {
                Text(timerInterval: Date.now...max(Date.now, timer.end), countsDown: true)
            }
        }
        .font(font)
        .monospacedDigit()
        .lineLimit(1)
        .fixedSize()
        .contentTransition(.numericText(countsDown: true))
        .accessibilityLabel(spoken)
    }

    private var spoken: String {
        if timer.done { return TimersCopy.ringing }
        let left = TimersCopy.remaining(timer.remaining(at: .now))
        return timer.isPaused ? "\(left), \(TimersCopy.paused)" : left
    }
}

/// A 44 pt round control with an SF Symbol and a spoken title.
struct CircleButton: View {
    let title: String
    let symbol: String
    let prominent: Bool
    let action: @MainActor () -> Void
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 36

    init(_ title: String, symbol: String, prominent: Bool = false, action: @escaping @MainActor () -> Void) {
        self.title = title
        self.symbol = symbol
        self.prominent = prominent
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.42, weight: .bold))
                .foregroundStyle(prominent ? AnyShapeStyle(Color.hub.onTint) : AnyShapeStyle(Color.hub.tint))
                .frame(width: size, height: size)
                .background(prominent ? AnyShapeStyle(Color.hub.tint) : AnyShapeStyle(.fill.tertiary), in: .circle)
                .hubTouchTarget()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .help(title)
    }
}

/// ±3°, three cycles, each time the alarm repeats (DESIGN §13.1). Off under Reduce Motion: the
/// orange state and the bell remain.
struct Wiggle: ViewModifier {
    let trigger: Int
    let isOn: Bool

    func body(content: Content) -> some View {
        if isOn {
            content.keyframeAnimator(initialValue: 0.0, trigger: trigger) { view, angle in
                view.rotationEffect(.degrees(angle))
            } keyframes: { _ in
                KeyframeTrack {
                    CubicKeyframe(3, duration: 0.08)
                    CubicKeyframe(-3, duration: 0.16)
                    CubicKeyframe(3, duration: 0.16)
                    CubicKeyframe(-3, duration: 0.16)
                    CubicKeyframe(3, duration: 0.16)
                    CubicKeyframe(-3, duration: 0.16)
                    CubicKeyframe(0, duration: 0.08)
                }
            }
        } else {
            content
        }
    }
}

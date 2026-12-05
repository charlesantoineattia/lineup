import HubCore
import HubDesign
import SwiftUI

#if os(iOS)
    import UIKit
#elseif os(macOS)
    import AppKit
#endif

extension TimersActivityAttributes.ContentState.Timer {
    var tone: Color { ringing ? Color.hub.timerAlarm : Color.hub.domainRecipes }
    var symbol: String { ringing ? "bell.and.waves.left.and.right.fill" : (isPaused ? "pause.fill" : "timer") }

    var stillSeconds: TimeInterval { ringing ? 0 : (pausedRemaining ?? end.timeIntervalSince(start)) }
    var length: TimeInterval { max(0, end.timeIntervalSince(start)) }

    /// The line under the label: "C'est l'heure !", "En pause", the recipe, or "Minuteur".
    var context: String {
        if ringing { return LiveActivityText.string("liveactivities.timers.ringing") }
        if isPaused { return LiveActivityText.string("liveactivities.timers.paused") }
        return guide.isEmpty ? LiveActivityText.string("liveactivities.timers.free") : guide
    }
}

extension TimersActivityAttributes.ContentState {
    /// What the system paints the activity with while a timer rings: an opaque orange wash over
    /// the background colour, light or dark, so the text keeps its contrast on any wallpaper.
    public var backgroundTint: Color? {
        isRinging ? Color.hub.timerAlarm.mix(with: Self.platter, by: 0.72) : nil
    }

    private static var platter: Color {
        #if os(iOS)
            Color(uiColor: .systemBackground)
        #else
            Color(nsColor: .windowBackgroundColor)
        #endif
    }
}

// MARK: - Lock Screen and banner

/// Every kitchen timer in one activity (DESIGN §11.2): the soonest with its ring and countdown,
/// up to three others as small labelled countdowns, then "+2". A ringing timer turns the
/// activity orange with Arrêter and +1 min, and the others fold into one line.
public struct TimersActivityView: View {
    let state: TimersActivityAttributes.ContentState
    let now: Date
    @Environment(\.dynamicTypeSize) private var typeSize

    public init(state: TimersActivityAttributes.ContentState, now: Date = .now) {
        self.state = state
        self.now = now
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            if let lead = state.lead {
                leadRow(lead)
                if lead.ringing {
                    TimerAlarmButtons(timer: lead)
                }
            }
            others
        }
        .activityPadding()
        .dynamicTypeSize(activityTypeSizes)
    }

    @ViewBuilder private var others: some View {
        if !state.others.isEmpty {
            if state.isRinging {
                if typeSize < ActivityBudget.trims {
                    OtherTimersLine(timers: state.others, more: state.more)
                }
            } else if typeSize >= ActivityBudget.folds {
                OtherTimersLine(timers: state.others, more: state.more)
            } else {
                OtherTimers(timers: state.others, more: state.more)
            }
        }
    }

    private func leadRow(_ timer: TimersActivityAttributes.ContentState.Timer) -> some View {
        HStack(spacing: Spacing.m) {
            ActivityRing(interval: timer.countdown, fraction: timer.elapsedFraction(at: now), color: timer.tone) {
                Image(systemName: timer.symbol)
                    .font(.system(.body, weight: .semibold))
                    .foregroundStyle(timer.tone)
                    .symbolEffect(.wiggle, options: .repeat(3), isActive: timer.ringing)
            }
            .frame(width: ActivityMetrics.leadRing, height: ActivityMetrics.leadRing)
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(timer.label)
                    .font(.system(.title3, design: .rounded, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(timer.context)
                    .font(timer.ringing ? .system(.subheadline, weight: .semibold) : Font.hub.rowContext)
                    .foregroundStyle(timer.ringing ? .primary : .secondary)
                    .lineLimit(1)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            if !timer.ringing {
                ClockText(interval: timer.countdown, still: timer.stillSeconds, longest: timer.length)
                    .font(.system(.largeTitle, design: .rounded, weight: .light))
                    .foregroundStyle(timer.isPaused ? .secondary : .primary)
                    .layoutPriority(1)
            }
        }
    }
}

/// Arrêter and +1 min, for the ringing timer.
struct TimerAlarmButtons: View {
    let timer: TimersActivityAttributes.ContentState.Timer

    var body: some View {
        HStack(spacing: Spacing.s) {
            ActivityButton(
                intent: StopTimerIntent(key: timer.key), title: LiveActivityText.string("liveactivities.action.stop"),
                systemImage: "checkmark", prominent: true, tint: Color.hub.timerAlarm, fills: true)
            ActivityButton(
                intent: AddTimerMinuteIntent(key: timer.key), title: LiveActivityText.string("liveactivities.action.add-minute"),
                // Orange on the orange wash is too faint: the secondary button takes the text colour.
                systemImage: "plus", tint: .primary, fills: true, symbolWithTitle: false)
            .accessibilityLabel(LiveActivityText.string("liveactivities.action.add-minute.a11y"))
        }
    }
}

/// Up to three timers after the soonest, as cells of the same width, then "+2".
struct OtherTimers: View {
    let timers: ArraySlice<TimersActivityAttributes.ContentState.Timer>
    let more: Int

    var body: some View {
        HStack(spacing: Spacing.s) {
            ForEach(timers) { timer in
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    HStack(spacing: Spacing.xxs) {
                        Image(systemName: timer.symbol)
                            .foregroundStyle(timer.tone)
                            .font(.caption2)
                        Text(timer.label)
                            .lineLimit(1)
                    }
                    .font(Font.hub.meta)
                    .foregroundStyle(.secondary)
                    ClockText(interval: timer.countdown, still: timer.stillSeconds, longest: timer.length, alignment: .leading)
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                        .foregroundStyle(timer.isPaused ? .secondary : .primary)
                }
                .padding(.horizontal, Spacing.s)
                .padding(.vertical, Spacing.xs)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: ActivityMetrics.cellCorner, style: .continuous))
                .accessibilityElement(children: .combine)
            }
            if more > 0 {
                MoreTimers(more: more)
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
            }
        }
    }
}

/// The other timers on one line, "Thé 2:39 · Sauce 3:19 · +1", where cells do not fit. As many
/// whole timers as the width takes; the rest join the "+n".
struct OtherTimersLine: View {
    let timers: ArraySlice<TimersActivityAttributes.ContentState.Timer>
    let more: Int

    var body: some View {
        ViewThatFits(in: .horizontal) {
            ForEach((1...max(1, timers.count)).reversed(), id: \.self) { count in
                line(timers.prefix(count), more: more + timers.count - min(count, timers.count))
            }
        }
        .font(.system(.footnote, design: .rounded))
        .lineLimit(1)
    }

    private func line(_ shown: ArraySlice<TimersActivityAttributes.ContentState.Timer>, more: Int) -> some View {
        HStack(spacing: Spacing.xs) {
            ForEach(Array(shown.enumerated()), id: \.element.id) { index, timer in
                if index > 0 {
                    Text(verbatim: "·").foregroundStyle(.tertiary)
                }
                HStack(spacing: Spacing.xxs) {
                    if timer.isPaused {
                        Image(systemName: "pause.fill").font(.caption2).foregroundStyle(timer.tone)
                    }
                    Text(timer.label)
                        .foregroundStyle(.secondary)
                    ClockText(interval: timer.countdown, still: timer.stillSeconds, longest: timer.length, alignment: .leading)
                        .fontWeight(.semibold)
                        .foregroundStyle(timer.isPaused ? .secondary : .primary)
                }
                .fixedSize()
                .accessibilityElement(children: .combine)
            }
            if more > 0 {
                Text(verbatim: "·").foregroundStyle(.tertiary)
                MoreTimers(more: more)
            }
            Spacer(minLength: 0)
        }
    }
}

private struct MoreTimers: View {
    let more: Int

    var body: some View {
        Text(LiveActivityText.string("liveactivities.timers.more \(more)"))
            .foregroundStyle(.secondary)
            .fixedSize()
            .accessibilityLabel(LiveActivityText.string("liveactivities.timers.more.a11y \(more)"))
    }
}

// MARK: - Dynamic Island

/// Compact leading and minimal: the soonest timer's ring, or the orange bell.
public struct TimersIslandRing: View {
    let state: TimersActivityAttributes.ContentState
    let now: Date

    public init(state: TimersActivityAttributes.ContentState, now: Date = .now) {
        self.state = state
        self.now = now
    }

    public var body: some View {
        if let lead = state.lead {
            Group {
                if lead.ringing {
                    Image(systemName: "bell.fill")
                        .font(.system(.body, weight: .semibold))
                        .foregroundStyle(Color.hub.timerAlarm)
                        .symbolEffect(.wiggle, options: .repeat(3))
                } else {
                    ActivityRing(
                        interval: lead.countdown, fraction: lead.elapsedFraction(at: now), color: lead.tone,
                        lineWidth: ActivityMetrics.compactStroke)
                    .frame(width: ActivityMetrics.compactRing, height: ActivityMetrics.compactRing)
                }
            }
            .accessibilityLabel(lead.label)
        }
    }
}

/// Compact trailing: the soonest countdown; 0:00 in orange while it rings.
public struct TimersIslandClock: View {
    let state: TimersActivityAttributes.ContentState

    public init(state: TimersActivityAttributes.ContentState) {
        self.state = state
    }

    public var body: some View {
        if let lead = state.lead {
            ClockText(interval: lead.countdown, still: lead.stillSeconds, longest: lead.length)
                .font(.system(.body, design: .rounded, weight: .semibold))
                .foregroundStyle(lead.ringing ? Color.hub.timerAlarm : Color.hub.domainRecipes)
                .dynamicTypeSize(activityTypeSizes)
        }
    }
}

public enum TimersIslandExpanded {
    public struct Leading: View {
        let state: TimersActivityAttributes.ContentState
        let now: Date

        public init(state: TimersActivityAttributes.ContentState, now: Date = .now) {
            self.state = state
            self.now = now
        }

        public var body: some View {
            if let lead = state.lead {
                ActivityRing(interval: lead.countdown, fraction: lead.elapsedFraction(at: now), color: lead.tone) {
                    Image(systemName: lead.symbol)
                        .font(.system(.body, weight: .semibold))
                        .foregroundStyle(lead.tone)
                }
                .frame(width: ActivityMetrics.islandRing, height: ActivityMetrics.islandRing)
                .padding(.leading, Spacing.xs)
            }
        }
    }

    public struct Center: View {
        let state: TimersActivityAttributes.ContentState

        public init(state: TimersActivityAttributes.ContentState) {
            self.state = state
        }

        public var body: some View {
            if let lead = state.lead {
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text(lead.context)
                        .font(Font.hub.kicker)
                        .foregroundStyle(lead.ringing ? Color.hub.timerAlarm : Color.hub.domainRecipes)
                    Text(lead.label)
                        .font(.system(.headline, design: .rounded, weight: .bold))
                        .foregroundStyle(.white)
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                .dynamicTypeSize(activityTypeSizes)
            }
        }
    }

    public struct Trailing: View {
        let state: TimersActivityAttributes.ContentState

        public init(state: TimersActivityAttributes.ContentState) {
            self.state = state
        }

        public var body: some View {
            if let lead = state.lead, !lead.ringing {
                ClockText(interval: lead.countdown, still: lead.stillSeconds, longest: lead.length)
                    .font(.system(.title, design: .rounded, weight: .light))
                    .foregroundStyle(lead.isPaused ? .secondary : .primary)
                    .padding(.trailing, Spacing.xs)
                    .dynamicTypeSize(activityTypeSizes)
            }
        }
    }

    public struct Bottom: View {
        let state: TimersActivityAttributes.ContentState
        @Environment(\.dynamicTypeSize) private var typeSize

        public init(state: TimersActivityAttributes.ContentState) {
            self.state = state
        }

        public var body: some View {
            Group {
                if let lead = state.lead, lead.ringing {
                    TimerAlarmButtons(timer: lead)
                } else if !state.others.isEmpty {
                    if typeSize >= ActivityBudget.folds {
                        OtherTimersLine(timers: state.others, more: state.more)
                    } else {
                        OtherTimers(timers: state.others, more: state.more)
                    }
                }
            }
            .padding(.horizontal, Spacing.xs)
            .dynamicTypeSize(activityTypeSizes)
        }
    }
}

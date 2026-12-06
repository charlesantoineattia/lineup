import HubCore
import HubDesign
import SwiftUI

typealias WorkoutState = WorkoutActivityAttributes.ContentState

extension WorkoutActivityAttributes.ContentState {
    var phaseLabel: String { phase.label }

    /// "Effort", "Repos · À suivre", "En pause".
    var kicker: String {
        if isPaused { return LiveActivityText.string("liveactivities.workout.paused") }
        if isUpcoming, phase != .work {
            return [phaseLabel, LiveActivityText.string("liveactivities.workout.upcoming")].joined(separator: " · ")
        }
        return phaseLabel
    }

    /// "Séance terminée" or "Séance arrêtée".
    var endTitle: String {
        LiveActivityText.string(stoppedEarly == true ? "liveactivities.workout.stopped" : "liveactivities.workout.finished")
    }

    /// "Tour 2/3 · 4/9".
    var progressLine: String {
        [
            LiveActivityText.string("liveactivities.workout.round \(round) \(rounds)"),
            LiveActivityText.string("liveactivities.workout.position \(position) \(positions)"),
        ].joined(separator: " · ")
    }

    var progressAccessibility: String {
        [
            LiveActivityText.string("liveactivities.workout.round.a11y \(round) \(rounds)"),
            LiveActivityText.string("liveactivities.workout.position.a11y \(position) \(positions)"),
        ].joined(separator: ", ")
    }

    /// "Ensuite · Pompes", or the last exercise's line.
    var nextLine: String {
        if let next { return LiveActivityText.string("liveactivities.workout.next \(next)") }
        return LiveActivityText.string("liveactivities.workout.last")
    }

    /// "12 rép.", "10 par côté", "Go".
    var repsLine: String? {
        guard isReps, let reps else { return nil }
        let display = RepsDisplay(reps)
        guard display.isCount else { return display.value }
        let defaultUnits = [CoreUnit.one, CoreUnit.many]
        if defaultUnits.contains(display.unit) {
            return LiveActivityText.string("liveactivities.workout.reps \(display.value)")
        }
        return "\(display.value) \(display.unit)"
    }

    var stillSeconds: TimeInterval { pausedRemaining ?? TimeInterval(stepSeconds) }
}

/// The plain units of `RepsDisplay`, which the short "rép." replaces.
private enum CoreUnit {
    static let one = RepsDisplay("1").unit
    static let many = RepsDisplay("2").unit
}

// MARK: - Lock Screen and banner

/// The workout on the Lock Screen, in StandBy and as the banner (DESIGN §11.2): a phase bar, the
/// phase, the exercise and its amount, the countdown, the round and position, what comes next,
/// and Pause / Suivant (or Fait on a reps step).
///
/// The 160 pt are spent in this order as the text grows: the amount goes first, then the
/// "Ensuite" line; from there on "Ouvre Lineup pour reprendre", when the app is late, takes the
/// header's place.
public struct WorkoutActivityView: View {
    let attributes: WorkoutActivityAttributes
    let state: WorkoutActivityAttributes.ContentState
    let isStale: Bool
    let now: Date
    @Environment(\.dynamicTypeSize) private var typeSize

    public init(
        attributes: WorkoutActivityAttributes, state: WorkoutActivityAttributes.ContentState, isStale: Bool = false,
        now: Date = .now
    ) {
        self.attributes = attributes
        self.state = state
        self.isStale = isStale
        self.now = now
    }

    public var body: some View {
        Group {
            if state.isFinished {
                finished
            } else {
                running
            }
        }
        .activityPadding()
        // Four rows (phase, exercise and clock, buttons, plus a line) leave no room for the
        // accessibility sizes inside 160 pt: the card stops growing at xxxLarge.
        .dynamicTypeSize(DynamicTypeSize.xSmall...DynamicTypeSize.xxxLarge)
    }

    private var showsAmount: Bool { !state.amount.isEmpty && typeSize < ActivityBudget.trims }
    private var showsNextLine: Bool { isStale || typeSize < ActivityBudget.folds }
    private var showsHeader: Bool { !(isStale && typeSize >= ActivityBudget.folds) }

    private var running: some View {
        HStack(alignment: .top, spacing: Spacing.m) {
            Capsule()
                .fill(LinearGradient(gradient: state.phase.gradient, startPoint: .top, endPoint: .bottom))
                .frame(width: ActivityMetrics.phaseBar)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Spacing.xs + Spacing.xxs) {
                if showsHeader { header }
                HStack(alignment: .center, spacing: Spacing.m) {
                    exerciseBlock
                    Spacer(minLength: 0)
                    clock
                }
                if showsNextLine {
                    Text(isStale ? LiveActivityText.string("liveactivities.workout.stale") : state.nextLine)
                        .font(isStale ? Font.hub.kicker : Font.hub.footnote)
                        .foregroundStyle(isStale ? .primary : .secondary)
                        .lineLimit(1)
                }
                WorkoutButtons(state: state, fills: true)
            }
        }
    }

    private var header: some View {
        HStack(spacing: Spacing.xs) {
            Image(systemName: state.isPaused ? "pause.fill" : state.phase.symbol)
                .foregroundStyle(state.phase.color)
                .symbolRenderingMode(.hierarchical)
            Text(state.kicker)
                .foregroundStyle(.primary)
                .layoutPriority(1)
            Spacer(minLength: Spacing.s)
            // Large text keeps the kicker whole and the progress down to "9/14".
            ViewThatFits(in: .horizontal) {
                Text(state.progressLine)
                Text(LiveActivityText.string("liveactivities.workout.position \(state.position) \(state.positions)"))
            }
            .foregroundStyle(.secondary)
            .monospacedDigit()
            .accessibilityLabel(state.progressAccessibility)
        }
        .font(Font.hub.kicker)
        .lineLimit(1)
    }

    private var exerciseBlock: some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            Text(state.exercise)
                .font(.system(.title3, design: .rounded, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if showsAmount {
                Text(state.amount)
                    .font(Font.hub.rowContext)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var clock: some View {
        if let reps = state.repsLine {
            // No priority over the name: "10 par côté" is as long as a short exercise name.
            Text(reps)
                .font(.system(.title2, design: .rounded, weight: .semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        } else {
            ClockText(interval: state.countdown, still: state.stillSeconds, longest: TimeInterval(state.stepSeconds))
                .font(.system(.largeTitle, design: .rounded, weight: .light))
                .foregroundStyle(state.isPaused ? .secondary : .primary)
                .layoutPriority(1)
        }
    }

    private var finished: some View {
        HStack(spacing: Spacing.m) {
            ZStack {
                Circle().fill(LinearGradient(gradient: state.stoppedEarly == true ? Color.hub.phaseRest : Color.hub.phaseWork, startPoint: .top, endPoint: .bottom))
                Image(systemName: state.stoppedEarly == true ? "stop.fill" : "checkmark")
                    .font(.system(.title3, weight: .bold))
                    .foregroundStyle(.white)
            }
            .frame(width: ActivityMetrics.leadRing, height: ActivityMetrics.leadRing)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(state.endTitle)
                    .font(.system(.title3, design: .rounded, weight: .bold))
                    .lineLimit(2)
                Text([attributes.sessionName, LiveActivityText.string("liveactivities.workout.finished.open")]
                    .filter { !$0.isEmpty }
                    .joined(separator: " · "))
                    .font(Font.hub.rowContext)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: Spacing.s)
            Text(LiveActivityText.string("liveactivities.workout.finished.minutes \(state.finishedMinutes ?? 0)"))
                .font(.system(.title, design: .rounded, weight: .semibold))
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize()
        }
        .accessibilityElement(children: .combine)
    }
}

/// Pause and Suivant; Reprendre and Suivant while paused; Fait on a reps step.
struct WorkoutButtons: View {
    let state: WorkoutActivityAttributes.ContentState
    var fills = false

    var body: some View {
        HStack(spacing: Spacing.s) {
            if state.isReps {
                ActivityButton(
                    intent: CompleteWorkoutStepIntent(), title: LiveActivityText.string("liveactivities.action.done"),
                    systemImage: "checkmark", prominent: true, fills: fills)
            } else {
                if state.isPaused {
                    ActivityButton(
                        intent: ResumeWorkoutActivityIntent(), title: LiveActivityText.string("liveactivities.action.resume"),
                        systemImage: "play.fill", prominent: true, fills: fills)
                } else {
                    ActivityButton(
                        intent: PauseWorkoutActivityIntent(), title: LiveActivityText.string("liveactivities.action.pause"),
                        systemImage: "pause.fill", fills: fills)
                }
                ActivityButton(
                    intent: NextWorkoutStepIntent(), title: LiveActivityText.string("liveactivities.action.next"),
                    systemImage: "forward.end.fill", fills: fills)
            }
        }
    }
}

// MARK: - Dynamic Island

/// Compact leading and minimal: the phase-coloured ring.
public struct WorkoutIslandRing: View {
    let state: WorkoutActivityAttributes.ContentState
    let now: Date

    public init(state: WorkoutActivityAttributes.ContentState, now: Date = .now) {
        self.state = state
        self.now = now
    }

    public var body: some View {
        Group {
            if state.isFinished {
                Image(systemName: state.stoppedEarly == true ? "stop.circle.fill" : "checkmark.circle.fill")
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, state.stoppedEarly == true ? Color.hub.color(.phaseRestStart) : Color.hub.color(.phaseWorkStart))
                    .font(.system(.body, weight: .semibold))
            } else {
                ActivityRing(
                    interval: state.countdown, fraction: state.elapsedFraction(at: now), color: state.phase.color,
                    lineWidth: ActivityMetrics.compactStroke)
                .frame(width: ActivityMetrics.compactRing, height: ActivityMetrics.compactRing)
            }
        }
        .accessibilityLabel(state.isFinished ? state.endTitle : state.phaseLabel)
    }
}

/// Compact trailing: the countdown in the phase colour, or the reps, or "42 min" once finished.
public struct WorkoutIslandClock: View {
    let state: WorkoutActivityAttributes.ContentState

    public init(state: WorkoutActivityAttributes.ContentState) {
        self.state = state
    }

    public var body: some View {
        Group {
            if let minutes = state.finishedMinutes {
                Text(LiveActivityText.string("liveactivities.workout.finished.minutes \(minutes)"))
                    .lineLimit(1).minimumScaleFactor(0.6)
            } else if let reps = state.repsLine {
                Text(reps).lineLimit(1).minimumScaleFactor(0.6)
            } else {
                HStack(spacing: Spacing.xxs) {
                    if state.isPaused {
                        Image(systemName: "pause.fill").font(.caption2)
                    }
                    ClockText(interval: state.countdown, still: state.stillSeconds, longest: TimeInterval(state.stepSeconds))
                }
            }
        }
        .font(.system(.body, design: .rounded, weight: .semibold))
        .monospacedDigit()
        .foregroundStyle(state.isFinished ? .white : state.phase.color)
        .dynamicTypeSize(activityTypeSizes)
    }
}

/// The expanded island's four regions, as separate views the widget places.
public enum WorkoutIslandExpanded {
    public struct Leading: View {
        let state: WorkoutActivityAttributes.ContentState
        let now: Date

        public init(state: WorkoutActivityAttributes.ContentState, now: Date = .now) {
            self.state = state
            self.now = now
        }

        public var body: some View {
            ActivityRing(interval: state.countdown, fraction: state.elapsedFraction(at: now), color: state.phase.color) {
                Image(systemName: state.isFinished
                    ? (state.stoppedEarly == true ? "stop.fill" : "checkmark")
                    : (state.isPaused ? "pause.fill" : state.phase.symbol))
                    .font(.system(.body, weight: .semibold))
                    .foregroundStyle(state.phase.color)
            }
            .frame(width: ActivityMetrics.islandRing, height: ActivityMetrics.islandRing)
            .padding(.leading, Spacing.xs)
        }
    }

    public struct Center: View {
        let attributes: WorkoutActivityAttributes
        let state: WorkoutActivityAttributes.ContentState
        let isStale: Bool
        @Environment(\.dynamicTypeSize) private var typeSize

        public init(attributes: WorkoutActivityAttributes, state: WorkoutActivityAttributes.ContentState, isStale: Bool = false) {
            self.attributes = attributes
            self.state = state
            self.isStale = isStale
        }

        /// From xxxLarge the bottom has no room for "Ouvre Lineup pour reprendre": it goes here.
        private var kicker: String {
            if state.isFinished { return state.endTitle }
            if isStale, typeSize >= ActivityBudget.folds { return LiveActivityText.string("liveactivities.workout.stale") }
            return state.kicker
        }

        public var body: some View {
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(kicker)
                    .font(Font.hub.kicker)
                    .foregroundStyle(state.isFinished ? Color.hub.color(.phaseWorkStart) : state.phase.color)
                Text(state.isFinished ? attributes.sessionName : state.exercise)
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .foregroundStyle(.white)
                    .minimumScaleFactor(0.75)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .dynamicTypeSize(activityTypeSizes)
        }
    }

    public struct Trailing: View {
        let state: WorkoutActivityAttributes.ContentState

        public init(state: WorkoutActivityAttributes.ContentState) {
            self.state = state
        }

        public var body: some View {
            Group {
                if let minutes = state.finishedMinutes {
                    Text(LiveActivityText.string("liveactivities.workout.finished.minutes \(minutes)"))
                        .lineLimit(1).fixedSize()
                } else if let reps = state.repsLine {
                    Text(reps).lineLimit(1).minimumScaleFactor(0.6)
                } else {
                    ClockText(interval: state.countdown, still: state.stillSeconds, longest: TimeInterval(state.stepSeconds))
                }
            }
            .font(.system(.title, design: .rounded, weight: .light))
            .monospacedDigit()
            .foregroundStyle(state.isPaused ? .secondary : .primary)
            .padding(.trailing, Spacing.xs)
            .dynamicTypeSize(activityTypeSizes)
        }
    }

    /// What comes next and the round over the buttons; from xxxLarge the buttons alone.
    public struct Bottom: View {
        let state: WorkoutActivityAttributes.ContentState
        let isStale: Bool
        @Environment(\.dynamicTypeSize) private var typeSize

        public init(state: WorkoutActivityAttributes.ContentState, isStale: Bool = false) {
            self.state = state
            self.isStale = isStale
        }

        private var nextLine: some View {
            HStack(spacing: Spacing.s) {
                Text(isStale ? LiveActivityText.string("liveactivities.workout.stale") : state.nextLine)
                    .foregroundStyle(isStale ? .primary : .secondary)
                Spacer(minLength: Spacing.xs)
                Text(state.progressLine)
                    .monospacedDigit()
                    .foregroundStyle(.tertiary)
                    .accessibilityLabel(state.progressAccessibility)
                    .layoutPriority(1)
            }
            .font(Font.hub.footnote)
            .lineLimit(1)
        }

        public var body: some View {
            Group {
                if state.isFinished {
                    Text(LiveActivityText.string("liveactivities.workout.finished.open"))
                        .font(Font.hub.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    VStack(alignment: .leading, spacing: Spacing.s) {
                        if typeSize < ActivityBudget.folds {
                            nextLine
                        }
                        WorkoutButtons(state: state, fills: true)
                    }
                }
            }
            .padding(.horizontal, Spacing.xs)
            .dynamicTypeSize(activityTypeSizes)
        }
    }
}

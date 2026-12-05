import AppIntents
import HubCore
import HubDesign
import SwiftUI

/// Sizes of the Live Activity surfaces, which the system bounds (160 pt of Lock Screen height,
/// the island's regions), so they live here rather than in the app's tokens.
enum ActivityMetrics {
    static let phaseBar: CGFloat = 5
    static let leadRing: CGFloat = 46
    static let islandRing: CGFloat = 44
    static let compactRing: CGFloat = 22
    static let ringStroke: CGFloat = 5
    static let compactStroke: CGFloat = 3
    static let cellCorner: CGFloat = Radius.control
}

extension Timeline.Step.Kind {
    var gradient: Gradient {
        switch self {
        case .prepare: Color.hub.phasePrepare
        case .work: Color.hub.phaseWork
        case .rest, .roundRest, .circuitRest: Color.hub.phaseRest
        }
    }

    /// The phase as one colour, for a ring or a glyph: the gradient's first stop.
    var color: Color {
        switch self {
        case .prepare: Color.hub.color(.phasePrepareStart)
        case .work: Color.hub.color(.phaseWorkStart)
        case .rest, .roundRest, .circuitRest: Color.hub.color(.phaseRestStart)
        }
    }

    var symbol: String {
        switch self {
        case .prepare: "hourglass"
        case .work: "flame.fill"
        case .rest, .roundRest, .circuitRest: "wind"
        }
    }
}

/// A ring that fills with the elapsed time. While a countdown runs it is the system's timer
/// progress view, which ticks with no update from the app; otherwise it is drawn at `fraction`.
struct ActivityRing<Center: View>: View {
    let interval: ClosedRange<Date>?
    let fraction: Double
    let color: Color
    let lineWidth: CGFloat
    let center: Center

    init(
        interval: ClosedRange<Date>?, fraction: Double, color: Color, lineWidth: CGFloat = ActivityMetrics.ringStroke,
        @ViewBuilder center: () -> Center = { EmptyView() }
    ) {
        self.interval = interval
        self.fraction = fraction
        self.color = color
        self.lineWidth = lineWidth
        self.center = center()
    }

    var body: some View {
        ZStack {
            #if os(iOS)
                if let interval {
                    ProgressView(timerInterval: interval, countsDown: false) {
                        EmptyView()
                    } currentValueLabel: {
                        EmptyView()
                    }
                    .progressViewStyle(.circular)
                    .tint(color)
                } else {
                    drawn
                }
            #else
                drawn
            #endif
            center
        }
        .accessibilityHidden(true)
    }

    private var drawn: some View {
        ZStack {
            Circle().stroke(color.opacity(0.25), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0, min(1, fraction)))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .padding(lineWidth / 2)
    }
}

/// `m:ss` that ticks by itself while `interval` runs, or a still value (paused, rung out).
struct CountdownText: View {
    let interval: ClosedRange<Date>?
    let still: TimeInterval

    var body: some View {
        if let interval {
            Text(timerInterval: interval, countsDown: true)
                .monospacedDigit()
        } else {
            Text(Formatters.clock(still))
                .monospacedDigit()
        }
    }
}

/// The longest value a countdown of `seconds` shows, as `Formatters.clock` writes it.
public enum ClockTemplate {
    public static func template(for seconds: TimeInterval) -> String {
        if seconds >= 3600 { return "0:00:00" }
        if seconds >= 600 { return "00:00" }
        return "0:00"
    }
}

/// A countdown in a box as wide as the longest value its range can show ("0:00", "00:00" or
/// "0:00:00"), so the system's timer text, which takes all the width it is offered, neither
/// pushes its row nor wraps. Set the font on it.
struct ClockText: View {
    let interval: ClosedRange<Date>?
    let still: TimeInterval
    /// The longest value it shows: the countdown's full length.
    let longest: TimeInterval
    var alignment: Alignment = .trailing

    var body: some View {
        Text(ClockTemplate.template(for: max(longest, still)))
            .monospacedDigit()
            .lineLimit(1)
            .hidden()
            .overlay(alignment: alignment) {
                CountdownText(interval: interval, still: still)
                    .multilineTextAlignment(alignment == .leading ? .leading : .trailing)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
    }
}

/// A capsule button that runs an intent from the Lock Screen or the island. One that spans its
/// share of the row keeps its words while they fit and drops to its symbol otherwise; one sized
/// to its label keeps its symbol only at the accessibility sizes.
struct ActivityButton<Intent: AppIntent>: View {
    let intent: Intent
    let title: String
    let systemImage: String
    var prominent = false
    var tint: Color = Color.hub.tint
    /// Takes an equal share of the row, for a pair that spans the activity's width.
    var fills = false
    /// False for a title that already reads as a symbol ("+1 min"): the symbol only stands in
    /// for it when the words do not fit.
    var symbolWithTitle = true
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Button(intent: intent) {
            Group {
                if fills {
                    ViewThatFits(in: .horizontal) {
                        if symbolWithTitle {
                            Label(title, systemImage: systemImage).labelStyle(.adaptive(iconOnly: false))
                        } else {
                            Text(title)
                        }
                        Label(title, systemImage: systemImage).labelStyle(.adaptive(iconOnly: true))
                    }
                    .frame(maxWidth: .infinity)
                } else {
                    Label(title, systemImage: systemImage)
                        .labelStyle(.adaptive(iconOnly: typeSize.isAccessibilitySize))
                }
            }
            .font(.system(.subheadline, weight: .semibold))
            .lineLimit(1)
        }
        .tint(tint)
        .buttonBorderShape(.capsule)
        .modifier(ProminenceStyle(prominent: prominent))
        .accessibilityLabel(title)
    }
}

private struct ProminenceStyle: ViewModifier {
    let prominent: Bool

    func body(content: Content) -> some View {
        if prominent {
            content.buttonStyle(.borderedProminent)
        } else {
            content.buttonStyle(.bordered)
        }
    }
}

struct AdaptiveLabelStyle: LabelStyle {
    let iconOnly: Bool

    func makeBody(configuration: Configuration) -> some View {
        if iconOnly {
            configuration.icon
        } else {
            HStack(spacing: Spacing.xs) {
                configuration.icon
                configuration.title
            }
        }
    }
}

extension LabelStyle where Self == AdaptiveLabelStyle {
    static func adaptive(iconOnly: Bool) -> AdaptiveLabelStyle { AdaptiveLabelStyle(iconOnly: iconOnly) }
}

/// The largest text size the Live Activities follow: the system gives them a fixed height.
let activityTypeSizes = DynamicTypeSize.xSmall...DynamicTypeSize.accessibility1

/// The Lock Screen's 160 pt hold, spent by text size: from `trims` on the activities drop their
/// optional lines, and from `folds` they fold rows of cells into a single line.
public enum ActivityBudget {
    public static let maxHeight: CGFloat = 160
    public static let trims = DynamicTypeSize.xLarge
    public static let folds = DynamicTypeSize.xxxLarge
}

extension View {
    /// The activity's padding: a little less above and below, where the height is counted.
    func activityPadding() -> some View {
        padding(.horizontal, Spacing.l).padding(.vertical, Spacing.m + Spacing.xxs)
    }
}

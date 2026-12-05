import HubCore
import HubDesign
import SwiftUI
import WidgetKit

/// "Séance" (DESIGN §11.3): the week as seven dots, "2 séances", and "Reprendre · Séance A"
/// or the next session with "Commencer".
public struct WorkoutWidgetView: View {
    let model: WorkoutModel
    let family: WidgetFamily

    public init(model: WorkoutModel, family: WidgetFamily) {
        self.model = model
        self.family = family
    }

    public var body: some View {
        Group {
            if model.availability != .ready {
                WidgetUnavailableView(availability: model.availability, family: family)
            } else {
                content
            }
        }
        .widgetURL(model.link ?? HubLinks.today)
        .widgetTypeCap(family)
    }

    /// Richest first: everything; then without the "Commencer" kicker, closer together and
    /// with a smaller button; then without the session count; then without the header.
    private var content: some View {
        FittingStack(count: 4) { variant in
            let gap = variant == 0 ? Spacing.s : Spacing.xs
            VStack(alignment: .leading, spacing: 0) {
                if variant < 3 {
                    WidgetHeader(
                        symbol: "figure.run", title: WidgetCopy.string("widgets.workout.name"), color: .hub.domainSport,
                        stale: DataTimeStamp(dataTime: model.dataTime, now: model.now))
                    Spacer(minLength: gap)
                }
                WeekDots(week: model.week, today: model.todayIndex)
                if variant < 2 {
                    HStack(alignment: .firstTextBaseline, spacing: Spacing.xs) {
                        Text(model.sessions, format: .number)
                            .font(.hub.number(.title2, weight: .bold))
                            .widgetAccentable()
                        Text(model.sessions <= 1 ? WidgetCopy.string("widgets.workout.sessions.one") : WidgetCopy.string("widgets.workout.sessions.many"))
                            .font(.system(.subheadline, design: .rounded, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .padding(.top, Spacing.xs)
                    .accessibilityElement(children: .combine)
                }
                Spacer(minLength: gap)
                next(kicker: variant == 0)
            }
        }
    }

    @ViewBuilder
    private func next(kicker: Bool) -> some View {
        switch model.next {
        case .resume(_, _, let name):
            // "Reprendre" is what tells a run apart from a new one: it always stays.
            action(verb: WidgetCopy.string("widgets.workout.resume"), name: name, symbol: "play.fill", kicker: true)
        case .start(_, _, let name):
            action(verb: WidgetCopy.string("widgets.workout.start"), name: name, symbol: "figure.run", kicker: kicker)
        case .none:
            Text(WidgetCopy.string("widgets.workout.no_programme"))
                .font(.hub.meta)
                .foregroundStyle(.secondary)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// "Commencer" over "Séance B", beside a round play button, as Fitness does. The name wraps
    /// on two lines rather than being cut.
    private func action(verb: String, name: String, symbol: String, kicker: Bool) -> some View {
        HStack(spacing: Spacing.s) {
            VStack(alignment: .leading, spacing: 0) {
                if kicker {
                    Text(verb)
                        .font(.hub.meta)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Text(name)
                    .font(.system(.subheadline, design: .rounded, weight: .bold))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            let button = HubSize.touchTarget - (kicker ? Spacing.s : Spacing.m)
            Image(systemName: symbol)
                .font(.subheadline.weight(.bold))
                .frame(width: button, height: button)
                .callToAction(in: .circle)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(WidgetCopy.string("widgets.workout.action \(verb) \(name)"))
        .accessibilityAddTraits(.isButton)
    }
}

/// Monday to Sunday, a filled dot for a day with a session, a ring around today. The dots keep
/// their size at every text size: seven of them, ring included, must fit 123 pt.
struct WeekDots: View {
    let week: [Bool]
    let today: Int
    private let size: CGFloat = Spacing.m

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(week.enumerated()), id: \.offset) { index, done in
                VStack(spacing: Spacing.xxs) {
                    ZStack {
                        Circle()
                            .fill(done ? AnyShapeStyle(Color.hub.domainSport) : AnyShapeStyle(.quaternary))
                            .widgetAccentable(done)
                        if index == today {
                            Circle()
                                .strokeBorder(Color.primary.opacity(0.55), lineWidth: 1.5)
                                .padding(-Spacing.xxs - 1)
                        }
                    }
                    .frame(width: size, height: size)
                    Text(WidgetCopy.weekdayLetter(index))
                        .font(.caption2.weight(index == today ? .bold : .regular))
                        .foregroundStyle(index == today ? Color.primary : Color.secondary)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        let days = week.enumerated().filter(\.element).map { WidgetCopy.weekdayName($0.offset) }
        return days.isEmpty ? WidgetCopy.string("widgets.workout.week.none") : WidgetCopy.string("widgets.workout.week \(days.joined(separator: ", "))")
    }
}

extension WidgetCopy {
    static func weekdayLetter(_ index: Int) -> String {
        let key = "widgets.weekday.letter.\(index)"
        return string(String.LocalizationValue(key))
    }

    static func weekdayName(_ index: Int) -> String {
        let key = "widgets.weekday.name.\(index)"
        return string(String.LocalizationValue(key))
    }
}

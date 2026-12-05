import HubCore
import HubDesign
import SwiftUI

/// L M M J V S D with the day numbers (DESIGN §7.5): a dot on the days with a session, today
/// tinted, future days dimmed and inert. A tap on a day opens it. At accessibility sizes it is
/// a list, one day per line.
struct WeekStrip: View {
    let start: LocalDay
    let today: LocalDay
    let sessions: [LocalDay: Int]
    /// The day shown in day mode; nil in week mode.
    let selected: LocalDay?
    let select: (LocalDay) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            VStack(spacing: 0) {
                ForEach(start.weekDays, id: \.self) { day in
                    if day != start { Divider() }
                    WeekStripLine(day: day, info: info(day), select: select)
                }
            }
        } else {
            HStack(spacing: 0) {
                ForEach(start.weekDays, id: \.self) { day in
                    WeekStripCell(day: day, info: info(day), select: select)
                        .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private func info(_ day: LocalDay) -> WeekStripDay {
        WeekStripDay(
            sessions: sessions[day] ?? 0,
            isToday: day == today,
            isFuture: day > today,
            isSelected: day == selected
        )
    }
}

struct WeekStripDay: Equatable {
    var sessions: Int
    var isToday: Bool
    var isFuture: Bool
    var isSelected: Bool
}

private struct WeekStripCell: View {
    let day: LocalDay
    let info: WeekStripDay
    let select: (LocalDay) -> Void
    @Environment(\.accessibilityDifferentiateWithoutColor) private var withoutColor
    @ScaledMetric(relativeTo: .title3) private var circle: CGFloat = SportMetrics.weekDay

    var body: some View {
        Button { select(day) } label: {
            VStack(spacing: Spacing.xs) {
                Text(WeekStripWords.letter(day))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(info.isToday ? AnyShapeStyle(Color.hub.tint) : AnyShapeStyle(.secondary))
                Text(String(day.day))
                    .font(.system(.title3, design: .rounded, weight: info.isToday || info.isSelected ? .bold : .medium).monospacedDigit())
                    .foregroundStyle(numberStyle)
                    .frame(width: circle, height: circle)
                    .background {
                        if info.isSelected {
                            Circle().fill(Color.hub.tint)
                        } else if info.isToday {
                            Circle().strokeBorder(Color.hub.tint, lineWidth: 1.5)
                        }
                    }
                dot
            }
            .frame(minWidth: HubSize.touchTarget, minHeight: HubSize.touchTarget)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(info.isFuture)
        .opacity(info.isFuture ? 0.35 : 1)
        .accessibilityLabel(WeekStripWords.spoken(day, sessions: info.sessions))
        .accessibilityAddTraits(info.isSelected ? .isSelected : [])
        .sensoryFeedback(.selection, trigger: info.isSelected) { _, new in new }
    }

    private var numberStyle: AnyShapeStyle {
        if info.isSelected { return AnyShapeStyle(Color.hub.onTint) }
        if info.isToday { return AnyShapeStyle(Color.hub.tint) }
        return AnyShapeStyle(.primary)
    }

    private var dot: some View {
        ZStack {
            if info.sessions > 0 {
                Circle().fill(Color.hub.domainSport)
                if withoutColor {
                    Circle().strokeBorder(.primary, lineWidth: 1).padding(-2)
                }
            }
        }
        .frame(width: HubSize.dot + 1, height: HubSize.dot + 1)
    }
}

private struct WeekStripLine: View {
    let day: LocalDay
    let info: WeekStripDay
    let select: (LocalDay) -> Void

    var body: some View {
        Button { select(day) } label: {
            HStack(spacing: Spacing.m) {
                Text(WeekStripWords.name(day))
                    .font(.body.weight(info.isToday || info.isSelected ? .bold : .regular))
                    .foregroundStyle(info.isToday || info.isSelected ? AnyShapeStyle(Color.hub.tint) : AnyShapeStyle(.primary))
                Spacer(minLength: Spacing.s)
                if info.sessions > 0 {
                    Text(SportCopy.sessions(info.sessions))
                        .font(.body)
                        .foregroundStyle(.secondary)
                }
                if info.isSelected {
                    Image(systemName: "checkmark").foregroundStyle(Color.hub.tint)
                }
            }
            .frame(minHeight: HubSize.touchTarget)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(info.isFuture)
        .opacity(info.isFuture ? 0.4 : 1)
        .accessibilityLabel(WeekStripWords.spoken(day, sessions: info.sessions))
        .accessibilityAddTraits(info.isSelected ? .isSelected : [])
    }
}

/// French day words of the strip, from the calendar rather than a table.
enum WeekStripWords {
    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = .hub
        calendar.timeZone = .gmt
        return calendar
    }

    /// "L", "M", "M", "J", "V", "S", "D".
    static func letter(_ day: LocalDay) -> String {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        return symbols[(day.weekdayFromMonday + 1) % 7].uppercased()
    }

    /// "Mardi 24".
    static func name(_ day: LocalDay) -> String {
        var style = Date.FormatStyle.dateTime.weekday(.wide).day()
        style.locale = .hub
        style.timeZone = .gmt
        style.calendar = calendar
        let text = day.noon(in: .gmt).formatted(style)
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    /// "Mardi 24, une séance".
    static func spoken(_ day: LocalDay, sessions: Int) -> String {
        sessions == 0
            ? SportCopy.string("sport.week.day.none \(name(day))")
            : SportCopy.string("sport.week.day \(name(day)) \(sessions)")
    }
}

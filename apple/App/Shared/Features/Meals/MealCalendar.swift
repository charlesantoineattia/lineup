import HubCore
import HubDesign
import SwiftUI

/// The `calendar` popover (DESIGN §7.10): a month, a dot under each day that has meals, the
/// shown day ringed, nothing after today.
struct MealCalendar: View {
    let selected: LocalDay
    let today: LocalDay
    let daysWithMeals: Set<LocalDay>
    let choose: (LocalDay) -> Void
    @State private var month: LocalDay
    @ScaledMetric(relativeTo: .body) private var cell: CGFloat = 40

    init(selected: LocalDay, today: LocalDay, daysWithMeals: Set<LocalDay>, choose: @escaping (LocalDay) -> Void) {
        self.selected = selected
        self.today = today
        self.daysWithMeals = daysWithMeals
        self.choose = choose
        _month = State(initialValue: LocalDay(year: selected.year, month: selected.month, day: 1))
    }

    var body: some View {
        VStack(spacing: Spacing.m) {
            header
            weekdayRow
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(cell), spacing: Spacing.xs), count: 7), spacing: Spacing.xs) {
                ForEach(0..<leadingBlanks, id: \.self) { _ in Color.clear.frame(width: cell, height: cell) }
                ForEach(daysOfMonth, id: \.self) { day in
                    dayCell(day)
                }
            }
            if selected != today {
                Button(MealsCopy.string("meals.action.today")) { choose(today) }
                    .font(.hub.rowContext.weight(.semibold))
                    .buttonStyle(.borderless)
                    .tint(Color.hub.tint)
                    .hubTouchTarget(width: false)
            }
        }
        .padding(Spacing.l)
        .fixedSize()
    }

    private var header: some View {
        HStack {
            Button {
                month = shifted(by: -1)
            } label: {
                Label(MealsCopy.string("meals.calendar.previous_month"), systemImage: "chevron.backward")
                    .labelStyle(.iconOnly)
                    .hubTouchTarget()
            }
            Spacer()
            Text(monthTitle)
                .font(.hub.cardTitle)
                .contentTransition(.numericText())
            Spacer()
            Button {
                month = shifted(by: 1)
            } label: {
                Label(MealsCopy.string("meals.calendar.next_month"), systemImage: "chevron.forward")
                    .labelStyle(.iconOnly)
                    .hubTouchTarget()
            }
            .disabled(shifted(by: 1) > today)
        }
        .buttonStyle(.borderless)
        .tint(Color.hub.tint)
    }

    private var weekdayRow: some View {
        HStack(spacing: Spacing.xs) {
            ForEach(Array(today.weekStart.weekDays.enumerated()), id: \.offset) { _, day in
                Text(String(Formatters.shortDay(day).prefix(1)).uppercased())
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: cell)
                    .accessibilityHidden(true)
            }
        }
    }

    private func dayCell(_ day: LocalDay) -> some View {
        let isSelected = day == selected
        let isToday = day == today
        let isFuture = day > today
        let hasMeals = daysWithMeals.contains(day)
        return Button {
            choose(day)
        } label: {
            VStack(spacing: Spacing.xxs) {
                Text(verbatim: "\(day.day)")
                    .font(.hub.number(.body, weight: isSelected || isToday ? .semibold : .regular))
                    .foregroundStyle(
                        isSelected ? AnyShapeStyle(Color.hub.onTint)
                            : isFuture ? AnyShapeStyle(.tertiary)
                            : isToday ? AnyShapeStyle(Color.hub.tint) : AnyShapeStyle(.primary))
                Circle()
                    .fill(isSelected ? AnyShapeStyle(Color.hub.onTint) : AnyShapeStyle(Color.hub.domainMeals))
                    .frame(width: HubSize.dot - 1, height: HubSize.dot - 1)
                    .opacity(hasMeals ? 1 : 0)
            }
            .frame(width: cell, height: cell)
            .background {
                if isSelected { Circle().fill(Color.hub.tint) }
            }
            .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .disabled(isFuture)
        .accessibilityLabel(Formatters.dayTitle(day, today: today))
        .accessibilityValue(hasMeals ? MealsCopy.string("meals.calendar.has_meals") : "")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var monthTitle: String {
        let date = month.noon(in: .gmt)
        var style = Date.FormatStyle.dateTime.month(.wide).year()
        style.locale = .hub
        style.timeZone = .gmt
        let text = date.formatted(style)
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    private var leadingBlanks: Int { month.weekdayFromMonday }

    private var daysOfMonth: [LocalDay] {
        var days: [LocalDay] = []
        var day = month
        while day.month == month.month {
            days.append(day)
            day = day.adding(days: 1)
        }
        return days
    }

    private func shifted(by months: Int) -> LocalDay {
        var month = self.month.month + months
        var year = self.month.year
        while month < 1 { month += 12; year -= 1 }
        while month > 12 { month -= 12; year += 1 }
        return LocalDay(year: year, month: month, day: 1)
    }
}

import HubCore
import HubDesign
import SwiftUI

/// The day's two gauges, protein and energy, with the fat and carb chips and who estimated what
/// (DESIGN §7.10). Side by side from 600 pt of container width, stacked below.
struct TotalsCard: View {
    let content: MealsDayContent
    let sideBySide: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            let layout = sideBySide
                ? AnyLayout(HStackLayout(alignment: .top, spacing: Spacing.xxl))
                : AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.l))
            layout {
                GaugeBlock(
                    title: MealsCopy.string("meals.totals.protein"),
                    value: content.shownTotals.proteinG,
                    unit: .grams,
                    band: content.targets.proteinG,
                    gauge: content.proteinGauge
                )
                if !sideBySide { Divider() }
                GaugeBlock(
                    title: MealsCopy.string("meals.totals.energy"),
                    value: content.shownTotals.kcal,
                    unit: .kcal,
                    band: content.targets.kcal,
                    gauge: content.energyGauge
                )
            }
            footer
        }
        .hubCard(radius: Radius.hero, padding: Spacing.cardPadding + Spacing.xxs)
    }

    @ViewBuilder private var footer: some View {
        let totals = content.shownTotals
        let status = MealsCopy.estimateStatus(totals, corrected: content.correctedCount)
        if totals.fatG > 0 || totals.carbsG > 0 || status != nil {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Spacing.s) {
                    macroChips(totals)
                    Spacer(minLength: Spacing.s)
                    statusLine(status)
                }
                VStack(alignment: .leading, spacing: Spacing.s) {
                    HStack(spacing: Spacing.s) { macroChips(totals) }
                    statusLine(status)
                }
            }
        }
    }

    @ViewBuilder private func macroChips(_ totals: MealTotals) -> some View {
        if totals.fatG > 0 {
            Chip(MealsCopy.string("meals.chip.fat \(MealsCopy.number(totals.fatG))"))
                .accessibilityLabel(MealsCopy.string("meals.a11y.fat \(MealsCopy.number(totals.fatG))"))
        }
        if totals.carbsG > 0 {
            Chip(MealsCopy.string("meals.chip.carbs \(MealsCopy.number(totals.carbsG))"))
                .accessibilityLabel(MealsCopy.string("meals.a11y.carbs \(MealsCopy.number(totals.carbsG))"))
        }
    }

    @ViewBuilder private func statusLine(_ status: String?) -> some View {
        if let status {
            Label {
                Text(status)
                    .contentTransition(.numericText())
            } icon: {
                Image(systemName: "sparkles")
                    .foregroundStyle(Color.hub.assistantText)
            }
            .font(.hub.footnote)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// One gauge with its title, value, target band and state word.
struct GaugeBlock: View {
    let title: String
    let value: Double
    let unit: MealsCopy.Unit
    let band: Band
    let gauge: HubCore.Gauge

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let stacked = typeSize.isAccessibilitySize
        VStack(alignment: .leading, spacing: Spacing.s) {
            if stacked {
                Text(title).font(.hub.cardTitle)
                StateWord(state: gauge.state)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
                    Text(title)
                        .font(.hub.cardTitle)
                    Spacer(minLength: Spacing.s)
                    StateWord(state: gauge.state)
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: Spacing.xs) {
                Text(MealsCopy.number(value))
                    .font(.system(.largeTitle, design: .rounded, weight: .semibold).monospacedDigit())
                    .contentTransition(.numericText(value: value))
                Text(unit == .grams ? MealsCopy.string("meals.unit.g.short") : MealsCopy.string("meals.unit.kcal.short"))
                    .font(.system(.title3, design: .rounded, weight: .medium))
                    .foregroundStyle(.secondary)
                if !stacked {
                    Spacer(minLength: Spacing.s)
                    bandCaption
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            BandGauge(gauge)
            if stacked { bandCaption }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(HubMotion.gaugeFill, value: value)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(
            MealsCopy.string(
                "meals.a11y.gauge \(unit == .grams ? MealsCopy.grams(value) : MealsCopy.kcal(value)) \(gauge.state.label) \(MealsCopy.band(band, unit: unit))"
            ))
    }
}

extension GaugeBlock {
    fileprivate var bandCaption: some View {
        Text(MealsCopy.band(band, unit: unit))
            .font(.hub.meta)
            .foregroundStyle(.secondary)
    }
}

/// "dans la cible" with its checkmark, "au-dessus" with its arrow, "sous la cible" quiet.
struct StateWord: View {
    let state: HubCore.Gauge.State
    var compact = false

    var body: some View {
        HStack(spacing: Spacing.xxs) {
            if let symbol = state.symbolName {
                Image(systemName: symbol)
                    .font(.caption.weight(.bold))
            }
            if !compact {
                Text(state.label)
            }
        }
        .font(.hub.footnote.weight(.medium))
        .foregroundStyle(state.textColor)
        .padding(.horizontal, compact ? 0 : Spacing.s)
        .padding(.vertical, compact ? 0 : Spacing.xxs)
        .background {
            if !compact, state != .under {
                Capsule().fill(state.fillColor.opacity(0.14))
            }
        }
    }
}

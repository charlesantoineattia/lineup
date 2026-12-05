import HubCore
import HubDesign
import SwiftUI

/// "Ingrédients" or "Matériel" (DESIGN §7.7), grouped by `group`: a round checkbox, the name,
/// the quantity trailing; ticked rows are struck through and dimmed. The ticks are kept per
/// guide on the device (`check:<guideId>`).
struct ChecklistCard: View {
    let guide: Guide
    /// Inside a sheet the card drops its background and its title, which the sheet's bar shows.
    var isInSheet = false
    @Environment(TimerEngine.self) private var engine
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let checked = engine.checks(for: guide.id)
        VStack(alignment: .leading, spacing: Spacing.m) {
            header(checked: checked)
            if guide.ingredients.isEmpty {
                Text(RecipesCopy.nothingToPrepare)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: Spacing.l) {
                    ForEach(groups, id: \.name) { group in
                        VStack(alignment: .leading, spacing: 0) {
                            if !group.name.isEmpty {
                                Text(group.name)
                                    .hubSectionHeaderStyle()
                                    .padding(.bottom, Spacing.xs)
                                    .accessibilityAddTraits(.isHeader)
                            }
                            ForEach(Array(group.items.enumerated()), id: \.element.index) { position, item in
                                if position > 0 { Divider().padding(.leading, 34) }
                                ChecklistRow(ingredient: item.ingredient, isOn: checked.contains(item.index)) {
                                    engine.toggleCheck(item.index, for: guide.id)
                                }
                            }
                        }
                    }
                }
            }
        }
        .animation(HubMotion.adapted(.easeOut(duration: 0.2), reduceMotion: reduceMotion), value: checked)
        .modifier(CardBackground(isOn: !isInSheet))
    }

    /// Title, count and "Tout décocher" on one line; the button goes under them in a narrow column.
    private func header(checked: Set<Int>) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
                title(checked: checked)
                Spacer(minLength: Spacing.s)
                uncheckAll(checked: checked)
            }
            VStack(alignment: .leading, spacing: Spacing.xs) {
                title(checked: checked)
                uncheckAll(checked: checked)
            }
        }
    }

    private func title(checked: Set<Int>) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
            // In the sheet the navigation bar already carries the title.
            if !isInSheet {
                Text(RecipesCopy.checklistTitle(guide.kind))
                    .font(.hub.sectionTitle)
                    .fixedSize()
                    .accessibilityAddTraits(.isHeader)
            }
            if !guide.ingredients.isEmpty {
                Text(RecipesCopy.checked(checked.count, of: guide.ingredients.count))
                    .font(.hub.number(.footnote, weight: .medium))
                    .foregroundStyle(.secondary)
                    .fixedSize()
                    .contentTransition(.numericText())
            }
        }
    }

    @ViewBuilder
    private func uncheckAll(checked: Set<Int>) -> some View {
        if !checked.isEmpty {
            Button(RecipesCopy.uncheckAll) { engine.setChecks([], for: guide.id) }
                .font(.subheadline.weight(.semibold))
                .buttonStyle(.borderless)
                .tint(Color.hub.tint)
                .fixedSize()
                .transition(.opacity)
        }
    }

    private struct Item {
        let index: Int
        let ingredient: Ingredient
    }

    private struct Group {
        let name: String
        var items: [Item]
    }

    /// Groups in the order they first appear; ingredients with no group come first.
    private var groups: [Group] {
        var result: [Group] = []
        for (index, ingredient) in guide.ingredients.enumerated() {
            let name = ingredient.group.trimmingCharacters(in: .whitespaces)
            if let i = result.firstIndex(where: { $0.name == name }) {
                result[i].items.append(Item(index: index, ingredient: ingredient))
            } else {
                result.append(Group(name: name, items: [Item(index: index, ingredient: ingredient)]))
            }
        }
        return result.sorted { $0.name.isEmpty && !$1.name.isEmpty }
    }
}

struct ChecklistRow: View {
    let ingredient: Ingredient
    let isOn: Bool
    let toggle: @MainActor () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.m) {
                CheckCircle(isOn: isOn)
                    .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 6 }
                Text(ingredient.name)
                    .font(.body)
                    .strikethrough(isOn, color: .secondary)
                    .foregroundStyle(isOn ? .secondary : .primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if !ingredient.quantity.isEmpty {
                    Text(ingredient.quantity)
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(isOn ? .tertiary : .secondary)
                        .multilineTextAlignment(.trailing)
                }
            }
            .padding(.vertical, Spacing.s)
            .frame(minHeight: HubSize.touchTarget)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([ingredient.name, ingredient.quantity].filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { toggle() }
    }
}

/// The round checkbox drawn inside a row that is itself the button (22 pt, the row is 44).
struct CheckCircle: View {
    let isOn: Bool
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 22

    var body: some View {
        ZStack {
            Circle()
                .strokeBorder(isOn ? Color.hub.tint : Color.secondary.opacity(0.6), lineWidth: 1.5)
            if isOn {
                Circle().fill(Color.hub.tint).padding(3)
                Image(systemName: "checkmark")
                    .font(.system(size: size * 0.42, weight: .heavy))
                    .foregroundStyle(Color.hub.onTint)
                    .transition(.symbolEffect(.drawOn))
            }
        }
        .frame(width: size, height: size)
        .sensoryFeedback(.selection, trigger: isOn)
        .animation(HubMotion.spring, value: isOn)
        .accessibilityHidden(true)
    }
}

struct CardBackground: ViewModifier {
    let isOn: Bool

    func body(content: Content) -> some View {
        if isOn {
            content.hubCard(radius: Radius.card)
        } else {
            content
        }
    }
}

/// "Ingrédients" from the stepper, without leaving the step (DESIGN §7.7).
struct ChecklistSheet: View {
    let guide: Guide
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            ChecklistCard(guide: guide, isInSheet: true)
                .padding(Spacing.screenMargin)
                .hubReadingWidth()
        }
        .background(Color.hubGroupedBackground)
        .navigationTitle(RecipesCopy.checklistTitle(guide.kind))
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(CommonCopy.close, systemImage: "xmark") { dismiss() }
            }
        }
        #if os(iOS)
        .presentationDetents([.medium, .large])
        #endif
    }
}

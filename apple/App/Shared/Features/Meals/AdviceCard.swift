import HubCore
import HubDesign
import SwiftUI

/// "Avis de l’assistant" under the totals (API §9.2, "The day's advice"): whether the day is balanced,
/// why, and what to add or change; a suggestion that names a recipe opens it. Dimmed with a
/// spinner while a newer advice is made; the suggestions sit beside the verdict from 600 pt.
struct AdviceCard: View {
    let advice: MealAdvice
    let stale: Bool
    let updating: Bool
    let sideBySide: Bool
    let askAgain: (() -> Void)?
    let openRecipe: (String) -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            header
            Group {
                if sideBySide, !advice.suggestions.isEmpty, !typeSize.isAccessibilitySize {
                    HStack(alignment: .top, spacing: Spacing.xxl) {
                        verdict.frame(maxWidth: .infinity, alignment: .leading)
                        suggestions.frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else {
                    VStack(alignment: .leading, spacing: Spacing.l) {
                        verdict
                        if !advice.suggestions.isEmpty { suggestions }
                    }
                }
            }
            .opacity(stale && updating ? 0.5 : 1)
        }
        .hubCard()
        .animation(HubMotion.crossFade, value: advice)
        .animation(HubMotion.crossFade, value: updating)
        .contextMenu {
            if let askAgain, !updating {
                Button(MealsCopy.string("meals.advice.again"), systemImage: "arrow.clockwise", action: askAgain)
            }
        }
    }

    private var header: some View {
        HStack(spacing: Spacing.s) {
            Label {
                Text(MealsCopy.string("meals.advice.title"))
            } icon: {
                Image(systemName: "sparkles")
            }
            .font(.hub.footnote.weight(.semibold))
            .foregroundStyle(Color.hub.assistantText)
            .accessibilityAddTraits(.isHeader)
            Spacer(minLength: Spacing.s)
            if updating {
                ProgressView()
                    .controlSize(.small)
                    .tint(Color.hub.assistantText)
                    .hubTouchTarget()
                    .accessibilityLabel(MealsCopy.string("meals.advice.a11y.updating"))
            } else if let askAgain {
                Button(action: askAgain) {
                    Label(MealsCopy.string("meals.advice.again"), systemImage: "arrow.clockwise")
                        .labelStyle(.iconOnly)
                        .font(.hub.footnote.weight(.semibold))
                        .hubTouchTarget()
                }
                .buttonStyle(.borderless)
                .tint(Color.hub.tint)
                .help(MealsCopy.string("meals.advice.again"))
            }
        }
    }

    private var verdict: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
                Image(systemName: advice.balanced ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                    .foregroundStyle(advice.balanced ? Color.hub.statusOkText : Color.hub.statusPendingText)
                    .accessibilityLabel(MealsCopy.adviceVerdict(balanced: advice.balanced))
                Text(advice.headline)
                    .font(.hub.cardTitle)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !advice.summary.isEmpty {
                Text(advice.summary)
                    .font(.hub.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            if stale, !updating {
                Text(MealsCopy.string("meals.advice.stale"))
                    .font(.hub.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(updating ? MealsCopy.string("meals.advice.a11y.updating") : "")
    }

    private var suggestions: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text(MealsCopy.string("meals.advice.suggestions"))
                .hubSectionHeaderStyle()
                .accessibilityAddTraits(.isHeader)
            ForEach(Array(advice.suggestions.enumerated()), id: \.offset) { _, suggestion in
                if let recipe = suggestion.recipe {
                    RecipeSuggestion(text: suggestion.text, recipe: recipe) { openRecipe(recipe.id) }
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
                        Image(systemName: "circle.fill")
                            .font(.system(.caption2))
                            .imageScale(.small)
                            .foregroundStyle(Color.hub.assistantText)
                            .accessibilityHidden(true)
                        Text(suggestion.text)
                            .font(.hub.body)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

/// A suggestion that names one of the user's recipes: the whole row opens it.
private struct RecipeSuggestion: View {
    let text: String
    let recipe: MealAdvice.RecipeLink
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(alignment: .center, spacing: Spacing.m) {
                Image(systemName: "frying.pan")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.hub.domainRecipes)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text(text)
                        .font(.hub.body)
                        .foregroundStyle(.primary)
                    Text(recipe.title)
                        .font(.hub.footnote.weight(.semibold))
                        .foregroundStyle(Color.hub.tint)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: Spacing.s)
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(Spacing.m)
            .frame(maxWidth: .infinity, minHeight: HubSize.touchTarget, alignment: .leading)
            .background(Color.hub.assistantFill, in: .rect(cornerRadius: Radius.control, style: .continuous))
            .contentShape(.rect(cornerRadius: Radius.control, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(MealsCopy.string("meals.advice.a11y.recipe \(text) \(recipe.title)"))
        .accessibilityHint(MealsCopy.string("meals.advice.recipe.hint"))
        .accessibilityAddTraits(.isButton)
    }
}

/// "L’assistant regarde ta journée…": the day has no advice yet and one is being made.
struct AdviceProgressRow: View {
    var body: some View {
        HStack(spacing: Spacing.s) {
            ProgressView()
                .controlSize(.small)
                .tint(Color.hub.assistantText)
            Text(MealsCopy.string("meals.advice.running"))
                .font(.hub.footnote.weight(.semibold))
                .foregroundStyle(Color.hub.assistantText)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Spacing.cardPadding)
        .padding(.vertical, Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.hub.assistantFill, in: .rect(cornerRadius: Radius.card, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// "Demander l'avis de l’assistant": a day with meals and no advice, none under way.
struct AskAdviceButton: View {
    let ask: () -> Void

    var body: some View {
        Button(action: ask) {
            Label(MealsCopy.string("meals.advice.ask"), systemImage: "sparkles")
                .font(.hub.footnote.weight(.semibold))
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .controlSize(.small)
        .tint(Color.hub.tint)
    }
}

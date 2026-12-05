import HubCore
import HubDesign
import SwiftUI

/// "Étapes" (DESIGN §7.7): numbered steps with a bold title, the text, an image and a
/// `TimerButton` when the step has a timer.
struct StepsCard: View {
    let guide: Guide
    /// The step saved by the stepper, marked "en cours".
    let current: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            Text(RecipesCopy.stepsTitle)
                .font(.hub.sectionTitle)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(guide.steps.enumerated()), id: \.offset) { index, step in
                    StepRow(guide: guide, index: index, step: step, isCurrent: index == current, isLast: index == guide.steps.count - 1)
                }
            }
        }
        .hubCard(radius: Radius.card)
    }
}

struct StepRow: View {
    let guide: Guide
    let index: Int
    let step: GuideStep
    let isCurrent: Bool
    let isLast: Bool
    @ScaledMetric(relativeTo: .headline) private var badge: CGFloat = 28

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.m) {
            VStack(spacing: 0) {
                Text(verbatim: "\(index + 1)")
                    .font(.hub.number(.subheadline, weight: .bold))
                    .foregroundStyle(isCurrent ? Color.hub.onTint : Color.hub.domainRecipes)
                    .frame(width: badge, height: badge)
                    .background(isCurrent ? AnyShapeStyle(Color.hub.domainRecipes) : AnyShapeStyle(Color.hub.domainRecipes.opacity(0.14)), in: .circle)
                    .accessibilityHidden(true)
                if !isLast {
                    Rectangle()
                        .fill(.separator)
                        .frame(width: 1.5)
                        .frame(maxHeight: .infinity)
                        .padding(.vertical, Spacing.xs)
                        .accessibilityHidden(true)
                }
            }
            VStack(alignment: .leading, spacing: Spacing.s) {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    if !step.title.isEmpty {
                        Text(step.title)
                            .font(.headline)
                    }
                    Text(step.text)
                        .font(.body)
                        .foregroundStyle(step.title.isEmpty ? .primary : .secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, Spacing.xxs)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(spoken)
                if let image = step.imageName {
                    HubImage(image, cornerRadius: Radius.control, maxPixelSize: 1200)
                        .aspectRatio(4 / 3, contentMode: .fit)
                        .frame(maxWidth: 360)
                }
                if step.hasTimer {
                    TimerButton(
                        guideID: guide.id,
                        guideTitle: guide.title,
                        step: index,
                        seconds: step.timer,
                        label: KitchenTimer.stepLabel(timerLabel: step.timerLabel, title: step.title, index: index)
                    )
                }
            }
            .padding(.bottom, isLast ? 0 : Spacing.l)
        }
    }

    private var spoken: String {
        [RecipesCopy.stepNumber(index + 1), step.title, step.text].filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

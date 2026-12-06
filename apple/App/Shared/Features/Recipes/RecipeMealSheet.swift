import HubAPI
import HubCore
import HubDesign
import SwiftUI

/// "Ajouter comme repas" (DESIGN §7.7): the portions eaten (one by default, whatever the
/// recipe makes), when, and the moment, which follows the time until one is picked. The meal
/// is named after the recipe and keeps a copy of it, so the assistant estimates the share eaten from
/// its ingredients; the toast leads to the meal's day.
struct RecipeMealSheet: View {
    static let portionRange: ClosedRange<Double> = 0.5...20

    let guide: Guide
    @Environment(MealsStore.self) private var meals
    @Environment(ToastCenter.self) private var toasts
    @Environment(Router.self) private var router
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var when = Date.now
    @State private var moment: MealMoment = .lunch
    @State private var momentChosen = false
    @State private var portions = 1.0
    @State private var prepared = false

    var body: some View {
        Form {
            Section {
                Stepper(value: $portions, in: Self.portionRange, step: 0.5) {
                    LabeledContent(RecipesCopy.string("recipes.meal.portions")) {
                        Text(RecipesCopy.portions(portions)).monospacedDigit()
                    }
                }
                .accessibilityValue(RecipesCopy.portions(portions))
            } header: {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text(verbatim: guide.title)
                        .font(.hub.cardTitle)
                        .foregroundStyle(.primary)
                        .textCase(nil)
                    if !guide.servings.isEmpty {
                        Text(RecipesCopy.string("recipes.meal.makes \(guide.servings)"))
                            .textCase(nil)
                    }
                }
                .padding(.bottom, Spacing.xs)
            }

            Section {
                DatePicker(selection: $when, displayedComponents: [.date, .hourAndMinute]) {
                    Label(RecipesCopy.string("recipes.meal.when"), systemImage: "clock")
                }
                VStack(alignment: .leading, spacing: Spacing.s) {
                    Label(RecipesCopy.string("recipes.meal.moment"), systemImage: "fork.knife")
                    MomentPicker(selection: moment) {
                        moment = $0
                        momentChosen = true
                    }
                }
                .padding(.vertical, Spacing.xs)
            } footer: {
                Text(RecipesCopy.string("recipes.meal.footnote"))
            }
        }
        .formStyle(.grouped)
        .tint(Color.hub.tint)
        .navigationTitle(RecipesCopy.addMeal)
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button { dismiss() } label: { Label(CommonCopy.cancel, systemImage: "xmark") }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(action: save) { Label(RecipesCopy.string("recipes.meal.save"), systemImage: "checkmark") }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .onAppear(perform: prepare)
        .onChange(of: when) { _, new in
            if !momentChosen { moment = MealMoment(Moment.likely(at: LocalTime(new, in: .current))) }
        }
        .presentationDetents([.medium, .large])
        #if os(macOS)
            .frame(minWidth: 440, idealWidth: 500, minHeight: 420, idealHeight: 480)
        #endif
    }

    private func prepare() {
        guard !prepared else { return }
        prepared = true
        when = MealsClock.now(mode: model.mode)
        moment = MealMoment(Moment.likely(at: LocalTime(when, in: .current)))
    }

    private func save() {
        let zone = TimeZone.current
        let day = LocalDay(when, in: zone)
        let input = MealIn(
            date: day, time: LocalTime(when, in: zone), moment: moment, text: guide.title, photo: .empty,
            tz: zone.identifier, recipe: RecipePortion(id: guide.id, portions: portions))
        meals.create(input, photo: nil)
        let router = router
        toasts.show(ToastItem(
            RecipesCopy.mealAdded(guide.title), symbol: "fork.knife", symbolColor: .hub.domainMeals,
            actionTitle: RecipesCopy.see, duration: 6,
            action: { router.open(.meals(.day(day))) }))
        dismiss()
    }
}

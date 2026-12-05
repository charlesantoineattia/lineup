import HubAPI
import HubCore
import HubDesign
import SwiftUI

/// "Corriger l'estimation…" (DESIGN §7.10): protein and energy, fat and carbs if known, in the
/// ranges `PUT /meals/{id}/estimate` takes. The person's figures replace the assistant's.
struct EstimateCorrectionSheet: View {
    let meal: Meal
    @Environment(MealsStore.self) private var store
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var protein: Double?
    @State private var kcal: Double?
    @State private var fat: Double?
    @State private var carbs: Double?
    @State private var showsValidation = false
    @State private var errorTrigger = 0
    @FocusState private var focused: Field?

    enum Field: Hashable {
        case protein, kcal, fat, carbs
    }

    init(meal: Meal) {
        self.meal = meal
        _protein = State(initialValue: meal.estimate?.proteinG)
        _kcal = State(initialValue: meal.estimate?.kcal)
        _fat = State(initialValue: meal.estimate?.fatG)
        _carbs = State(initialValue: meal.estimate?.carbsG)
    }

    var body: some View {
        Form {
            Section {
                HStack(spacing: Spacing.m) {
                    if meal.hasPhoto {
                        MealPhoto(name: meal.photo, local: nil, maxPixelSize: 240)
                            .frame(width: HubSize.thumbnail, height: HubSize.thumbnail)
                            .clipShape(.rect(cornerRadius: Radius.thumbnail, style: .continuous))
                    }
                    VStack(alignment: .leading, spacing: Spacing.xxs) {
                        Text(verbatim: "\(MealsCopy.moment(meal.moment)) · \(meal.time)")
                            .font(.hub.rowContext)
                            .foregroundStyle(.secondary)
                        if !meal.text.isEmpty {
                            Text(meal.text)
                                .font(.hub.rowTitle)
                                .lineLimit(2)
                        }
                    }
                }
                .accessibilityElement(children: .combine)
            }

            Section {
                field(.protein, title: "meals.correct.protein", unit: "meals.unit.g.short", value: $protein, range: 0...300)
                field(.kcal, title: "meals.correct.kcal", unit: "meals.unit.kcal.short", value: $kcal, range: 0...5000)
            } footer: {
                if showsValidation, protein == nil || kcal == nil {
                    Label(MealsCopy.string("meals.correct.required"), systemImage: "exclamationmark.circle.fill")
                        .foregroundStyle(Color.hub.statusAttentionText)
                }
            }

            Section {
                field(.fat, title: "meals.correct.fat", unit: "meals.unit.g.short", value: $fat, range: 0...300)
                field(.carbs, title: "meals.correct.carbs", unit: "meals.unit.g.short", value: $carbs, range: 0...600)
            } header: {
                Text(MealsCopy.string("meals.correct.optional"))
            } footer: {
                Text(MealsCopy.string("meals.correct.footer"))
            }
        }
        .formStyle(.grouped)
        .navigationTitle(MealsCopy.string("meals.correct.title"))
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button { dismiss() } label: { Label(CommonCopy.cancel, systemImage: "xmark") }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(action: save) { Label(CommonCopy.save, systemImage: "checkmark") }
            }
        }
        .sensoryFeedback(.error, trigger: errorTrigger)
        .tint(Color.hub.tint)
        .onAppear { focused = .protein }
        .presentationDetents([.medium, .large])
        #if os(macOS)
            .frame(minWidth: 420, idealWidth: 480, minHeight: 420)
        #endif
    }

    private func field(
        _ field: Field, title: String.LocalizationValue, unit: String.LocalizationValue, value: Binding<Double?>,
        range: ClosedRange<Double>
    ) -> some View {
        let outOfRange = value.wrappedValue.map { !range.contains($0) } ?? false
        return VStack(alignment: .leading, spacing: Spacing.xs) {
            LabeledContent {
                HStack(spacing: Spacing.xs) {
                    TextField(
                        MealsCopy.string(title), value: value,
                        format: .number.locale(.hub).precision(.fractionLength(0...1))
                    )
                    .labelsHidden()
                    .multilineTextAlignment(.trailing)
                    .font(.hub.number(.body, weight: .medium))
                    .focused($focused, equals: field)
                    #if os(iOS)
                        .keyboardType(.decimalPad)
                    #endif
                    Text(MealsCopy.string(unit))
                        .foregroundStyle(.secondary)
                }
            } label: {
                Text(MealsCopy.string(title))
            }
            if outOfRange {
                Text(MealsCopy.string("meals.correct.range \(MealsCopy.number(range.upperBound))"))
                    .font(.hub.footnote)
                    .foregroundStyle(Color.hub.statusAttentionText)
            }
        }
    }

    private var isValid: Bool {
        guard let protein, let kcal else { return false }
        return (0...300).contains(protein) && (0...5000).contains(kcal)
            && fat.map { (0...300).contains($0) } ?? true
            && carbs.map { (0...600).contains($0) } ?? true
    }

    private func save() {
        guard isValid, let protein, let kcal else {
            showsValidation = true
            errorTrigger += 1
            return
        }
        let correction = EstimateCorrection(proteinG: protein, kcal: kcal, fatG: fat, carbsG: carbs)
        let store = store
        let toasts = toasts
        let meal = meal
        Task {
            do {
                try await store.correctEstimate(meal, correction)
            } catch {
                toasts.show(MealsToasts.failure(error) {
                    Task { try? await store.correctEstimate(meal, correction) }
                })
            }
        }
        dismiss()
    }
}

import Foundation
import HubCore

/// A recipe as its editor holds it (DESIGN §7.7, "Modifier"): each ingredient and step keeps
/// an id of its own, so moving one moves its field, its focus and its VoiceOver position.
struct RecipeDraft: Hashable, Sendable {
    struct Line<Value: Hashable & Sendable>: Hashable, Sendable, Identifiable {
        let id: UUID
        var value: Value

        init(_ value: Value) {
            id = UUID()
            self.value = value
        }
    }

    static let titleLimit = 120
    static let descriptionLimit = 2000
    static let servingsLimit = 60
    static let nameLimit = 200
    static let quantityLimit = 60
    static let groupLimit = 80
    static let stepTitleLimit = 120
    static let stepTextLimit = 2000
    static let timerLabelLimit = 60
    static let maxLines = 100
    /// Minutes, the server's limit on `duration_minutes`; a step's timer goes to 24 hours.
    static let durationRange = 0...1440

    var title: String
    var description: String
    var servings: String
    var durationMinutes: Int
    var ingredients: [Line<Ingredient>]
    var steps: [Line<GuideStep>]

    init(_ guide: Guide) {
        title = guide.title
        description = guide.description
        servings = guide.servings
        durationMinutes = guide.durationMinutes
        ingredients = guide.ingredients.map(Line.init)
        steps = guide.steps.map(Line.init)
    }

    /// What problems keep the draft from being saved, in the order the form shows them.
    enum Problem: Hashable {
        case title
        case noStep
        case step(UUID)
        case ingredient(UUID)
    }

    /// Lines left wholly empty are dropped rather than refused: an ingredient or a step added
    /// and never filled in.
    var problems: [Problem] {
        var found: [Problem] = []
        if title.trimmed.isEmpty { found.append(.title) }
        let steps = keptSteps
        if steps.isEmpty { found.append(.noStep) }
        for line in steps where line.value.text.trimmed.isEmpty { found.append(.step(line.id)) }
        for line in keptIngredients where line.value.name.trimmed.isEmpty { found.append(.ingredient(line.id)) }
        return found
    }

    var isValid: Bool { problems.isEmpty }

    private var keptIngredients: [Line<Ingredient>] {
        ingredients.filter { !($0.value.name.trimmed.isEmpty && $0.value.quantity.trimmed.isEmpty) }
    }

    private var keptSteps: [Line<GuideStep>] {
        steps.filter { !($0.value.text.trimmed.isEmpty && $0.value.title.trimmed.isEmpty && $0.value.timer == 0) }
    }

    /// `PUT /guides/{id}`'s body. A step's image is sent back as it was: the app does not
    /// change images.
    var edit: RecipeEdit {
        RecipeEdit(
            title: title.trimmed, description: description.trimmingCharacters(in: .whitespacesAndNewlines),
            servings: servings.trimmed, durationMinutes: durationMinutes,
            ingredients: keptIngredients.map {
                Ingredient(name: $0.value.name.trimmed, quantity: $0.value.quantity.trimmed, group: $0.value.group.trimmed)
            },
            steps: keptSteps.map {
                var step = $0.value
                step.title = step.title.trimmed
                step.text = step.text.trimmingCharacters(in: .whitespacesAndNewlines)
                step.timerLabel = step.timer > 0 ? step.timerLabel.trimmed : ""
                return step
            })
    }

    mutating func addIngredient() {
        guard ingredients.count < Self.maxLines else { return }
        ingredients.append(Line(Ingredient(name: "", group: ingredients.last?.value.group ?? "")))
    }

    mutating func addStep() {
        guard steps.count < Self.maxLines else { return }
        steps.append(Line(GuideStep(text: "")))
    }

    /// `offset` -1 moves a line up, +1 down; nothing past either end.
    static func move<Value>(_ id: UUID, by offset: Int, in lines: inout [Line<Value>]) {
        guard let index = lines.firstIndex(where: { $0.id == id }) else { return }
        let target = index + offset
        guard lines.indices.contains(target) else { return }
        lines.swapAt(index, target)
    }
}

extension String {
    fileprivate var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

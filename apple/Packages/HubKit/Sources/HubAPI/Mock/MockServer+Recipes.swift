import Foundation
import HubCore

// Editing, deleting and restoring a recipe, a meal of a recipe, and the requests to the assistant
// (`docs/hub-api.md` §9.1, §9.2, §9.5).

/// A request to the assistant as the mock keeps it: done six seconds after it was sent, with the
/// recipe "she" saved.
struct MockAssistantRequest: Sendable {
    var request: AssistantRequest
    var text: String
    var sent: Date
}

extension MockServer {
    static let assistantAnswerSeconds: TimeInterval = 6
    static let assistantPerMinute = 3

    func updateGuide(_ id: String, _ request: MockRequest, ifMatch: String?) throws(APIError) -> MockResponse {
        guard let index = db.guides.firstIndex(where: { $0.id == id }) else { throw .notFound }
        var guide = db.guides[index]
        guard guide.isEditable else { throw .invalid(field: "kind", detail: "Only recipes and guides are edited here.") }
        if let ifMatch, ifMatch != "*", ifMatch != guide.rev { throw .changedElsewhere(current: Self.current(guide)) }
        let edit = try request.decode(RecipeEdit.self)
        try Self.validate(edit)
        guide.title = edit.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guide.description = edit.description
        guide.servings = edit.servings
        guide.durationMinutes = edit.durationMinutes
        guide.ingredients = edit.ingredients
        guide.steps = edit.steps
        guide.updatedAt = db.clock.now
        guide.rev = db.nextHex(16)
        db.guides[index] = guide
        return .json(GuideSaved(guide: guide))
    }

    func deleteGuide(_ id: String, ifMatch: String?) throws(APIError) -> MockResponse {
        guard let index = db.guides.firstIndex(where: { $0.id == id }) else { throw .notFound }
        let guide = db.guides[index]
        if let ifMatch, ifMatch != "*", ifMatch != guide.rev { throw .changedElsewhere(current: Self.current(guide)) }
        db.trash[id] = guide
        db.guides.remove(at: index)
        return .noContent
    }

    func restoreGuide(_ id: String) throws(APIError) -> MockResponse {
        guard var guide = db.trash[id] else { throw .notFound }
        guard !db.guides.contains(where: { $0.id == id }) else {
            throw .server(status: 409, code: "exists", detail: "A guide \(id) exists again: it was not restored.")
        }
        db.trash[id] = nil
        guide.updatedAt = db.clock.now
        db.guides.append(guide)
        return .json(GuideSaved(guide: guide))
    }

    /// The copy of a recipe a new meal keeps (`recipe_in` on the hub).
    func mealRecipe(_ portion: RecipePortion?) throws(APIError) -> MealRecipe? {
        guard let portion else { return nil }
        guard let guide = db.guides.first(where: { $0.id == portion.id }), guide.kind == .recipe else {
            throw .invalid(field: "recipe.id", detail: "No such recipe.")
        }
        guard RecipePortion.range.contains(portion.portions) else {
            throw .invalid(field: "recipe.portions", detail: "recipe.portions must be a number from 0.25 to 50.")
        }
        return MealRecipe(
            id: guide.id, title: guide.title, servings: guide.servings, portions: portion.portions,
            ingredients: guide.ingredients)
    }

    func assistantRoute(_ request: MockRequest, parts: [String]) throws(APIError) -> MockResponse {
        switch (request.method, Self.shape(parts, words: ["requests"])) {
        case ("POST", "requests"):
            guard let body = request.body,
                let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any]
            else { throw .badRequest(detail: "The body must be a JSON object.") }
            if let other = object.keys.sorted().first(where: { $0 != "text" }) {
                throw .invalid(field: other, detail: "A request to Assistant holds only its text.")
            }
            let text = (object["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { throw .invalid(field: "text", detail: "text is required: what to ask Assistant.") }
            guard text.count <= AssistantRequestIn.limit else {
                throw .invalid(field: "text", detail: "text is too long (at most 2000 characters).")
            }
            let wall = Date()
            db.assistantSent.removeAll { wall.timeIntervalSince($0) >= 60 }
            guard db.assistantSent.count < Self.assistantPerMinute else { throw .rateLimited(retryAfter: .seconds(60)) }
            db.assistantSent.append(wall)
            let entry = AssistantRequest(id: "r_" + db.nextHex(), status: .queued, createdAt: db.clock.now)
            db.assistantRequests[entry.id] = MockAssistantRequest(request: entry, text: text, sent: wall)
            return .json(AssistantRequestResponse(request: entry), status: 202)

        case ("GET", "requests/*"):
            guard let entry = db.assistantRequests[parts[1]] else { throw .notFound }
            return .json(AssistantRequestResponse(request: entry.request))

        default:
            throw .notFound
        }
    }

    static func validate(_ edit: RecipeEdit) throws(APIError) {
        if edit.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw .invalid(field: "title", detail: "title is required.")
        }
        if edit.title.count > 120 { throw .invalid(field: "title", detail: "title is too long (at most 120 characters).") }
        if !(0...1440).contains(edit.durationMinutes) {
            throw .invalid(field: "duration_minutes", detail: "duration_minutes must be a whole number from 0 to 1440, or null.")
        }
        if edit.steps.isEmpty { throw .invalid(field: "steps", detail: "steps must be a non-empty list.") }
        for (index, ingredient) in edit.ingredients.enumerated()
        where ingredient.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw .invalid(field: "ingredients[\(index)].name", detail: "ingredients[\(index)].name is required.")
        }
        for (index, step) in edit.steps.enumerated() {
            if step.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                throw .invalid(field: "steps[\(index)].text", detail: "steps[\(index)].text is required.")
            }
            if !(0...86_400).contains(step.timer) {
                throw .invalid(field: "steps[\(index)].timer", detail: "steps[\(index)].timer must be between 0 and 86400 seconds.")
            }
        }
    }

    /// A model as the hub's `current` carries it.
    static func current(_ value: some Encodable) -> JSONValue? {
        guard let data = try? HubJSON.encoder().encode(value) else { return nil }
        return try? JSONDecoder().decode(JSONValue.self, from: data)
    }
}

extension MockDatabase {
    /// The requests sent long enough ago are answered: the assistant "saves" a recipe with the
    /// ingredients named, and the request lists it.
    mutating func finishAssistantRequests() {
        let wall = Date()
        var requests = assistantRequests
        for (id, entry) in assistantRequests where !entry.request.status.isFinished {
            guard wall.timeIntervalSince(entry.sent) >= MockServer.assistantAnswerSeconds else {
                requests[id]?.request.status = .running
                continue
            }
            let guide = Self.assistantRecipe(for: entry.text, number: guides.count, at: clock.now)
            guides.removeAll { $0.id == guide.id }
            guides.append(guide)
            requests[id]?.request.status = .done
            requests[id]?.request.finishedAt = clock.now
            requests[id]?.request.guides = [guide.id]
        }
        assistantRequests = requests
    }

    static func assistantRecipe(for text: String, number: Int, at now: Date) -> Guide {
        let named = text.split(separator: ":", maxSplits: 1).last.map(String.init) ?? text
        let words = named.split(whereSeparator: { ",.\n".contains($0) })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && $0.count <= 30 }
            .prefix(3)
        let ingredients = words.isEmpty ? ["courgette", "feta", "citron"] : Array(words)
        let title = "Poêlée " + ingredients.joined(separator: ", ")
        return Guide(
            id: "assistant-\(number)-" + String(ingredients.joined(separator: "-").lowercased().filter { $0.isLetter || $0 == "-" }.prefix(40)),
            kind: .recipe, title: title, description: "Proposée par l’assistant, en 20 minutes.", createdAt: now,
            updatedAt: now, servings: "2 personnes", durationMinutes: 20,
            ingredients: ingredients.map { Ingredient(name: $0.capitalized, quantity: "150 g") },
            steps: [
                GuideStep(text: "Tailler les ingrédients en morceaux réguliers."),
                GuideStep(text: "Les faire sauter à feu vif avec un filet d’huile.", timer: 480, timerLabel: "Poêlée"),
                GuideStep(text: "Assaisonner, servir aussitôt."),
            ],
            rev: String(format: "%016x", number &* 0x9E37_79B9))
    }
}

import Foundation
import HubCore
import HubFixtures
import Testing
@testable import HubAPI

@Suite("Recipe actions")
struct RecipeActionsTests {
    static let recipeID = "poulet-riz-brocoli"

    @Test("The routes carry If-Match, an idempotency key and only the text")
    func routes() throws {
        let edit = RecipeEdit(title: "Poulet", steps: [GuideStep(text: "Cuire.", timer: 600)])
        let update = Routes.Guides.update(Self.recipeID, edit, rev: "7ae8")
        #expect(update.ifMatch == "7ae8")
        #expect(update.routeDescription.hasPrefix("PUT /guides/poulet-riz-brocoli"))
        #expect(update.idempotencyKey == nil)
        let body = bodyObject(try HubJSON.encoder().encode(edit))
        #expect(Set(body.keys) == ["title", "description", "servings", "duration_minutes", "ingredients", "steps"])
        #expect(Routes.Guides.delete(Self.recipeID, rev: "7ae8").ifMatch == "7ae8")
        #expect(Routes.Guides.delete(Self.recipeID).ifMatch == nil)
        #expect(Routes.Guides.restore(Self.recipeID).routeDescription.hasPrefix("POST /guides/poulet-riz-brocoli/restore"))

        let ask = Routes.Assistant.send("Trois recettes avec feta")
        #expect(ask.idempotencyKey != nil)
        #expect(Routes.Assistant.send("x", idempotencyKey: "k-9").idempotencyKey == "k-9")
        #expect(bodyObject(try HubJSON.encoder().encode(AssistantRequestIn(text: "x"))).keys.sorted() == ["text"])

        let meal = MealIn(
            date: "2026-11-26", time: "12:30", moment: .lunch, text: "", photo: .empty,
            recipe: RecipePortion(id: Self.recipeID, portions: 1.5))
        let recipe = bodyObject(try HubJSON.encoder().encode(meal))["recipe"] as? [String: Any]
        #expect(recipe?["id"] as? String == Self.recipeID && recipe?["portions"] as? Double == 1.5)
    }

    @Test("A recipe is edited on its rev; an older rev answers 412 with the current one")
    func edit() async throws {
        let mock = fixedMock()
        let guide = try await mock.send(Routes.Guides.get(Self.recipeID)).guide
        let rev = try #require(guide.rev)
        var edit = RecipeEdit(guide)
        edit.servings = "5 boîtes"
        edit.ingredients.append(Ingredient(name: "Citron", quantity: "1"))
        edit.steps.swapAt(0, 1)
        let saved = try await mock.send(Routes.Guides.update(Self.recipeID, edit, rev: rev)).guide
        #expect(saved.servings == "5 boîtes" && saved.ingredients.last?.name == "Citron")
        #expect(saved.steps.first?.title == guide.steps[1].title)
        #expect(saved.rev != rev)
        do {
            _ = try await mock.send(Routes.Guides.update(Self.recipeID, RecipeEdit(guide), rev: rev))
            Issue.record("expected a 412")
        } catch {
            let current = try #require(error.currentItem(as: Guide.self))
            #expect(current.servings == "5 boîtes")
        }
        await #expect(throws: APIError.invalid(field: "steps[0].text", detail: "steps[0].text is required.")) {
            try await mock.send(Routes.Guides.update(Self.recipeID, RecipeEdit(title: "x", steps: [GuideStep(text: " ")]), rev: nil))
        }
        await #expect(throws: APIError.invalid(field: "kind", detail: "Only recipes and guides are edited here.")) {
            try await mock.send(Routes.Guides.update("programme-haut-du-corps", edit, rev: nil))
        }
    }

    @Test("A deleted recipe leaves the list and comes back once")
    func deleteAndRestore() async throws {
        let mock = fixedMock()
        _ = try await mock.send(Routes.Guides.delete(Self.recipeID))
        #expect(try await !mock.send(Routes.Guides.list()).guides.contains { $0.id == Self.recipeID })
        await #expect(throws: APIError.notFound) { try await mock.send(Routes.Guides.get(Self.recipeID)) }
        let restored = try await mock.send(Routes.Guides.restore(Self.recipeID)).guide
        #expect(restored.title == "Poulet, riz et brocoli")
        await #expect(throws: APIError.notFound) { try await mock.send(Routes.Guides.restore(Self.recipeID)) }
    }

    @Test("A meal of a recipe keeps a copy of it and takes its title")
    func mealOfARecipe() async throws {
        let mock = fixedMock()
        let input = MealIn(
            date: "2026-11-26", time: "19:30", moment: .dinner, text: "", photo: .empty,
            recipe: RecipePortion(id: Self.recipeID, portions: 2))
        let meal = try await mock.send(Routes.Meals.create(input)).meal
        #expect(meal.text == "Poulet, riz et brocoli")
        #expect(meal.recipe?.portions == 2 && meal.recipe?.ingredients.count == 5)
        var unknown = input
        unknown.recipe = RecipePortion(id: "programme-haut-du-corps")
        await #expect(throws: APIError.invalid(field: "recipe.id", detail: "No such recipe.")) {
            try await mock.send(Routes.Meals.create(unknown))
        }
        let fixture = try Fixtures.decode(MealResponse.self, from: "meal-from-recipe").meal
        // The hub writes the share eaten and its ingredients under the title (#154).
        let title = try #require(fixture.recipe?.title)
        #expect(fixture.recipe?.portions == 1.5 && fixture.text.hasPrefix("\(title) (1,5 portions sur 5)\n- "))
    }

    @Test("A request to Assistant is taken, then refused past three a minute")
    func assistant() async throws {
        let mock = fixedMock()
        let sent = try await mock.send(Routes.Assistant.send("Propose-moi 3 recettes avec : courgette, feta"))
        #expect(sent.request.status == .queued && sent.request.id.hasPrefix("r_"))
        let read = try await mock.send(Routes.Assistant.get(sent.request.id))
        #expect(read.request.status == .running)
        _ = try await mock.send(Routes.Assistant.send("Une autre"))
        _ = try await mock.send(Routes.Assistant.send("Encore une"))
        await #expect(throws: APIError.rateLimited(retryAfter: .seconds(60))) {
            try await mock.send(Routes.Assistant.send("Une de trop"))
        }
        await #expect(throws: APIError.notFound) { try await mock.send(Routes.Assistant.get("r_000000000000")) }
        let done = try Fixtures.decode(AssistantRequestResponse.self, from: "assistant-request-done").request
        #expect(done.status == .done && done.guides == ["salade-de-courgettes-feta-citron"])
        let recipe = MockDatabase.assistantRecipe(for: "Avec : courgette, feta, citron", number: 3, at: Fixtures.now)
        #expect(recipe.ingredients.map(\.name) == ["Courgette", "Feta", "Citron"])
    }
}

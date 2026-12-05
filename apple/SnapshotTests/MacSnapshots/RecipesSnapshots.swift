import SwiftUI
import XCTest

@testable import Lineup

/// Recettes, Guides, the overview, the stepper and the checklist on the Mac (A15).
@MainActor
final class RecipesSnapshots: XCTestCase {
    func testRecipeScreens() async throws {
        let model = AppModel.preview()
        await model.guides.refresh()
        await model.guides.load(guide: KitchenDemo.recipeID)
        await model.guides.load(guide: KitchenDemo.guideID)
        model.timers.seedDemo()

        try snapshotScreen(.recipes(.list(kind: .recipe)), named: "recipes-list", model: model)
        try snapshotScreen(.recipes(.list(kind: .guide)), named: "guides-list", model: model)
        try snapshotScreen(.recipes(.overview(guideID: KitchenDemo.recipeID)), named: "recipe-overview", model: model)
        try snapshotScreen(.recipes(.overview(guideID: KitchenDemo.guideID)), named: "guide-overview", model: model)
        try snapshotScreen(.recipes(.stepper(guideID: KitchenDemo.recipeID, step: 1)), named: "stepper", model: model)
        try snapshotScreen(.recipes(.stepper(guideID: KitchenDemo.recipeID, step: 4)), named: "stepper-last", model: model)
        try snapshotScreen(.recipes(.checklist(guideID: KitchenDemo.recipeID)), named: "checklist", model: model)
    }

    func testRecipeListEmpty() async throws {
        let model = AppModel.preview(.init(scenario: .empty, clock: .fixed(.now)))
        await model.guides.refresh()
        try snapshotScreen(.recipes(.list(kind: .recipe)), named: "recipes-list-empty", model: model)
    }

    func testRecipeListOffline() async throws {
        let model = AppModel.preview(.init(scenario: .offline, clock: .fixed(.now)))
        await model.guides.refresh()
        try snapshotScreen(.recipes(.list(kind: .recipe)), named: "recipes-list-offline", model: model)
    }
}

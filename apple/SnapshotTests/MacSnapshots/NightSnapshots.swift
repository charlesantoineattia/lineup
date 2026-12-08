import HubAPI
import HubCore
import SwiftUI
import XCTest

@testable import Lineup

/// Portrait and Rêves (docs/hub-api.md §21, §22) on the demo's sample data: in the split view
/// under the assistant's sidebar item, light and dark, and the empty hub.
@MainActor
final class NightSnapshots: XCTestCase {
    func testPortrait() throws {
        try snapshotScreen(.settings(.portrait), named: "night-portrait")
    }

    func testDreams() throws {
        try snapshotScreen(.settings(.dreams), named: "night-dreams")
    }

    func testEmptyHub() throws {
        let options = MockOptions(scenario: .empty, clock: .fixed(MockOptions.fixedNow))
        try snapshotScreen(.settings(.portrait), named: "night-portrait-empty", model: .preview(options))
        try snapshotScreen(.settings(.dreams), named: "night-dreams-empty", model: .preview(options))
    }
}

/// Where the two screens live: the assistant's tab and sidebar item, Réglages › Assistant, and
/// their links; each listed only while the hub serves its feature.
@MainActor
final class NightNavigationTests: XCTestCase {
    func testLinksOpenUnderTheAssistant() {
        XCTAssertEqual(DeepLink.url(for: .settings(.portrait))?.absoluteString, "hub://portrait")
        XCTAssertEqual(DeepLink.url(for: .settings(.dreams))?.absoluteString, "hub://dreams")
        XCTAssertNil(DeepLink("hub://portrait/x"))

        let phone = Router(layout: .tabs)
        phone.reveal(.settings(.dreams))
        XCTAssertEqual(phone.tab, .assistant)
        XCTAssertEqual(phone.stacks[.assistant], [.settings(.dreams)])

        let mac = Router(layout: .columns)
        mac.reveal(.settings(.portrait))
        XCTAssertEqual(mac.sidebar, .assistant)
        XCTAssertEqual(mac.contentRoute, .settings(.assistantHome))
        XCTAssertEqual(mac.detail, .settings(.portrait))

        let options = LaunchOptions.from(arguments: ["-HubRoute", "hub://portrait"])
        XCTAssertEqual(options.link, .route(.settings(.portrait)))
    }

    func testEachScreenNeedsItsFeature() {
        XCTAssertEqual(Route.settings(.portrait).features, [.portrait])
        XCTAssertEqual(Route.settings(.dreams).features, [.dreams])

        let capabilities = HubCapabilities(defaults: nil)
        capabilities.update(HubAbout(features: ["followups", "dreams"]))
        XCTAssertEqual(AssistantScreen.offered(by: capabilities), [.dreams, .followUps])
        XCTAssertTrue(capabilities.offers(Place.assistant))

        capabilities.update(HubAbout(features: ["portrait", "dreams", "followups", "sentinel", "autonomy"]))
        XCTAssertEqual(AssistantScreen.offered(by: capabilities), AssistantScreen.allCases)

        capabilities.update(HubAbout(features: ["reminders"]))
        XCTAssertFalse(capabilities.offers(Place.assistant), "nothing of the assistant served: no tab")
    }

    func testAReminderFromADreamStartsFromItsWords() {
        let long = String(repeating: "a", count: 250)
        let model = ReminderFormModel(
            reminder: nil, space: .perso, today: LocalDay(year: 2026, month: 11, day: 26), prefill: (long, "Le rêve"))
        XCTAssertEqual(model.draft.title.count, 200)
        XCTAssertEqual(model.draft.details, "Le rêve")
        XCTAssertFalse(model.isDirty, "nothing to discard before the user types")
    }
}

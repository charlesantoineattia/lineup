import HubAPI
import HubCore
import SwiftUI
import XCTest

@testable import Lineup

/// The assistant's card (opened from the chat's title) on the demo's sample data: the chat with
/// its title, the card above it in the detail column, light and dark.
@MainActor
final class AssistantCardSnapshots: XCTestCase {
    func testTheChatAndItsCard() async throws {
        let model = AppModel.preview()
        await model.assistantCard.refresh(offered: AssistantScreen.allCases)
        model.router.reveal(.chat(.thread))
        try snapshotShell(model, named: "assistant-chat-title")
        AssistantCard.open(.settings(.assistantCard), in: model.router.detailColumnContext, router: model.router)
        try snapshotShell(model, named: "assistant-card")
    }
}

/// What the card says under each screen, from the pages the screens load.
@MainActor
final class AssistantCardTests: XCTestCase {
    func testTheDemoHubsLines() async {
        let model = AppModel.preview()
        await model.assistantCard.refresh(offered: AssistantScreen.allCases)
        let digest = model.assistantCard.digest
        XCTAssertEqual(digest.line(.portrait), AssistantCardLine(text: "6 lignes à valider", waits: true))
        XCTAssertEqual(digest.line(.dreams)?.text, "Un rêve cette nuit")
        for screen in AssistantScreen.allCases {
            XCTAssertNotNil(digest.line(screen), "\(screen) has its line")
        }
        XCTAssertTrue(digest.waits)
    }

    func testNothingReadSaysNothingAndWaitsForNothing() {
        let digest = AssistantDigest()
        XCTAssertTrue(AssistantScreen.allCases.allSatisfy { digest.line($0) == nil })
        XCTAssertFalse(digest.waits)
    }

    func testAPageReadOnlyWhileItsFeatureIsServed() async {
        let model = AppModel.preview()
        await model.assistantCard.refresh(offered: [.approvals])
        let digest = model.assistantCard.digest
        XCTAssertNil(digest.line(.portrait))
        XCTAssertNotNil(digest.line(.approvals))
    }

    func testCountsAndNothingNew() {
        var digest = AssistantDigest()
        digest.dreams = DreamsPage(today: LocalDay(year: 2026, month: 11, day: 26), lastNight: nil, nights: [], ideas: false)
        XCTAssertEqual(digest.line(.dreams), AssistantCardLine(text: "Rien de neuf"))
        digest.portrait = PortraitPage(memory: MemoryFacts(facts: [MemoryFact(id: "f", text: "t", since: nil, until: nil)], unavailable: false))
        XCTAssertEqual(digest.line(.portrait), AssistantCardLine(text: "1 fait retenu"))
        XCTAssertFalse(digest.waits)
    }

    /// The card's title and the chat title's label name the assistant, elided as French does.
    func testTheCardIsNamedAfterTheAssistant() {
        XCTAssertEqual(ChatCopy.text("chat.assistant.card \(French.before(.de, "Sam"))"), "Fiche de Sam")
        XCTAssertEqual(ChatCopy.text("chat.assistant.card \(French.before(.de, "Alma"))"), "Fiche d’Alma")
        XCTAssertEqual(Route.settings(.assistantCard).features, [])
        let phone = Router(layout: .tabs)
        phone.reveal(.settings(.assistantCard))
        XCTAssertEqual(phone.tab, .assistant)
    }
}

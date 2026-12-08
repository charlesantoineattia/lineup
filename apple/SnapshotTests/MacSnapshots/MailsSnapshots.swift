import HubAPI
import HubCore
import HubDesign
import SwiftUI
import XCTest

@testable import Lineup

/// Mails on Mac: under its sidebar item in Perso, and the whole screen at once (offers, rules,
/// the 30 days of activity) on the mock's fixtures.
@MainActor
final class MailsSnapshots: XCTestCase {
    override func setUp() async throws {
        if case .fixed(let now) = MockOptions.fixed.clock { HubClock.pin(at: now) }
    }

    override func tearDown() async throws {
        HubClock.reset()
    }

    func testMailsInTheShell() throws {
        try snapshotScreen(.settings(.mailsHome), named: "mails")
    }

    func testTheWholeScreen() throws {
        let view = NavigationStack { MailAutomationsScreen() }
            .lineupEnvironment(.preview())
        try snapshotView(view, named: "mails-whole", size: CGSize(width: 620, height: 1700))
    }

    func testTheRouteIsAPersoPlaceLinkedAndGated() {
        XCTAssertEqual(DeepLink("hub://mails", linkHost: nil), .route(.settings(.mailsHome)))
        XCTAssertEqual(LaunchOptions.from(arguments: ["-HubTab", "mails"]).link, .route(.settings(.mailsHome)))
        XCTAssertEqual(Place.parent(of: .settings(.mailsHome)), .mails)
        XCTAssertEqual(Place.mails.phoneHub, .perso)
        XCTAssertTrue(Place.persoHub.contains(.mails) && Place.persoSidebar.contains(.mails))
        XCTAssertEqual(Route.settings(.mailsHome).features, [.mailAutomations])

        // A hub that lists its features without the Mails screen hides it.
        let capabilities = HubCapabilities(defaults: nil)
        capabilities.update(HubAbout(features: ["guides", "autonomy"]))
        XCTAssertFalse(capabilities.offers(Place.mails))
        capabilities.update(HubAbout(features: ["guides", "autonomy", "mail_automations"]))
        XCTAssertTrue(capabilities.offers(Place.mails))
    }
}

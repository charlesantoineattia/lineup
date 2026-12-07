import Foundation
import HubAPI
import HubCore
import HubStore
import XCTest

@testable import Lineup

/// "Essayer sans hub" (App Review guideline 2.1): the first screen's button runs the app on the
/// fixtures, labelled as a demo, across launches, until Réglages or the banner leaves it.
@MainActor
final class DemoModeTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suite: String!

    override func setUp() {
        super.setUp()
        suite = "lineup.tests.demo.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    /// A session as a fresh install has it: live, unpaired, on the welcome screen.
    private func freshSession() throws -> AppSession {
        let session = AppSession(model: AppModel.launch(arguments: [], defaults: defaults), defaults: defaults)
        try XCTSkipUnless(session.model.pairing == .unpaired, "this Mac's Keychain holds a pairing")
        XCTAssertFalse(session.model.mode.isDemo)
        XCTAssertEqual(session.model.router.cover, .onboarding(.welcome))
        return session
    }

    func testTheDemoRunsOnTheFixturesUntilItIsLeft() async throws {
        let session = try freshSession()
        session.model.enterDemo()

        let demo = session.model
        XCTAssertTrue(DemoMode.isOn(in: defaults))
        XCTAssertTrue(demo.mode.isDemo)
        XCTAssertEqual(demo.pairing, .paired(host: MockServer.host))
        XCTAssertNil(demo.router.cover, "the onboarding closes on the demo")
        await demo.overview.refresh(scope: .all)
        XCTAssertFalse(try XCTUnwrap(demo.overview.state.value).attention.isEmpty, "the fixtures, no server")
        XCTAssertTrue(AppModel.launch(arguments: [], defaults: defaults).mode.isDemo, "the next launch stays in the demo")

        demo.leaveDemo()
        XCTAssertFalse(DemoMode.isOn(in: defaults))
        XCTAssertFalse(session.model.mode.isDemo)
        XCTAssertEqual(session.model.pairing, .unpaired)
        XCTAssertEqual(session.model.router.cover, .onboarding(.welcome), "back to the first screen")
    }

    func testAHubsPairingLinkEndsTheDemo() async throws {
        let session = try freshSession()
        session.model.enterDemo()
        await session.model.open(try XCTUnwrap(URL(string: "hub://pair?host=hub.example.org&code=K7M4P9X2QF")))
        XCTAssertFalse(DemoMode.isOn(in: defaults))
        XCTAssertFalse(session.model.mode.isDemo)
        XCTAssertEqual(session.model.router.cover, .onboarding(.pair(host: "hub.example.org", code: "K7M4P9X2QF")))
    }

    func testScreenshotsOnTheMockAreNotADemo() {
        let model = AppModel.preview()
        model.router.cover = .onboarding(.welcome)
        model.enterDemo()
        XCTAssertFalse(model.mode.isDemo, "-HubMock 1 is not the demo a person chose")
        XCTAssertNil(model.router.cover, "the button only closes the onboarding")
        model.leaveDemo()
        XCTAssertNil(model.router.cover)
    }
}

/// The demo's banner over every list, with its way out.
@MainActor
final class DemoModeSnapshots: XCTestCase {
    func testTheDemoIsLabelled() throws {
        let model = AppModel.preview(MockOptions(clock: .fixed(MockOptions.fixedNow), isDemo: true))
        try snapshotShell(model, named: "shell-demo")
        try snapshotScreen(.settings(.section(.about)), named: "settings-about-demo", model: AppModel.preview(MockOptions(clock: .fixed(MockOptions.fixedNow), isDemo: true)))
    }
}

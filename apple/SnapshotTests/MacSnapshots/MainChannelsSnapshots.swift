import HubAPI
import HubCore
import HubDesignGallery
import SwiftUI
import XCTest

@testable import Lineup

/// Réglages › Assistant › Discussion principale on the demo hub: the app and WhatsApp on,
/// Telegram not set up; then WhatsApp off, the app's switch locked as the last one on.
@MainActor
final class MainChannelsSnapshots: XCTestCase {
    override func setUp() async throws {
        if case .fixed(let now) = MockOptions.fixed.clock { HubClock.pin(at: now) }
    }

    override func tearDown() async throws {
        HubClock.reset()
    }

    func testTheSettingInTheAssistantsSection() throws {
        try snapshot(SettingsRootView(route: .section(.assistant)), named: "settings-main-channels", size: SettingsSnapshots.window)
    }

    func testTheLastOneOnIsLocked() throws {
        let state = MainChannelsSnapshots.demo.turning("whatsapp", on: false)
        let form = Form { MainChannelsList(state: state, assistant: "Sam", turn: { _, _ in }) }.formStyle(.grouped)
        try snapshot(form, named: "settings-main-channels-last-one", size: CGSize(width: 560, height: 360))
    }

    static let demo = MainChannels(channels: [
        MainChannel(id: "lineup", label: "Lineup", configured: true, main: true),
        MainChannel(id: "whatsapp", label: "WhatsApp", configured: true, main: true),
        MainChannel(id: "telegram", label: "Telegram", configured: false, main: false, missing: "Il faut TELEGRAM_BOT_TOKEN sur le serveur."),
    ])

    private func snapshot(_ view: some View, named name: String, size: CGSize) throws {
        let hosted = view.lineupEnvironment(.preview())
        for scheme in [ColorScheme.light, .dark] {
            let data = try MacSnapshot.png(of: hosted, size: size, colorScheme: scheme, settle: 1.6)
            let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.png")
            attachment.name = "\(name)-mac-\(scheme == .dark ? "dark" : "light").png"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }
}

@MainActor
final class MainChannelsTests: XCTestCase {
    func testTheDemoHubOffersTheChoice() async throws {
        let model = AppModel.preview()
        let loaded = await MainChannelsSection.load(model: model)
        let state = try XCTUnwrap(loaded)
        XCTAssertTrue(state.hasChoice)
        XCTAssertEqual(state.main, ["lineup", "whatsapp"])
    }

    func testAHubThatListsItsFeaturesWithoutItIsNotAsked() async {
        let model = AppModel.preview()
        model.capabilities.update(HubAbout(assistantName: "Sam", features: ["chat", "portrait"]))
        let state = await MainChannelsSection.load(model: model)
        XCTAssertNil(state)
        XCTAssertTrue(SettingsRoute.Section.groups(offered: model.capabilities).joined().contains(.assistant))
    }

    func testAnOlderHubAnswering404HidesIt() async {
        let model = AppModel.preview(MockOptions(clock: MockOptions.fixed.clock, failures: [MockFailure("GET /main-channels", .notFound)]))
        let state = await MainChannelsSection.load(model: model)
        // Nothing to show. On a paired hub, FeatureWatchingClient also records the feature as not
        // served (HubKit's MainChannelsTests).
        XCTAssertNil(state)
    }

    func testRefusalsAreSaidInFrench() {
        XCTAssertEqual(
            MainChannelsSection.message(for: .invalid(field: "main", detail: "Keep at least one main channel.")),
            "Le hub a refusé ce choix\u{202F}: il faut au moins une discussion, parmi celles configurées.")
        XCTAssertEqual(
            MainChannelsSection.message(for: .notFound), "Ce hub ne permet pas encore de choisir la discussion principale.")
    }

    func testTheFooterNamesTheAssistant() {
        XCTAssertEqual(
            SettingsCopy.string("settings.main_channels.footer \("Sam")"),
            "Sam t’écrit et te pose ses questions ici. La première réponse compte.")
    }
}

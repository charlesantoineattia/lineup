import XCTest

/// Réglages › Assistant › Discussion principale on the demo hub: the app and WhatsApp are main,
/// Telegram is not set up. Turning WhatsApp off leaves the app's switch locked as the last one
/// on, with its reason read out; turning it on again frees it.
final class MainChannelsTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-HubMock", "1", "-HubMockClock", "fixed", "-HubSheet", "settings", "-SettingsOpen", "assistant",
            "-AppleLanguages", "(fr)", "-AppleLocale", "fr_FR",
        ]
        app.launch()
        return app
    }

    private func snapshot(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// A tap on the switch itself, at the row's trailing end.
    private func flip(_ toggle: XCUIElement) {
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
    }

    func testTheLastMainChatCannotBeTurnedOff() {
        let app = launch()
        let lineup = app.switches["main-channel.lineup"].firstMatch
        let whatsapp = app.switches["main-channel.whatsapp"].firstMatch
        XCTAssertTrue(lineup.waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertTrue(app.staticTexts["Discussion principale"].exists || app.otherElements["Discussion principale"].exists)
        XCTAssertEqual(lineup.value as? String, "1")
        XCTAssertEqual(whatsapp.value as? String, "1")
        XCTAssertTrue(lineup.isEnabled)
        // Telegram is listed, not as a switch: it is not set up.
        XCTAssertFalse(app.switches["main-channel.telegram"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["main-channel.telegram"].exists)
        snapshot("main-channels-iphone-light")

        flip(whatsapp)
        let locked = NSPredicate(format: "value == '0'")
        expectation(for: locked, evaluatedWith: whatsapp)
        waitForExpectations(timeout: 10)
        XCTAssertFalse(lineup.isEnabled, "the last main chat can still be turned off")
        XCTAssertTrue(app.staticTexts["Il en faut au moins une."].exists)
        snapshot("main-channels-iphone-last-one-light")

        flip(whatsapp)
        expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: lineup)
        waitForExpectations(timeout: 10)
    }
}

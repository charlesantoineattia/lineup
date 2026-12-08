import XCTest

/// Réglages › Fonctionnalités on the demo hub: what is left to connect on top, then the setup's
/// groups, each feature with its own line and one state. A screen of the app is a switch, push
/// opens the notification settings, an account still missing says what and where.
final class FeaturesTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-HubMock", "1", "-HubMockClock", "fixed", "-HubSheet", "settings", "-SettingsOpen", "features",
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

    /// Swipes up until `element` is on screen: the list only builds the rows it shows.
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<12 where !(element.exists && element.isHittable) {
            app.swipeUp()
        }
        XCTAssertTrue(element.exists, app.debugDescription)
    }

    private func row(_ name: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["feature.\(name)"].firstMatch
    }

    func testTheFeaturesReadAtAGlance() {
        let app = launch()
        XCTAssertTrue(app.staticTexts["3 choses à connecter"].waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertTrue(app.staticTexts["Mails, nouveaux mails et relances"].exists)
        XCTAssertFalse(app.staticTexts["À mettre en place sur le serveur"].exists)
        snapshot("features-iphone-light")

        // Push is set on this phone.
        reveal(row("push", in: app), in: app)
        XCTAssertTrue(app.staticTexts["Sur ce téléphone"].exists)
        snapshot("features-iphone-talk-light")

        // An account still missing says what and where, with its guide.
        reveal(row("car", in: app), in: app)
        XCTAssertTrue(app.staticTexts["À connecter"].exists)
        snapshot("features-iphone-home-light")

        // A screen of the app is a switch, with its own line.
        let reminders = app.switches["Rappels"].firstMatch
        reveal(reminders, in: app)
        XCTAssertEqual(reminders.value as? String, "1")
        XCTAssertTrue(app.staticTexts["Tes rappels, ajoutés, reportés et terminés depuis l'app."].exists)
        snapshot("features-iphone-work-light")
    }

    func testPushOpensTheNotificationSettings() {
        let app = launch()
        XCTAssertTrue(app.staticTexts["3 choses à connecter"].waitForExistence(timeout: 15), app.debugDescription)
        let push = row("push", in: app)
        reveal(push, in: app)
        push.tap()
        XCTAssertTrue(app.navigationBars["Notifications"].waitForExistence(timeout: 10), app.debugDescription)
    }
}

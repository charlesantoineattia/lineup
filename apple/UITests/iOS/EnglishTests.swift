import XCTest

/// The app in English (ARCHITECTURE §11): with English as the device's language, the tabs,
/// the hubs and Settings read in English, and nothing falls back to a French word.
final class EnglishTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(tab: String, language: String = "en", locale: String = "en_US") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-HubMock", "1", "-HubMockClock", "fixed", "-HubTab", tab,
            "-AppleLanguages", "(\(language))", "-AppleLocale", locale,
        ]
        app.launch()
        return app
    }

    func testTheTabsReadInEnglish() {
        let app = launch(tab: "today")
        let bar = app.tabBars.firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 10))
        for name in ["Today", "Assistant", "Pro", "Perso", "Search"] {
            XCTAssertTrue(bar.buttons[name].exists, "no tab \(name): \(bar.debugDescription)")
        }
        XCTAssertFalse(bar.buttons["Aujourd’hui"].exists)
        XCTAssertTrue(app.staticTexts["13 things are waiting for you."].waitForExistence(timeout: 10))
    }

    func testThePersoHubReadsInEnglish() {
        let app = launch(tab: "perso")
        XCTAssertTrue(app.buttons["Recipes"].firstMatch.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(app.buttons["Sport"].firstMatch.exists)
        XCTAssertFalse(app.buttons["Recettes"].firstMatch.exists)
    }

    /// A language the app does not speak falls back to English, not to French.
    func testAnotherLanguageFallsBackToEnglish() {
        let app = launch(tab: "today", language: "de", locale: "de_DE")
        let bar = app.tabBars.firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 10))
        XCTAssertTrue(bar.buttons["Today"].exists, bar.debugDescription)
    }
}

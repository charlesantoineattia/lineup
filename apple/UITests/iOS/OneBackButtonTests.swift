import XCTest

/// Every screen a tab pushes shows one navigation bar with one Back button, the tabs the
/// system moved under "Autre" included (DESIGN §3.1): there, the "Autre" list's own bar must
/// not stack above the tab's, and the way back to that list stays at the tab's root.
final class OneBackButtonTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(tab: String, extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        // In French whatever the simulator's language, so the system's own "Autre" is named so.
        app.launchArguments = [
            "-HubMock", "1", "-HubMockClock", "fixed", "-HubTab", tab,
            "-AppleLanguages", "(fr)", "-AppleLocale", "fr_FR",
        ] + extra
        app.launch()
        return app
    }

    private func backButtons(_ app: XCUIApplication) -> XCUIElementQuery {
        app.navigationBars.buttons.matching(identifier: "BackButton")
    }

    private func checkOneBar(_ app: XCUIApplication, _ screen: String, file: StaticString = #filePath, line: UInt = #line) {
        let bars = app.navigationBars.debugDescription
        XCTAssertEqual(app.navigationBars.count, 1, "\(screen): \(bars)", file: file, line: line)
        XCTAssertEqual(backButtons(app).count, 1, "\(screen): \(bars)", file: file, line: line)
    }

    /// The assistant's screens, by the identifier of their row on its card.
    private static let cardRows = ["Portrait": "portrait", "Rêves": "dreams", "Relances": "followUps", "Sentinelle": "sentinel", "Autorisations": "approvals"]

    /// Opens `row` from where the app is, checks the pushed screen titled `title`. With the chat,
    /// the assistant's tab opens on the conversation and its screens sit on its card, which the
    /// chat's title opens.
    private func open(_ app: XCUIApplication, row: String, title: String? = nil, file: StaticString = #filePath, line: UInt = #line) {
        var cell = app.buttons[row].firstMatch
        if let id = Self.cardRows[row] {
            cell = app.buttons["AssistantCard.\(id)"].firstMatch
            let card = app.buttons["AssistantCardTitle"].firstMatch
            if !cell.exists, card.waitForExistence(timeout: 5) { card.tap() }
        }
        XCTAssertTrue(cell.waitForExistence(timeout: 10), "no row \(row)", file: file, line: line)
        cell.tap()
        XCTAssertTrue(app.navigationBars[title ?? row].waitForExistence(timeout: 10), "\(row) did not open", file: file, line: line)
        checkOneBar(app, row, file: file, line: line)
    }

    private func back(_ app: XCUIApplication, from title: String, file: StaticString = #filePath, line: UInt = #line) {
        backButtons(app).firstMatch.tap()
        XCTAssertTrue(app.navigationBars[title].waitForNonExistence(timeout: 10), "\(title) did not close", file: file, line: line)
    }

    func testEveryAssistantScreenShowsOneBackButton() {
        let app = launch(tab: "assistant")
        for row in ["Portrait", "Rêves", "Relances", "Sentinelle", "Autorisations"] {
            open(app, row: row)
            back(app, from: row)
            checkOneBar(app, "the card after \(row)")
        }
        // Back from the card leads to the chat; at the tab's root, the one Back leads to the
        // "Autre" list, which has its bar again.
        back(app, from: "Fiche d’Assistant")
        checkOneBar(app, "Assistant")
        backButtons(app).firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Autre"].waitForExistence(timeout: 10), app.navigationBars.debugDescription)
    }

    /// Portrait's long lists open from their "Tout voir" row, one Back leading to Portrait again.
    func testPortraitsListsOpenWithOneBackButton() {
        let app = launch(tab: "assistant")
        open(app, row: "Portrait")
        for (row, title) in [("Tout voir (8)", "Retenu sur toi"), ("Tout voir (7)", "Vérifié les jours d’avant")] {
            let link = app.buttons[row].firstMatch
            for _ in 0..<8 where !(link.exists && link.isHittable) { app.swipeUp() }
            keep(app.screenshot(), named: "Portrait \(row)")
            open(app, row: row, title: title)
            keep(app.screenshot(), named: title)
            back(app, from: title)
            XCTAssertTrue(app.navigationBars["Portrait"].waitForExistence(timeout: 10), app.navigationBars.debugDescription)
        }
    }

    private func keep(_ screenshot: XCUIScreenshot, named name: String) {
        let shot = XCTAttachment(screenshot: screenshot)
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// « Mes positions » asks for the device owner as it opens; the system's passcode sheet
    /// would take the Back tap, so the demo refuses at once and the screen shows its lock.
    func testAScreenPushedByALinkInPlacesShowsOneBackButton() {
        let app = launch(tab: "places", extra: ["-PositionsAuth", "refuse"])
        open(app, row: "Mes positions")
        XCTAssertTrue(app.staticTexts["Identification refusée. Réessaie."].waitForExistence(timeout: 10), app.debugDescription)
        back(app, from: "Mes positions")
        checkOneBar(app, "Lieux")
    }

    func testAPushedScreenKeepsOneBarAcrossTabs() {
        let app = launch(tab: "assistant")
        open(app, row: "Relances")
        app.tabBars.buttons["Aujourd’hui"].firstMatch.tap()
        // Back on "Autre", the system shows its list again: one bar, the list's.
        app.tabBars.buttons["Autre"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Autre"].waitForExistence(timeout: 10), app.navigationBars.debugDescription)
        XCTAssertEqual(app.navigationBars.count, 1, app.navigationBars.debugDescription)
        // The tab chosen again from the list: one bar.
        app.cells.staticTexts["Assistant"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Autre"].waitForNonExistence(timeout: 10), app.navigationBars.debugDescription)
        XCTAssertEqual(app.navigationBars.count, 1, app.navigationBars.debugDescription)
        XCTAssertEqual(backButtons(app).count, 1, app.navigationBars.debugDescription)
    }
}

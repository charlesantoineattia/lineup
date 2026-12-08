import XCTest

/// « Nouveautés » on the iPhone (DESIGN §5): « Marquer comme lu » on a row's leading swipe, and
/// « Tout marquer lu » in the section's header, which takes the rows away behind its undo toast.
final class TodayNewsTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-HubMock", "1", "-HubMockClock", "fixed", "-TodayScroll", "news",
            "-AppleLanguages", "(fr)", "-AppleLocale", "fr_FR",
        ]
        app.launch()
        return app
    }

    private func element(_ app: XCUIApplication, saying text: String) -> XCUIElement {
        let label = NSPredicate(format: "label CONTAINS %@", text)
        return app.descendants(matching: .any).matching(label).firstMatch
    }

    /// The merged PR of the fixtures' « Nouveautés ».
    private func mergedPR(_ app: XCUIApplication) -> XCUIElement {
        element(app, saying: "typo on the welcome screen")
    }

    private func attachScreenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testAMergedPROffersMarquerCommeLuOnItsLeadingSwipe() {
        let app = launch()
        let row = mergedPR(app)
        XCTAssertTrue(row.waitForExistence(timeout: 15), "no merged PR in Nouveautés")
        // Halfway, not a full swipe: the full one would read it at once.
        let start = row.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 150, dy: 0)))
        XCTAssertTrue(app.buttons["Marquer comme lu"].waitForExistence(timeout: 5))
        attachScreenshot("today-news-swipe-iphone")
    }

    func testToutMarquerLuTakesTheRowsAwayBehindItsToast() {
        let app = launch()
        XCTAssertTrue(mergedPR(app).waitForExistence(timeout: 15))
        let readAll = app.buttons["Tout marquer lu"]
        XCTAssertTrue(readAll.waitForExistence(timeout: 5), "the header offers it")
        attachScreenshot("today-news-header-iphone")
        readAll.tap()
        XCTAssertTrue(element(app, saying: "Nouveautés marquées comme lues").waitForExistence(timeout: 5))
        XCTAssertTrue(mergedPR(app).waitForNonExistence(timeout: 5), "the rows left at once")
        XCTAssertFalse(app.buttons["Tout marquer lu"].exists, "only the handoff's run is left")
        attachScreenshot("today-news-read-all-iphone")
        // Nothing is sent from a test: the toast's « Annuler » brings the rows back.
        app.buttons["Annuler"].firstMatch.tap()
        XCTAssertTrue(mergedPR(app).waitForExistence(timeout: 5))
    }
}

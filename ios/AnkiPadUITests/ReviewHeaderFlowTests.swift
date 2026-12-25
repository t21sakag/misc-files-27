import XCTest

final class ReviewHeaderFlowTests: StudyFlowTestSupport {
    func testReviewTitleAndEstimatePersistAndCanBeHidden() {
        let app = makeApplication()
        app.launch()
        let deck = app.buttons["deck-1"]
        XCTAssertTrue(deck.waitForExistence(timeout: 30))
        func settings() {
            tapTestControl(app.buttons.matching(identifier: "collection-menu"), in: app); tapTestMenuAction(titles: ["設定"], in: app)
            XCTAssertTrue(app.buttons["settings-save"].waitForExistence(timeout: 20))
        }
        func toggle(_ identifier: String, on: Bool) {
            let outer = app.switches.matching(identifier: identifier)
            revealSettingsControl(outer.firstMatch, in: app)
            XCTAssertTrue(setTestSwitch(outer, enabled: on, in: app))
        }
        func saveAndRelaunch() {
            app.buttons["settings-save"].tap()
            XCTAssertTrue(app.navigationBars["設定"].waitForNonExistence(timeout: 30))
            app.terminate(); app.launchArguments = []; app.launch()
            XCTAssertTrue(deck.waitForExistence(timeout: 30)); tapTestControl(app.buttons.matching(identifier: "deck-1"), in: app)
            XCTAssertTrue(app.buttons["reveal"].waitForExistence(timeout: 30))
        }
        tapTestControl(app.buttons.matching(identifier: "deck-1"), in: app)
        XCTAssertTrue(app.buttons["reveal"].waitForExistence(timeout: 30))
        XCTAssertFalse(app.staticTexts["review-eta"].exists, "ETA defaults to off")
        XCTAssertFalse(app.navigationBars.staticTexts["既定"].exists, "Deck title defaults to off")
        tapTestControl(app.navigationBars.buttons.matching(NSPredicate(format: "label == %@", "デッキ")), in: app)
        settings(); toggle("show-deck-title", on: true); toggle("show-review-eta", on: true)
        saveAndRelaunch()
        XCTAssertTrue(app.navigationBars.staticTexts["既定"].exists, app.debugDescription)
        let eta = app.staticTexts["review-eta"]
        XCTAssertTrue(eta.waitForExistence(timeout: 20))
        let calculated = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label MATCHES %@", "残り約[0-9]+分"), object: eta)
        XCTAssertEqual(XCTWaiter.wait(for: [calculated], timeout: 20), .completed, app.debugDescription)
        app.buttons["reveal"].tap()
        XCTAssertTrue(app.buttons["answer-2"].waitForExistence(timeout: 20))
        XCTAssertTrue(eta.exists, "Estimate remains visible on the answer side")
        tapTestControl(app.navigationBars.buttons.matching(NSPredicate(format: "label == %@", "デッキ")), in: app)
        settings(); toggle("show-deck-title", on: false); toggle("show-review-eta", on: false)
        saveAndRelaunch()
        XCTAssertFalse(app.staticTexts["review-eta"].exists)
        XCTAssertFalse(app.navigationBars.staticTexts["既定"].exists)
        XCTAssertEqual(app.alerts.count, 0)
    }
}

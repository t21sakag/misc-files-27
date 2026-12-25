import XCTest

final class AnswerLayoutFlowTests: StudyFlowTestSupport {
    func testAnswerLayoutPersistsWithTopLargeButtonsAndHiddenMode() {
        let app = makeApplication()
        app.launch()
        let deck = app.buttons["deck-1"]
        XCTAssertTrue(deck.waitForExistence(timeout: 30)); tapTestControl(app.buttons.matching(identifier: "deck-1"), in: app)
        let reveal = app.buttons["reveal"]
        XCTAssertTrue(reveal.waitForExistence(timeout: 30))
        let originalHeight = reveal.frame.height
        tapTestControl(app.navigationBars.buttons.matching(NSPredicate(format: "label == %@", "デッキ")), in: app)
        func settings() {
            tapTestControl(app.buttons.matching(identifier: "collection-menu"), in: app); tapTestMenuAction(titles: ["設定"], in: app)
            let position = app.buttons["answer-position"]
            revealSettingsControl(position, in: app)
        }
        settings()
        app.buttons["answer-position"].tap(); app.buttons["上"].firstMatch.tap()
        let outer = app.switches.matching(identifier: "answer-large")
        XCTAssertTrue(outer.firstMatch.waitForExistence(timeout: 20))
        revealSettingsControl(outer.firstMatch, in: app)
        XCTAssertTrue(setTestSwitch(outer, enabled: true, in: app))
        let form = app.scrollViews["settings-form"]
        let size = app.sliders["answer-size"]
        for _ in 0..<12 {
            let targetY = size.exists ? size.frame.midY : CGFloat.greatestFiniteMagnitude
            let upper = form.frame.minY + 160, lower = form.frame.maxY - 100
            if size.exists && targetY >= upper && targetY <= lower { break }
            let upward = !size.exists || targetY > lower
            form.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: upward ? 0.65 : 0.35))
                .press(forDuration: 0.1, thenDragTo: form.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: upward ? 0.45 : 0.55)), withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        waitUntilHittable(size)
        let value = Double(size.value as? String ?? "100") ?? 100
        let thumb = 0.03 + 0.94 * (value - 10) / 190
        size.coordinate(withNormalizedOffset: CGVector(dx: thumb, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: size.coordinate(withNormalizedOffset: CGVector(dx: 0.99, dy: 0.5)), withVelocity: .slow, thenHoldForDuration: 0.2)
        let chosenSize = Int(Double(size.value as? String ?? "0") ?? 0)
        XCTAssertGreaterThan(chosenSize, 100, "A real thumb drag must enlarge the configured buttons")
        XCTAssertTrue(app.staticTexts["ボタンの大きさ: \(chosenSize)%"].exists, app.debugDescription)
        app.buttons["settings-save"].tap()
        XCTAssertTrue(app.navigationBars["設定"].waitForNonExistence(timeout: 30), app.debugDescription)
        app.terminate(); app.launchArguments = []; app.launch()
        XCTAssertTrue(deck.waitForExistence(timeout: 30)); tapTestControl(app.buttons.matching(identifier: "deck-1"), in: app)
        XCTAssertTrue(reveal.waitForExistence(timeout: 30))
        XCTAssertGreaterThan(reveal.frame.height, originalHeight)
        let web = app.webViews.firstMatch
        XCTAssertTrue(web.waitForExistence(timeout: 30))
        XCTAssertLessThanOrEqual(reveal.frame.maxY, web.frame.minY + 2)
        reveal.tap()
        let again = app.buttons["answer-0"], hard = app.buttons["answer-1"]
        let good = app.buttons["answer-2"], easy = app.buttons["answer-3"]
        XCTAssertTrue(good.waitForExistence(timeout: 20))
        XCTAssertLessThan(hard.frame.midY, again.frame.midY)
        XCTAssertLessThan(easy.frame.midY, good.frame.midY)
        XCTAssertLessThan(hard.frame.midX, easy.frame.midX)
        XCTAssertLessThan(again.frame.midX, good.frame.midX)
        XCTAssertLessThanOrEqual(good.frame.maxY, web.frame.minY + 2)
        tapTestControl(app.navigationBars.buttons.matching(NSPredicate(format: "label == %@", "デッキ")), in: app)
        settings()
        app.buttons["answer-position"].tap(); app.buttons["表示しない"].firstMatch.tap()
        app.buttons["settings-save"].tap()
        XCTAssertTrue(app.navigationBars["設定"].waitForNonExistence(timeout: 30), app.debugDescription)
        app.terminate(); app.launchArguments = []; app.launch()
        XCTAssertTrue(deck.waitForExistence(timeout: 30)); tapTestControl(app.buttons.matching(identifier: "deck-1"), in: app)
        XCTAssertTrue(app.webViews.staticTexts["AnkiDroid API metadata verified"].waitForExistence(timeout: 30))
        XCTAssertFalse(reveal.exists)
        XCTAssertFalse(good.exists)
        XCTAssertTrue(app.buttons["reviewer-menu"].exists)
        XCTAssertEqual(app.alerts.count, 0)
    }
}

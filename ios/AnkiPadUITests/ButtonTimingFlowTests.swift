import XCTest

final class ButtonTimingFlowTests: StudyFlowTestSupport {
    func testRevealHoldPersistsCancelsOutsideAndAcceptsSustainedPress() {
        let app = makeApplication()
        app.launchArguments = []
        app.launch()
        XCTAssertTrue(app.buttons["add-note"].waitForExistence(timeout: 30)); tapTestControl(app.buttons.matching(identifier: "add-note"), in: app)
        let front = app.textViews["note-field-0"]
        XCTAssertTrue(front.waitForExistence(timeout: 20)); front.tap(); front.typeText("Button hold timing verification")
        app.buttons["note-save"].tap()
        XCTAssertTrue(app.staticTexts["note-added"].waitForExistence(timeout: 30)); app.buttons["note-close"].tap()
        let deck = app.buttons["deck-1"], reveal = app.buttons["reveal"], good = app.buttons["answer-2"]
        XCTAssertTrue(deck.waitForExistence(timeout: 30)); tapTestControl(app.buttons.matching(identifier: "deck-1"), in: app)
        XCTAssertTrue(reveal.waitForExistence(timeout: 30)); reveal.tap()
        XCTAssertTrue(good.waitForExistence(timeout: 20), "Default remains a normal tap")
        tapTestControl(app.navigationBars.buttons.matching(NSPredicate(format: "label == %@", "デッキ")), in: app)
        func settings() {
            tapTestControl(app.buttons.matching(identifier: "collection-menu"), in: app); tapTestMenuAction(titles: ["設定"], in: app)
        }
        func enter(_ id: String, _ value: String) {
            let field = app.textFields[id]
            revealSettingsControl(field, in: app)
            let previous = field.value as? String ?? ""
            func focusEnd() {
                let frame = field.frame, origin = app.frame.origin
                app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
                    .withOffset(CGVector(dx: frame.maxX - 2 - origin.x, dy: frame.midY - origin.y)).tap()
            }
            // Focusing moves the sheet above the keyboard. Re-read the frame
            // before positioning the caret after the right-aligned number.
            focusEnd()
            focusEnd()
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: previous.count) + value)
            XCTAssertEqual(field.value as? String, value)
        }
        settings()
        enter("answer-hold-time", "2001")
        app.buttons["settings-save"].tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 20))
        app.alerts.buttons["閉じる"].tap()
        enter("answer-hold-time", "650")
        enter("review-button-interval", "330")
        app.buttons["settings-save"].tap()
        XCTAssertTrue(app.navigationBars["設定"].waitForNonExistence(timeout: 30))
        app.terminate(); app.launch()
        XCTAssertTrue(deck.waitForExistence(timeout: 30)); tapTestControl(app.buttons.matching(identifier: "deck-1"), in: app)
        XCTAssertTrue(reveal.waitForExistence(timeout: 30)); reveal.tap()
        XCTAssertFalse(good.exists); XCTAssertTrue(reveal.exists)
        reveal.press(forDuration: 0.2)
        XCTAssertFalse(good.exists); XCTAssertTrue(reveal.exists)
        reveal.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)), withVelocity: .fast, thenHoldForDuration: 0.8)
        XCTAssertFalse(good.exists, "Leaving the button must cancel the pending hold")
        reveal.press(forDuration: 0.9)
        XCTAssertTrue(good.waitForExistence(timeout: 20), app.debugDescription)
        tapTestControl(app.navigationBars.buttons.matching(NSPredicate(format: "label == %@", "デッキ")), in: app); settings()
        let hold = app.textFields["answer-hold-time"], interval = app.textFields["review-button-interval"]
        revealSettingsControl(hold, in: app); XCTAssertEqual(hold.value as? String, "650")
        revealSettingsControl(interval, in: app); XCTAssertEqual(interval.value as? String, "330")
        app.navigationBars["設定"].buttons["キャンセル"].tap()
        XCTAssertEqual(app.alerts.count, 0)
    }
}

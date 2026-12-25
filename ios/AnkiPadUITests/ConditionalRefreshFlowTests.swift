import XCTest

final class ConditionalRefreshFlowTests: StudyFlowTestSupport {
    func testScopedReminderRecomputesAfterActualReview() {
        let app = makeApplication()
        app.launchArguments += ["--uitest-reminders"]
        app.launch()
        XCTAssertTrue(app.buttons["collection-menu"].waitForExistence(timeout: 30))
        tapTestControl(app.buttons.matching(identifier: "collection-menu"), in: app); tapTestMenuAction(titles: ["デッキを作成"], in: app)
        let dialog = app.alerts["デッキを作成"]
        XCTAssertTrue(dialog.waitForExistence(timeout: 20))
        dialog.textFields.firstMatch.tap(); dialog.textFields.firstMatch.typeText("Empty reminder scope")
        dialog.buttons["保存"].tap()
        XCTAssertTrue(dialog.waitForNonExistence(timeout: 30))
        let counter = app.staticTexts["reminder-refresh-completions"]
        var beforeSettings = "0"
        func open() {
            // Leaving review keeps the model busy until its backup check ends,
            // and the counter advances only after that. Read it once idle.
            guard waitForTestControl(app.buttons.matching(identifier: "collection-menu"), in: app) != nil else { return }
            XCTAssertTrue(counter.exists)
            beforeSettings = counter.value as? String ?? "0"
            tapTestControl(app.buttons.matching(identifier: "collection-menu"), in: app); tapTestMenuAction(titles: ["設定"], in: app)
            let link = app.buttons["reminder-open"]
            revealSettingsControl(link, in: app); link.tap()
            openTestReminderForm(in: app)
        }
        func reveal(_ item: XCUIElement) {
            revealFormControl(item, in: app.collectionViews["reminder-form"], bottomInset: 8, maximumAttempts: 20)
        }
        func save() {
            let button = app.buttons["reminder-save"]
            reveal(button); button.tap()
            completeTestReminderSave(in: app)
            app.buttons["settings-save"].tap()
            XCTAssertTrue(app.navigationBars["設定"].waitForNonExistence(timeout: 30))
        }
        func records() -> [[String: Any]] {
            let state = app.staticTexts["reminder-native-schedule"]
            reveal(state)
            let data = (state.value as? String ?? "").data(using: .utf8)!
            let result = try! JSONSerialization.jsonObject(with: data) as! [String: Any]
            let records = result["pending"] as! [[String: Any]]
            XCTAssertEqual(Set(records.compactMap { $0["id"] as? String }), Set(result["savedIDs"] as! [String]))
            return records
        }
        func chooseDeck(_ title: String) {
            let picker = app.buttons["reminder-deck"]
            reveal(picker); picker.tap()
            tapTestControl(app.collectionViews["deck-picker-list"].buttons.matching(NSPredicate(format: "label == %@", title)), in: app)
            requireTestCondition("Deck picker closed", in: app) { !app.collectionViews["deck-picker-list"].exists }
        }
        func refreshed(after value: String) {
            let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value != %@", value), object: counter)
            XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 30), .completed, app.debugDescription)
        }
        func closeAfterReading() {
            tapTestControl(app.navigationBars["リマインダーを編集"].buttons.matching(NSPredicate(format: "label == %@", "学習リマインダー")), in: app)
            tapTestControl(app.navigationBars["学習リマインダー"].buttons.matching(NSPredicate(format: "label == %@", "設定")), in: app)
            tapTestControl(app.navigationBars["設定"].buttons.matching(NSPredicate(format: "label == %@", "キャンセル")), in: app)
            refreshed(after: beforeSettings)
        }
        open()
        let outer = app.switches.matching(identifier: "reminder-enabled")
        _ = waitForTestControl(outer, in: app, form: app.collectionViews["reminder-form"], purpose: .observation)
        XCTAssertTrue(setTestSwitch(outer, enabled: true, in: app))
        chooseDeck("Empty reminder scope")
        save()
        open(); XCTAssertTrue(records().isEmpty, "Cards in other decks must not satisfy this empty scope")
        chooseDeck("すべてのデッキ")
        let noReviews = app.switches.matching(identifier: "reminder-no-reviews")
        reveal(noReviews.element)
        XCTAssertTrue(setTestSwitch(noReviews, enabled: true, in: app))
        save()
        open()
        let initial = records()
        XCTAssertFalse(initial.isEmpty)
        let initialIDs = Set(initial.compactMap { $0["id"] as? String })
        closeAfterReading()
        let beforeSelect = counter.value as? String ?? "0"
        tapTestControl(app.buttons.matching(identifier: "deck-1"), in: app); refreshed(after: beforeSelect)
        let revealButton = app.buttons["reveal"]
        XCTAssertTrue(revealButton.waitForExistence(timeout: 30))
        let beforeReveal = counter.value as? String ?? "0"
        revealButton.tap(); refreshed(after: beforeReveal)
        let good = app.buttons["answer-2"]
        XCTAssertTrue(good.waitForExistence(timeout: 20))
        let beforeAnswer = counter.value as? String ?? "0"
        good.tap(); refreshed(after: beforeAnswer)
        tapTestControl(app.navigationBars.buttons.matching(NSPredicate(format: "label == %@", "デッキ")), in: app)
        open()
        let updated = records()
        XCTAssertFalse(updated.isEmpty, "Future days should retain conditional requests after reviewing today")
        XCTAssertTrue(Set(updated.compactMap { $0["id"] as? String }).isDisjoint(with: initialIDs))
        XCTAssertEqual(updated.filter { $0["repeats"] as? Bool == true }.count, 1)
        XCTAssertEqual(app.alerts.count, 0)
    }
}

import XCTest

final class BrowserRepositionFlowTests: TypographyTestSupport {
    /// The due column of a new card holds its position in the new-card queue.
    private func position(_ front: String, in app: XCUIApplication) -> Int? {
        let title = app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label == %@", "browser-front-", front))
        guard title.count == 1 else { return nil }
        let id = title.element.identifier.dropFirst("browser-front-".count)
        let due = app.staticTexts.matching(identifier: "browser-metadata-\(id)-cardDue")
        guard due.count == 1 else { return nil }
        return Int(due.element.label.filter(\.isNumber))
    }

    func testNewCardsAreRepositionedInSelectionOrder() throws {
        let app = application()
        let first = "Queue first", second = "Queue second"
        try addNote(front: first, in: app)
        try addNote(front: second, in: app)
        openBrowser(app)
        requireTestCondition("New cards start in the order they were added", in: app) {
            self.position(first, in: app) == 1 && self.position(second, in: app) == 2
        }
        tapTestControl(app.buttons.matching(identifier: "browser-edit-mode"), in: app)
        func select(_ front: String, count: Int) {
            tapTestControl(app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label == %@", "browser-front-", front)), in: app)
            requireTestCondition("\(count) cards selected", in: app) {
                let results = app.staticTexts.matching(identifier: "browser-results")
                return results.count == 1 && results.element.label.contains("\(count)件選択中")
            }
        }
        select(second, count: 1)
        select(first, count: 2)
        tapTestControl(app.buttons.matching(identifier: "browser-actions-menu"), in: app)
        tapTestMenuAction(titles: ["新規カードの順番を変更"], in: app)
        let range = try XCTUnwrap(waitForTestControl(app.staticTexts.matching(identifier: "reposition-range"), in: app, purpose: .observation))
        XCTAssertEqual(range.label, "新規カードの先頭の位置: 1、末尾の位置: 2")
        XCTAssertEqual(app.textFields["reposition-start"].value as? String, "0")
        // Random order would hide a wrong selection order.
        XCTAssertEqual(readTestSwitchValue(app.switches.matching(identifier: "reposition-random"), in: app), "0")
        capture("Reposition choices for two selected cards", in: app)
        let apply = app.buttons.matching(identifier: "reposition-apply")
        tapTestControl(apply, in: app)
        requireTestCondition("Repositioning closes its sheet", in: app) { apply.count == 0 }
        requireTestCondition("Cards are numbered in the order they were selected", in: app) {
            self.position(second, in: app) == 0 && self.position(first, in: app) == 1
        }
        XCTAssertEqual(app.alerts.count, 0)
    }
}

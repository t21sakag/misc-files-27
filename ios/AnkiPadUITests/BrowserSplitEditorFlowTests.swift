import XCTest

final class BrowserSplitEditorFlowTests: TypographyTestSupport {
    private func enableSplitEditor(in app: XCUIApplication) {
        tapTestControl(app.buttons.matching(identifier: "collection-menu"), in: app)
        tapTestMenuAction(titles: ["設定"], in: app)
        let toggle = app.switches.matching(identifier: "dev-browser-split")
        revealSettingsControl(toggle.element, in: app)
        XCTAssertEqual(readTestSwitchValue(toggle, in: app), "0", "The side-by-side editor is opt-in")
        guard setTestSwitch(toggle, enabled: true, in: app) else { return }
        tapTestControl(app.buttons.matching(identifier: "settings-save"), in: app)
        requireTestCondition("Settings close after enabling the split editor", in: app) { !app.navigationBars["設定"].exists }
    }

    func testUnsavedSplitEditorChangeAsksBeforeOpeningAnotherNote() throws {
        let app = application()
        let first = "Split first note", second = "Split second note"
        try addNote(front: first, in: app)
        try addNote(front: second, in: app)
        enableSplitEditor(in: app)
        openBrowser(app)
        func open(_ front: String) {
            tapTestControl(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label BEGINSWITH %@",
                                                            "browser-card-", front)), in: app,
                           form: app.collectionViews["browser-card-list"])
        }
        let form = app.collectionViews["note-form"]
        let fields = app.textViews.matching(identifier: "note-field-0")
        func expectField(_ text: String) {
            // The lazy form starts above its first field for every opened note.
            guard waitForTestControl(fields, in: app, form: form, purpose: .observation) != nil else { return }
            requireTestCondition("Side editor shows " + text, in: app) {
                fields.count == 1 && fields.element.value as? String == text
            }
        }
        let prompt = app.alerts.matching(identifier: "変更を破棄しますか？")
        open(first); expectField(first)
        // An unchanged note is replaced without a question.
        open(second); expectField(second)
        XCTAssertEqual(prompt.count, 0)
        open(first); expectField(first)

        let field = try XCTUnwrap(tapTestControl(fields, in: app, form: form))
        field.typeText("Unsaved")
        requireTestCondition("Side editor holds an unsaved change", in: app) {
            (fields.element.value as? String ?? "").contains("Unsaved")
        }
        let draft = try XCTUnwrap(fields.element.value as? String)
        open(second)
        _ = try XCTUnwrap(waitForTestControl(prompt, in: app, keyboard: .keep, purpose: .observation))
        capture("Unsaved split editor confirmation", in: app)
        tapTestAlertAction(titles: ["編集を続ける"], in: prompt, application: app)
        requireTestCondition("Continuing closes the confirmation", in: app) { prompt.count == 0 }
        expectField(draft)

        open(second)
        tapTestAlertAction(titles: ["破棄"], in: prompt, application: app)
        requireTestCondition("Discarding closes the confirmation", in: app) { prompt.count == 0 }
        expectField(second)
        open(first)
        expectField(first)
        XCTAssertEqual(app.alerts.count, 0, "A discarded draft must not ask again or be saved")

        let again = try XCTUnwrap(tapTestControl(fields, in: app, form: form))
        again.typeText("Kept")
        requireTestCondition("Side editor holds the change to keep", in: app) {
            (fields.element.value as? String ?? "").contains("Kept")
        }
        let kept = try XCTUnwrap(fields.element.value as? String)
        open(second)
        tapTestAlertAction(titles: ["保存"], in: prompt, application: app)
        requireTestCondition("Saving closes the confirmation", in: app) { prompt.count == 0 }
        expectField(second)
        // The saved text is now part of the row that opens the note.
        let saved = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "browser-card-", "Kept"))
        tapTestControl(saved, in: app, form: app.collectionViews["browser-card-list"])
        expectField(kept)
    }
}

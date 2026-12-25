import XCTest

final class SidePreviewFlowTests: StudyFlowTestSupport {
    private func previewText(_ text: String, in app: XCUIApplication) -> XCUIElementQuery {
        app.webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", text))
    }
    private func openFirstTemplate(ofNewType name: String, in app: XCUIApplication) {
        tapTestControl(app.buttons.matching(identifier: "collection-menu"), in: app)
        tapTestMenuAction(titles: ["ノートタイプ"], in: app)
        tapTestControl(app.buttons.matching(identifier: "notetype-add"), in: app)
        typeInEmptyTestField(app.textFields.matching(identifier: "notetype-name"), text: name, in: app)
        tapTestControl(app.buttons.matching(identifier: "notetype-create"), in: app)
        tapTestControl(app.buttons.matching(NSPredicate(format: "label == %@", name)), in: app)
        tapTestControl(app.buttons.matching(NSPredicate(format: "label == %@", "カード 1")), in: app, form: app.collectionViews["notetype-form"])
    }
    /// Choosing from the menu must not move the insertion point to the end of the template.
    func testFieldIsInsertedAtTheCursorOfTheTemplate() {
        let app = makeApplication()
        app.launch()
        openFirstTemplate(ofNewType: "Cursor check", in: app)
        let front = app.textViews.matching(identifier: "template-front")
        guard let editor = waitForTestControl(front, in: app) else { return }
        XCTAssertEqual(editor.value as? String, "{{表面}}")
        // iPadOS moves the cursor to the edge of a word, here before or inside the only field.
        editor.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 6, dy: 18)).tap()
        tapTestControl(app.buttons.matching(identifier: "template-insert-field"), in: app, form: app.collectionViews["template-form"])
        tapTestMenuAction(titles: ["裏面"], in: app)
        tapTestMenuAction(titles: ["通常"], in: app)
        let first = "{{裏面}}", second = "{{type:裏面}}"
        func frontText() -> String { front.count == 1 ? front.element.value as? String ?? "" : "" }
        requireTestCondition("The field is placed at the cursor, not at the end", in: app) {
            let value = frontText()
            return value.contains(first) && !value.hasSuffix(first) && value.replacingOccurrences(of: first, with: "") == "{{表面}}"
        }
        // Without touching the text again, the next field follows the one just inserted.
        tapTestControl(app.buttons.matching(identifier: "template-insert-field"), in: app, form: app.collectionViews["template-form"])
        tapTestMenuAction(titles: ["裏面"], in: app)
        tapTestMenuAction(titles: ["解答を入力"], in: app)
        requireTestCondition("The cursor stays behind the inserted field", in: app) {
            let value = frontText()
            return value.contains(first + second) && !value.hasSuffix(second)
        }
    }
    /// The preview is next to the editor and follows unsaved changes.
    func testTemplatePreviewBesideTheEditorFollowsChanges() {
        let app = makeApplication()
        app.launch()
        openFirstTemplate(ofNewType: "Side preview check", in: app)
        // A type without notes shows its field names.
        requireTestCondition("The front appears beside the editor", in: app) {
            self.previewText("表面", in: app).count >= 1 && self.previewText("裏面", in: app).count == 0
        }
        tapTestControl(app.buttons.matching(identifier: "template-insert-field"), in: app, form: app.collectionViews["template-form"])
        tapTestMenuAction(titles: ["裏面"], in: app)
        tapTestMenuAction(titles: ["通常"], in: app)
        requireTestCondition("The inserted field reaches the preview without saving", in: app) {
            self.previewText("裏面", in: app).count >= 1
        }
    }
    func testDividerChangesTheWidthAndKeepsIt() {
        let app = makeApplication()
        app.launch()
        openFirstTemplate(ofNewType: "Divider check", in: app)
        let form = app.collectionViews.matching(identifier: "template-form")
        let divider = app.descendants(matching: .any).matching(identifier: "pane-divider")
        guard let editor = waitForTestControl(form, in: app, purpose: .observation),
              let handle = waitForTestControl(divider, in: app, keyboard: .keep) else { return }
        let before = editor.frame.width, start = handle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: -90, dy: 0)), withVelocity: .slow, thenHoldForDuration: 0.2)
        requireTestCondition("The editor becomes narrower with the divider", in: app) {
            form.count == 1 && before - form.element.frame.width > 40
        }
        let after = form.element.frame.width
        tapTestControl(app.navigationBars.buttons.matching(identifier: "BackButton"), in: app, keyboard: .keep)
        tapTestControl(app.buttons.matching(NSPredicate(format: "label == %@", "カード 1")), in: app, form: app.collectionViews["notetype-form"])
        requireTestCondition("The width is kept when the card opens again", in: app) {
            form.count == 1 && abs(form.element.frame.width - after) < 4
        }
    }
    func testNotePreviewOpensBesideTheEditorAndFollowsTyping() {
        let app = makeApplication()
        app.launch()
        tapTestControl(app.buttons.matching(identifier: "add-note"), in: app)
        let toggle = app.switches.matching(identifier: "note-toggle-previewer")
        guard let form = waitForTestControl(app.collectionViews.matching(identifier: "note-form"), in: app, purpose: .observation) else { return }
        revealFormControl(matching: toggle, in: form)
        guard setTestSwitch(toggle, enabled: true, in: app) else { return }
        tapTestControl(app.buttons.matching(identifier: "note-close"), in: app)
        tapTestControl(app.buttons.matching(identifier: "add-note"), in: app)
        let field = app.textViews.matching(identifier: "note-field-0")
        guard typeInEmptyTestField(field, text: "Beside check", in: app) != nil else { return }
        requireTestCondition("The typed text reaches the preview beside the field", in: app) {
            let shown = self.previewText("Beside check", in: app)
            return shown.count >= 1 && field.count == 1 && shown.firstMatch.frame.minX >= field.element.frame.maxX
        }
    }
}

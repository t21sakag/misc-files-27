import XCTest

final class SidePreviewFlowTests: StudyFlowTestSupport {
    private func previewText(_ text: String, in app: XCUIApplication) -> XCUIElementQuery {
        app.webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", text))
    }
    /// The preview is next to the editor and follows unsaved changes.
    func testTemplatePreviewBesideTheEditorFollowsChanges() {
        let app = makeApplication()
        app.launch()
        tapTestControl(app.buttons.matching(identifier: "collection-menu"), in: app)
        tapTestMenuAction(titles: ["ノートタイプ"], in: app)
        tapTestControl(app.buttons.matching(identifier: "notetype-add"), in: app)
        let name = "Side preview check"
        typeInEmptyTestField(app.textFields.matching(identifier: "notetype-name"), text: name, in: app)
        tapTestControl(app.buttons.matching(identifier: "notetype-create"), in: app)
        tapTestControl(app.buttons.matching(NSPredicate(format: "label == %@", name)), in: app)
        tapTestControl(app.buttons.matching(NSPredicate(format: "label == %@", "カード 1")), in: app, form: app.collectionViews["notetype-form"])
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

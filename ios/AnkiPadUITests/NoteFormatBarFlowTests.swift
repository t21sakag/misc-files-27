import XCTest

final class NoteFormatBarFlowTests: TypographyTestSupport {
    func testBoldButtonPlacesTypedTextInsideItsTags() throws {
        let app = application()
        tapTestControl(app.buttons.matching(identifier: "add-note"), in: app)
        let form = app.collectionViews["note-form"]
        let fields = app.textViews.matching(identifier: "note-field-0")
        let field = try XCTUnwrap(typeInEmptyTestField(fields, text: "Plain", in: app, form: form))
        // Keep the keyboard: the button acts at the cursor of the field in use.
        _ = try XCTUnwrap(tapTestControl(app.buttons.matching(identifier: "note-field-0-toolbar-b"),
                                             in: app, form: form, keyboard: .keep))
        requireTestCondition("Bold adds its tags at the cursor", in: app) {
            fields.count == 1 && fields.element.value as? String == "Plain<b></b>"
        }
        field.typeText("bold")
        requireTestCondition("Typing continues between the tags", in: app) {
            fields.count == 1 && fields.element.value as? String == "Plain<b>bold</b>"
        }
        capture("Bold text typed after using the format bar", in: app)
        XCTAssertEqual(app.alerts.count, 0)
    }
}

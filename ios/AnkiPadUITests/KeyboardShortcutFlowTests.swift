import XCTest

/// Hardware keys, as upstream offers them on the deck list, in the browser and in the editors.
final class KeyboardShortcutFlowTests: TypographyTestSupport {
    func testDeckListAndBrowserKeys() throws {
        let app = application()
        try addNote(front: "Shortcut note", in: app)
        requireTestCondition("Deck list is in front again", in: app) { app.collectionViews.matching(identifier: "note-form").count == 0 }
        app.typeKey("b", modifierFlags: [])
        let results = app.staticTexts.matching(identifier: "browser-results")
        guard waitForTestControl(results, in: app, purpose: .observation) != nil else { return }
        func shows(_ part: String) -> Bool { results.count == 1 && results.element.label.contains(part) }
        requireTestCondition("The browser lists the note", in: app) { shows("1枚") && shows("0件選択中") }
        app.typeKey("a", modifierFlags: .control)
        requireTestCondition("Control-A selects every card", in: app) { shows("1件選択中") }
        app.typeKey("k", modifierFlags: .control)
        requireTestCondition("Control-K marks the note and ends the selection", in: app) { shows("0件選択中") }
        app.typeKey("m", modifierFlags: .control)
        requireTestCondition("Control-M finds the marked note", in: app) {
            results.count == 1 && results.element.value as? String == "tag:marked" && shows("1枚")
        }
        app.typeKey("e", modifierFlags: .control)
        guard tapTestControl(app.buttons.matching(identifier: "note-close"), in: app) != nil else { return }
        requireTestCondition("The new note closes without a question", in: app) { app.buttons.matching(identifier: "note-close").count == 0 }
        capture("Browser after its shortcuts", in: app)
    }

    /// Letters are shortcuts on the deck list, but must reach a text field unchanged.
    func testLetterKeysStayTextWhileTyping() {
        let app = application()
        app.typeKey("d", modifierFlags: [])
        let name = app.alerts.textFields
        guard waitForTestControl(name, in: app, keyboard: .keep) != nil else { return }
        name.element.typeText("abdpst")
        requireTestCondition("Every letter reaches the deck name", in: app) { name.count == 1 && name.element.value as? String == "abdpst" }
        tapTestAlertAction(titles: ["キャンセル"], in: app.alerts, application: app)
        requireTestCondition("The question closes", in: app) { app.alerts.count == 0 }
        app.typeKey("/", modifierFlags: [])
        let search = app.searchFields.matching(NSPredicate(format: "placeholderValue == %@", "デッキを検索"))
        guard waitForTestControl(search, in: app, keyboard: .keep, purpose: .observation) != nil else { return }
        search.element.typeText("abdpst")
        requireTestCondition("Every letter reaches the deck search", in: app) { search.count == 1 && search.element.value as? String == "abdpst" }
        XCTAssertEqual(app.collectionViews.matching(identifier: "note-form").count, 0)
        XCTAssertEqual(app.navigationBars.matching(identifier: "カードブラウザー").count, 0)
        capture("Deck search with shortcut letters", in: app)
    }

    func testNoteAndCardEditorKeys() {
        let app = application()
        app.typeKey("a", modifierFlags: [])
        let front = app.textViews.matching(identifier: "note-field-0"), back = app.textViews.matching(identifier: "note-field-1")
        guard let editor = typeInEmptyTestField(front, text: "word", in: app, form: app.collectionViews["note-form"]) else { return }
        app.typeKey("b", modifierFlags: .control)
        requireTestCondition("Control-B adds bold tags", in: app) { front.element.value as? String == "word<b></b>" }
        editor.typeText("x")
        let text = "word<b>x</b>"
        requireTestCondition("Typing continues inside the tags", in: app) { front.element.value as? String == text }
        app.typeKey("2", modifierFlags: [.control, .shift])
        guard waitForTestControl(back, in: app, keyboard: .keep) != nil else { return }
        requireTestCondition("Control-Shift-2 moves to the second field", in: app) {
            back.count == 1 && (back.element.value(forKey: "hasKeyboardFocus") as? Bool) == true
        }
        back.element.typeText("reverse")
        app.typeKey("l", modifierFlags: .control)
        let template = app.textViews.matching(identifier: "template-back")
        guard waitForTestControl(app.collectionViews.matching(identifier: "template-form"), in: app, keyboard: .keep, purpose: .observation) != nil else { return }
        app.typeKey("2", modifierFlags: .control)
        guard waitForTestControl(template, in: app, keyboard: .keep) != nil else { return }
        requireTestCondition("Control-2 moves to the back template", in: app) {
            template.count == 1 && (template.element.value(forKey: "hasKeyboardFocus") as? Bool) == true
        }
        template.element.typeText("Shortcut")
        requireTestCondition("The template receives the text", in: app) { (template.element.value as? String ?? "").contains("Shortcut") }
        capture("Card template opened from a note", in: app)
        app.typeKey("s", modifierFlags: .control)
        requireTestCondition("Saving returns to the note with its text", in: app) {
            app.collectionViews.matching(identifier: "template-form").count == 0
                && front.count == 1 && front.element.value as? String == text && back.count == 1 && back.element.value as? String == "reverse"
        }
    }

    /// The key has to reach the text field, the page of the visual editor and a form without a cursor.
    func testCommandReturnSavesFromBothEditors() {
        let app = application()
        app.typeKey("a", modifierFlags: [])
        let form = app.collectionViews.matching(identifier: "note-form")
        let front = app.textViews.matching(identifier: "note-field-0")
        guard waitForTestControl(form, in: app, keyboard: .keep, purpose: .observation) != nil,
              typeInEmptyTestField(front, text: "plain", in: app, form: form.element) != nil else { return }
        app.typeKey(.return, modifierFlags: .command)
        guard requireTestCondition("Command-Return saves the note and empties the text field", in: app, condition: {
            front.count == 1 && (front.element.value as? String ?? "").isEmpty
        }) else { return }
        tapTestControl(app.buttons.matching(identifier: "note-editor-options"), in: app)
        tapTestMenuAction(titles: ["ビジュアル編集"], in: app)
        let roots = app.descendants(matching: .other).children(matching: .webView).matching(identifier: "note-field-0-web")
        guard let visual = waitForTestControl(roots, in: app, purpose: .observation) else { return }
        let fields = visual.textViews.matching(NSPredicate(format: "label == %@", "note-field-0"))
        func text() -> String? { fields.count == 1 ? (fields.element.value as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines) : nil }
        for word in ["visual", "again"] {
            guard let field = tapTestControl(fields, in: app, keyboard: word == "visual" ? .dismiss : .keep) else { return }
            field.typeText(word)
            guard requireTestCondition("The page receives the text", in: app, condition: { text() == word }) else { return }
            if word == "again" {
                // The saved note's key folded the keyboard on the screen. Its return must not push the text out of the field.
                let typed = visual.staticTexts.matching(NSPredicate(format: "label == %@", word))
                requireTestCondition("The keyboard is back and the text is still inside its field", in: app) {
                    app.keys.count > 0 && app.keys.firstMatch.isHittable && typed.count == 1 && visual.frame.contains(typed.element.frame)
                }
                capture("Text in the visual editor after the keyboard returned", in: app)
            }
            app.typeKey(.return, modifierFlags: .command)
            guard requireTestCondition("Command-Return saves the note and empties the page", in: app, condition: { text() == "" }) else { return }
        }
        guard tapTestControl(app.buttons.matching(identifier: "note-close"), in: app) != nil else { return }
        requireTestCondition("Everything is saved, so the form closes without a question", in: app) { form.count == 0 }
        app.typeKey("a", modifierFlags: [])
        guard waitForTestControl(form, in: app, keyboard: .keep, purpose: .observation) != nil else { return }
        app.typeKey(.return, modifierFlags: .command)
        guard requireTestCondition("Without a cursor the key asks for the empty first field", in: app, condition: { app.alerts.count == 1 }) else { return }
        capture("Command-Return on an empty note", in: app)
        tapTestAlertAction(titles: ["閉じる"], in: app.alerts, application: app)
        guard requireTestCondition("The question closes over the note", in: app, condition: { app.alerts.count == 0 && form.count == 1 }) else { return }
        // Upstream's own key. iPadOS 27.2 keeps it (51877598022), so this only records whether a newer simulator hands it over.
        app.typeKey(.return, modifierFlags: .control)
        let arrived = app.alerts.firstMatch.waitForExistence(timeout: 10)
        print("Control-Return reached the application: \(arrived)")
    }

    func testCardEditorKeysReachNewCardsNameAndStyling() {
        let app = application()
        app.typeKey("a", modifierFlags: [])
        guard waitForTestControl(app.collectionViews.matching(identifier: "note-form"), in: app, keyboard: .keep, purpose: .observation) != nil else { return }
        app.typeKey("l", modifierFlags: .control)
        let card = app.collectionViews.matching(identifier: "template-form")
        guard waitForTestControl(card, in: app, keyboard: .keep, purpose: .observation) != nil else { return }
        app.typeKey("n", modifierFlags: .control)
        let prompt = app.alerts.matching(identifier: "カードテンプレートを追加しますか？")
        guard waitForTestControl(prompt, in: app, keyboard: .keep, purpose: .observation) != nil else { return }
        capture("New card asked from the page of a card", in: app)
        tapTestAlertAction(titles: ["キャンセル"], in: prompt, application: app)
        requireTestCondition("The question closes over the same card", in: app) { prompt.count == 0 && card.count == 1 }
        func focused(_ query: XCUIElementQuery) -> Bool { query.count == 1 && (query.element.value(forKey: "hasKeyboardFocus") as? Bool) == true }
        app.typeKey("r", modifierFlags: .control)
        requireTestCondition("Control-R moves to the name of the card", in: app) { focused(app.textFields.matching(identifier: "template-name")) }
        app.typeKey("3", modifierFlags: .control)
        requireTestCondition("Control-3 leaves the card and moves to the styling", in: app) {
            card.count == 0 && focused(app.textViews.matching(identifier: "notetype-css"))
        }
        capture("Styling opened with the keyboard", in: app)
    }
}

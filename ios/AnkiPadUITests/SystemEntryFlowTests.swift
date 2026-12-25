import XCTest

/// Ways into the app which iPadOS provides: the pasteboard, the Home Screen icon and pulling a list.
final class SystemEntryFlowTests: TypographyTestSupport {
    /// The app copies the picture itself. What another app copied needs the user's consent, and the
    /// simulator in CI refuses that without asking (51836010630).
    private func applicationWithCopiedPicture() -> XCUIApplication {
        let app = makeApplication()
        app.launchArguments = []
        app.launchEnvironment["ANKIPAD_UI_TEST_COPY_PICTURE"] = "1"
        app.launch()
        _ = waitForTestControl(app.buttons.matching(identifier: "add-note"), in: app)
        return app
    }
    /// The keyboard's paste button is only enabled if the field takes what was copied.
    /// A synthesized Command-V right after typing never reached the app (51827622739).
    private func pasteFromKeyboard(_ app: XCUIApplication) {
        tapTestControl(app.buttons.matching(identifier: "assistantPaste:forEvent:"), in: app, keyboard: .keep)
    }
    private func showsStoredPicture(_ html: String) -> Bool {
        html.range(of: "<img src=\"[^\":]+\\.png\"", options: .regularExpression) != nil
    }

    func testPastedPictureIsStoredAndTypingContinuesAfterIt() {
        let app = applicationWithCopiedPicture()
        tapTestControl(app.buttons.matching(identifier: "add-note"), in: app)
        let fields = app.textViews.matching(identifier: "note-field-0")
        guard let field = typeInEmptyTestField(fields, text: "before", in: app, form: app.collectionViews["note-form"]) else { return }
        func value() -> String { fields.count == 1 ? fields.element.value as? String ?? "" : "" }
        pasteFromKeyboard(app)
        requireTestCondition("The picture is stored and shown as a tag", in: app) { value().hasPrefix("before<img") && self.showsStoredPicture(value()) }
        field.typeText("after")
        requireTestCondition("Typing continues behind the picture", in: app) { value().hasPrefix("before<img") && value().hasSuffix(">after") }
        capture("Pasted picture in the text editor", in: app)
        tapTestControl(app.buttons.matching(identifier: "note-save"), in: app)
        _ = waitForTestControl(app.staticTexts.matching(identifier: "note-added"), in: app, purpose: .observation)
    }

    func testPictureInTheVisualEditorIsStored() {
        let app = applicationWithCopiedPicture()
        tapTestControl(app.buttons.matching(identifier: "add-note"), in: app)
        func switchEditor() {
            tapTestControl(app.buttons.matching(identifier: "note-editor-options"), in: app)
            tapTestMenuAction(titles: ["ビジュアル編集"], in: app)
        }
        switchEditor()
        let roots = app.descendants(matching: .other).children(matching: .webView).matching(identifier: "note-field-0-web")
        guard let visual = waitForTestControl(roots, in: app, purpose: .observation) else { return }
        guard let field = tapTestControl(visual.textViews.matching(NSPredicate(format: "label == %@", "note-field-0")), in: app) else { return }
        field.typeText("before")
        pasteFromKeyboard(app)
        requireTestCondition("The page shows the picture", in: app) { visual.images.count == 1 }
        capture("Pasted picture in the visual editor", in: app)
        switchEditor()
        let source = app.textViews.matching(identifier: "note-field-0")
        requireTestCondition("The field refers to the stored picture", in: app) {
            guard source.count == 1, let html = source.element.value as? String else { return false }
            return html.contains("before") && !html.contains("blob:") && self.showsStoredPicture(html)
        }
    }

    func testPullingTheDeckListStartsASync() {
        let app = application()
        let list = app.collectionViews
        guard let decks = waitForTestControl(list, in: app, purpose: .observation) else { return }
        let start = decks.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
        start.press(forDuration: 0.05, thenDragTo: decks.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)), withVelocity: .default, thenHoldForDuration: 0.1)
        // Without an account a sync asks for one, as the button does.
        _ = waitForTestControl(app.collectionViews.matching(identifier: "account-form"), in: app, purpose: .observation)
        capture("Account after pulling the deck list", in: app)
    }

    func testHomeScreenMenuOpensTheBrowserAndTheEditor() {
        let app = application()
        let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        func choose(_ title: String) {
            // On the Home Screen this button would turn to its first page, away from the icon.
            if app.state == .runningForeground { XCUIDevice.shared.press(.home) }
            XCTAssertTrue(home.wait(for: .runningForeground, timeout: 20))
            // The Dock also suggests the app which was open last.
            let icon = home.otherElements.matching(identifier: "Home screen icons").icons
                .matching(NSPredicate(format: "identifier == %@ AND (value == nil OR value != %@)", "AnkiPad", "Widget"))
            guard let shown = waitForTestControl(icon, in: home, keyboard: .keep) else { return }
            shown.press(forDuration: 1.3)
            capture("Home Screen menu", in: home)
            tapTestControl(home.buttons.matching(NSPredicate(format: "label == %@", title)), in: home, keyboard: .keep)
            XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))
        }
        choose("カードブラウザー")
        guard waitForTestControl(app.staticTexts.matching(identifier: "browser-results"), in: app, purpose: .observation) != nil else { return }
        capture("Browser from the Home Screen", in: app)
        // A cold start receives the entry in another way.
        app.terminate()
        choose("ノートを追加")
        _ = waitForTestControl(app.collectionViews.matching(identifier: "note-form"), in: app, purpose: .observation)
        capture("New note after a cold start from the Home Screen", in: app)
    }
}

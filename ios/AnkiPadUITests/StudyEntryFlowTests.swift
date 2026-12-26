import XCTest

/// Pages opened for the card, deck or note in front, which start there as upstream's do.
final class StudyEntryFlowTests: TypographyTestSupport {
    func testBrowserOpensAtTheStudiedCardAndUndoWaitsForAnAnswer() {
        let app = makeApplication()
        app.launch()
        guard waitForTestControl(app.buttons.matching(identifier: "deck-1"), in: app) != nil else { return }
        // Importing the fixture is itself something to take back, until the collection is opened again.
        app.terminate(); app.launchArguments = []; app.launch()
        tapTestControl(app.buttons.matching(identifier: "deck-1"), in: app)
        guard waitForTestControl(app.buttons.matching(identifier: "reveal"), in: app) != nil else { return }
        let undo = app.buttons.matching(identifier: "review-undo")
        requireTestCondition("Nothing can be taken back before the first answer", in: app) { undo.count == 1 && !undo.element.isEnabled }
        app.typeKey("b", modifierFlags: [])
        guard waitForTestControl(app.buttons.matching(identifier: "browser-filter-chip-decks"), in: app, purpose: .observation) != nil else { return }
        let results = app.staticTexts.matching(identifier: "browser-results")
        requireTestCondition("The studied deck is the filter", in: app) {
            results.count == 1 && (results.element.value as? String)?.contains("deck:") == true
        }
        capture("Browser opened while studying", in: app)
        tapTestControl(app.navigationBars["カードブラウザー"].buttons.matching(NSPredicate(format: "label == %@", "閉じる")), in: app)
        tapTestControl(app.buttons.matching(identifier: "reveal"), in: app)
        tapTestControl(app.buttons.matching(identifier: "answer-2"), in: app)
        requireTestCondition("The answer can be taken back", in: app) { undo.count == 1 && undo.element.isEnabled }
        tapTestControl(undo, in: app)
        waitForTestControl(app.buttons.matching(identifier: "reveal"), in: app)
        XCTAssertEqual(app.alerts.count, 0)
    }

    func testStatisticsShowTheChosenDeck() {
        let app = makeApplication()
        app.launch()
        tapTestControl(app.buttons.matching(identifier: "collection-menu"), in: app)
        tapTestMenuAction(titles: ["統計"], in: app)
        let today = app.webViews.staticTexts.matching(NSPredicate(format: "label == %@", "今日"))
        requireTestCondition("The statistics are drawn", in: app, timeout: 60) { today.count >= 1 }
        tapTestControl(app.buttons.matching(identifier: "statistics-deck"), in: app)
        let picker = app.collectionViews.matching(identifier: "deck-picker-list")
        guard waitForTestControl(picker, in: app, purpose: .observation) != nil else { return }
        tapTestControl(picker.buttons.matching(identifier: "deck-picker-choice-1"), in: app)
        requireTestCondition("The page searches the chosen deck", in: app) {
            guard picker.count == 0, app.webViews.textFields.count == 1, let search = app.webViews.textFields.element.value as? String else { return false }
            // The page starts with "deck:current".
            return search.contains("deck:") && search != "deck:current"
        }
        capture("Statistics of one deck", in: app)
        XCTAssertEqual(app.alerts.count, 0)
    }

    func testCheckKeyAsksBeforeCheckingTheDatabase() {
        let app = makeApplication()
        app.launch()
        waitForTestControl(app.buttons.matching(identifier: "deck-1"), in: app)
        app.typeKey("c", modifierFlags: [])
        let question = app.alerts.matching(identifier: "データベースをチェック")
        guard waitForTestControl(question, in: app, keyboard: .keep, purpose: .observation) != nil else { return }
        tapTestAlertAction("maintenance-check-confirm", in: question, application: app)
        let report = app.staticTexts.matching(NSPredicate(format: "label == %@", "データベースに問題はありません。"))
        requireTestCondition("The check runs and reports", in: app, timeout: 60) { question.count == 0 && report.count == 1 }
        tapTestControl(app.buttons.matching(identifier: "maintenance-close"), in: app)
        // The question belongs to the key only.
        tapTestControl(app.buttons.matching(identifier: "collection-menu"), in: app)
        tapTestMenuAction(titles: ["バックアップとチェック"], in: app)
        guard waitForTestControl(app.buttons.matching(identifier: "maintenance-close"), in: app) != nil else { return }
        XCTAssertEqual(app.alerts.count, 0)
    }

    func testOcclusionStartsFromTheNoteEditorAndTemplatesShowTheOpenedNote() throws {
        let app = makeApplication()
        app.launch()
        tapTestControl(app.buttons.matching(identifier: "add-note"), in: app)
        let form = app.collectionViews["note-form"]
        tapTestControl(app.buttons.matching(identifier: "note-type"), in: app, form: form)
        tapTestMenuAction(titles: ["画像穴埋め", "Image Occlusion"], in: app)
        tapTestControl(app.buttons.matching(identifier: "note-occlusion-add"), in: app, form: form)
        waitForTestControl(app.buttons.matching(identifier: "occlusion-select-image"), in: app)
        capture("Image occlusion from the note editor", in: app)
        tapTestControl(app.buttons.matching(identifier: "occlusion-entry-close"), in: app)
        tapTestControl(app.buttons.matching(identifier: "note-close"), in: app)

        try addNote(front: "opened note text", back: "its answer", in: app)
        requireTestCondition("Deck list is in front again", in: app) { app.collectionViews.matching(identifier: "note-form").count == 0 }
        app.typeKey("b", modifierFlags: [])
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "browser-card-", "opened note text"))
        tapTestControl(row, in: app)
        tapTestControl(app.buttons.matching(identifier: "note-edit-cards"), in: app, form: form)
        requireTestCondition("The template preview shows the opened note", in: app) {
            app.webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "opened note text")).count >= 1
        }
        capture("Template preview with the opened note", in: app)
    }

    /// As upstream, another profile neither shows nor changes this one's settings.
    func testEachProfileKeepsItsOwnSettings() {
        let app = makeApplication()
        app.launch()
        tapTestControl(app.buttons.matching(identifier: "collection-menu"), in: app)
        tapTestMenuAction(titles: ["設定"], in: app)
        let toggle = app.switches.matching(identifier: "dev-bottom-nav")
        revealSettingsControl(toggle.element, in: app)
        guard setTestSwitch(toggle, enabled: true, in: app) else { return }
        tapTestControl(app.buttons.matching(identifier: "settings-save"), in: app)
        let bar = app.buttons.matching(identifier: "bottom-nav-browser")
        guard waitForTestControl(bar, in: app) != nil else { return }
        capture("The bar chosen in the first profile", in: app)
        func openProfiles() {
            tapTestControl(app.buttons.matching(identifier: "collection-menu"), in: app)
            tapTestMenuAction(titles: ["プロファイル"], in: app)
            waitForTestControl(app.buttons.matching(identifier: "profile-default"), in: app)
        }
        openProfiles()
        tapTestControl(app.buttons.matching(identifier: "profile-add"), in: app)
        let add = app.alerts.matching(identifier: "プロファイルを追加")
        typeInEmptyTestField(add.textFields, text: "Own settings", in: app)
        tapTestAlertAction("profile-save", in: add, application: app)
        requireTestCondition("A new profile starts with the default settings", in: app) {
            app.navigationBars.matching(identifier: "プロファイル").count == 0 && bar.count == 0
        }
        capture("The new profile without the bar", in: app)
        openProfiles()
        tapTestControl(app.buttons.matching(identifier: "profile-default"), in: app)
        requireTestCondition("The first profile has its bar again", in: app) {
            app.navigationBars.matching(identifier: "プロファイル").count == 0 && bar.count == 1
        }
        XCTAssertEqual(app.alerts.count, 0)
    }
}

import XCTest

final class ParityDetailFlowTests: StudyFlowTestSupport {
    /// Opening the cards of a deck filters by that deck, so its state can be narrowed further.
    func testDeckCardListUsesDeckFilterWithDueState() {
        let app = makeApplication()
        app.launch()
        guard let deck = waitForTestControl(app.buttons.matching(identifier: "deck-1"), in: app) else { return }
        deck.press(forDuration: 1)
        tapTestMenuAction(titles: ["カードを一覧表示"], in: app)
        let results = app.staticTexts.matching(identifier: "browser-results")
        func search(_ terms: [String]) -> Bool {
            guard results.count == 1, let value = results.element.value as? String else { return false }
            return terms.allSatisfy(value.contains)
        }
        waitForTestControl(app.buttons.matching(identifier: "browser-filter-chip-decks"), in: app, purpose: .observation)
        requireTestCondition("The deck is searched as a filter", in: app) { search(["deck:"]) }
        let fields = app.navigationBars.matching(identifier: "カードブラウザー").searchFields
            .matching(NSPredicate(format: "label == %@", "検索（deck:、tag:、is:due など）"))
        requireTestCondition("The search text stays free for typing", in: app) {
            // An empty native field reports its placeholder, which mentions "deck:" too.
            guard fields.count == 1, let value = fields.element.value as? String else { return fields.count == 1 }
            return value.isEmpty || value == fields.element.placeholderValue
        }
        tapTestControl(app.buttons.matching(identifier: "browser-filter-menu"), in: app)
        tapTestMenuAction(titles: ["状態"], in: app)
        tapTestMenuAction(titles: ["期日到来"], in: app)
        waitForTestControl(app.buttons.matching(identifier: "browser-filter-chip-states"), in: app, purpose: .observation)
        requireTestCondition("Due cards are searched inside the deck", in: app) { search(["deck:", "is:due"]) }
        XCTAssertEqual(app.alerts.count, 0)
    }
    func testAddingCardTemplateStatesCardCountAndPersists() {
        let app = makeApplication()
        app.launch()
        tapTestControl(app.buttons.matching(identifier: "collection-menu"), in: app)
        tapTestMenuAction(titles: ["ノートタイプ"], in: app)
        tapTestControl(app.buttons.matching(identifier: "notetype-add"), in: app)
        let name = "Template count check"
        typeInEmptyTestField(app.textFields.matching(identifier: "notetype-name"), text: name, in: app)
        tapTestControl(app.buttons.matching(identifier: "notetype-create"), in: app)
        let row = app.buttons.matching(NSPredicate(format: "label == %@", name))
        tapTestControl(row, in: app)
        let add = app.buttons.matching(identifier: "notetype-template-add")
        let form = app.collectionViews["notetype-form"]
        tapTestControl(add, in: app, form: form)
        let prompt = app.alerts.matching(identifier: "カードテンプレートを追加しますか？")
        guard waitForTestControl(prompt, in: app, keyboard: .keep, purpose: .observation) != nil else { return }
        requireTestCondition("A type without notes makes no cards", in: app) {
            prompt.staticTexts.matching(NSPredicate(format: "label == %@", "保存すると、0枚のカードが作られます。")).count == 1
        }
        tapTestAlertAction("notetype-template-add-confirm", in: prompt, application: app)
        requireTestCondition("The question closes", in: app) { prompt.count == 0 }
        tapTestControl(app.buttons.matching(identifier: "notetype-save"), in: app)
        let structure = app.buttons.matching(identifier: "notetype-structure-confirm")
        requireTestCondition("Saving finishes or asks about the structure", in: app) { structure.count == 1 || row.count == 1 }
        if structure.count == 1 { tapTestControl(structure, in: app, keyboard: .keep) }
        tapTestControl(row, in: app)
        // With two card types the button offers each of them as the source.
        tapTestControl(add, in: app, form: form)
        waitForTestControl(menuActions(titles: ["「カード 2」をもとに追加"], in: app), in: app, purpose: .observation)
    }
    /// A menu action can be shown at the top instead, and hidden actions leave the menu.
    func testStudyActionMovesFromMenuToTopBar() {
        let app = makeApplication()
        app.launch()
        tapTestControl(app.buttons.matching(identifier: "collection-menu"), in: app)
        tapTestMenuAction(titles: ["設定"], in: app)
        let link = app.buttons.matching(identifier: "toolbar-settings-open")
        revealSettingsControl(link.element, in: app)
        tapTestControl(link, in: app)
        tapTestControl(app.buttons.matching(identifier: "toolbar-header-items"), in: app)
        let form = app.collectionViews["toolbar-header-form"]
        for (item, placement) in [("edit", "空きがあれば表示"), ("cardInfo", "無効")] {
            tapTestControl(app.buttons.matching(identifier: "toolbar-placement-" + item), in: app, form: form)
            tapTestMenuAction(titles: [placement], in: app)
        }
        let back = NSPredicate(format: "label MATCHES %@", ControlLabelMatch.pattern(["操作バーの設定", "設定", "戻る", "Back"]))
        tapTestControl(app.navigationBars["上部のボタンとメニュー"].buttons.matching(back), in: app)
        tapTestControl(app.navigationBars["操作バーの設定"].buttons.matching(back), in: app)
        waitForTestControl(app.navigationBars.matching(identifier: "設定"), in: app, purpose: .observation)
        tapTestControl(app.buttons.matching(identifier: "settings-save"), in: app)
        tapTestControl(app.buttons.matching(identifier: "deck-1"), in: app)
        waitForTestControl(app.buttons.matching(identifier: "reveal"), in: app)
        tapTestControl(app.navigationBars.buttons.matching(identifier: "review-edit-note"), in: app)
        tapTestControl(app.buttons.matching(identifier: "note-close"), in: app)
        waitForTestControl(app.buttons.matching(identifier: "reveal"), in: app)
        tapTestControl(app.buttons.matching(identifier: "reviewer-menu"), in: app)
        waitForTestControl(menuActions(titles: ["タグを編集"], in: app), in: app, purpose: .observation)
        requireTestCondition("The menu no longer lists the moved and hidden actions", in: app) {
            self.menuActions(titles: ["ノートを編集"], in: app).count == 0 && self.menuActions(titles: ["カード情報"], in: app).count == 0
        }
    }
    /// The position setting moves the way back, the counts and the menu together, not only the counts.
    func testBottomPositionMovesTheWholeStudyBar() {
        let app = makeApplication()
        app.launch()
        tapTestControl(app.buttons.matching(identifier: "collection-menu"), in: app)
        tapTestMenuAction(titles: ["設定"], in: app)
        let position = app.buttons.matching(identifier: "reviewer-toolbar-position")
        revealSettingsControl(position.element, in: app)
        tapTestControl(position, in: app)
        tapTestMenuAction(titles: ["下部"], in: app)
        tapTestControl(app.buttons.matching(identifier: "settings-save"), in: app)
        tapTestControl(app.buttons.matching(identifier: "deck-1"), in: app)
        guard let reveal = waitForTestControl(app.buttons.matching(identifier: "reveal"), in: app) else { return }
        let back = app.buttons.matching(NSPredicate(format: "label == %@", "デッキ"))
        let menu = app.buttons.matching(identifier: "reviewer-menu")
        guard let backButton = waitForTestControl(back, in: app), let menuButton = waitForTestControl(menu, in: app) else { return }
        XCTAssertGreaterThan(backButton.frame.minY, reveal.frame.midY)
        XCTAssertGreaterThan(menuButton.frame.minY, reveal.frame.midY)
        XCTAssertEqual(app.navigationBars.buttons.matching(identifier: "reviewer-menu").count, 0)
        tapTestControl(menu, in: app)
        tapTestMenuAction(titles: ["ノートを編集"], in: app)
        tapTestControl(app.buttons.matching(identifier: "note-close"), in: app)
        tapTestControl(app.buttons.matching(identifier: "reveal"), in: app)
        waitForTestControl(app.buttons.matching(identifier: "answer-2"), in: app)
        tapTestControl(back, in: app)
        waitForTestControl(app.navigationBars.buttons.matching(identifier: "collection-menu"), in: app)
    }
    func testDiagonalTouchAreaRevealsAnswer() {
        let app = makeApplication()
        app.launch()
        tapTestControl(app.buttons.matching(identifier: "collection-menu"), in: app)
        tapTestMenuAction(titles: ["設定"], in: app)
        let link = app.buttons.matching(identifier: "touch-settings-open")
        revealSettingsControl(link.element, in: app)
        tapTestControl(link, in: app)
        let form = app.collectionViews["touch-settings-form"]
        guard setTestSwitch(app.switches.matching(identifier: "touch-enabled"), enabled: true, in: app) else { return }
        tapTestControl(app.buttons.matching(identifier: "touch-layout"), in: app, form: form)
        tapTestMenuAction(titles: ["対角線で4つ"], in: app)
        tapTestControl(app.buttons.matching(identifier: "touch-diagonal-7"), in: app, form: form)
        tapTestMenuAction(titles: ["解答を表示"], in: app)
        let back = NSPredicate(format: "label MATCHES %@", ControlLabelMatch.pattern(["設定", "戻る", "Back"]))
        tapTestControl(app.navigationBars["タッチ領域の割り当て"].buttons.matching(back), in: app)
        waitForTestControl(app.navigationBars.matching(identifier: "設定"), in: app, purpose: .observation)
        tapTestControl(app.buttons.matching(identifier: "settings-save"), in: app)
        let decks = app.buttons.matching(NSPredicate(format: "label == %@", "デッキ"))
        // The first tap on a card which has just appeared was sometimes lost, so one card proves little (51890546732).
        for opening in 1...6 {
            tapTestControl(app.buttons.matching(identifier: "deck-1"), in: app)
            waitForTestControl(app.buttons.matching(identifier: "reveal"), in: app)
            waitForTestControl(app.webViews.staticTexts.matching(identifier: "AnkiDroid API metadata verified"), in: app, purpose: .observation)
            // The lower left corner square of the 3×3 grid belongs to the bottom area here.
            guard let web = waitForTestCardWebView(in: app) else { return }
            print("Blank card tap: opening \(opening)")
            tapScreenFrame(web, in: app, normalizedOffset: CGVector(dx: 0.25, dy: 0.92))
            guard waitForTestControl(app.buttons.matching(identifier: "answer-2"), in: app) != nil else { return }
            tapTestControl(decks, in: app)
        }
        XCTAssertEqual(app.alerts.count, 0)
    }
}

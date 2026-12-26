import XCTest

final class CardAPIFlowTests: StudyFlowTestSupport {
    /// Cards that remember something with localStorage find it again after the app was closed.
    func testCardLocalStorageSurvivesRelaunch() {
        let app = makeApplication()
        app.launch()
        let kept = app.webViews.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Kept "))
        tapTestControl(app.buttons.matching(identifier: "deck-1"), in: app)
        guard let before = waitForTestControl(kept, in: app, purpose: .observation)?.label else { return }
        relaunchTestApplication(app, arguments: [])
        tapTestControl(app.buttons.matching(identifier: "deck-1"), in: app)
        guard let after = waitForTestControl(kept, in: app, purpose: .observation)?.label else { return }
        XCTAssertEqual(after, before)
    }
    func testAnkiDroidCardJavaScriptReadsNativeMetadata() {
        let app = makeApplication()
        app.launchArguments = ["--uitest-fixture"]
        app.launch()
        let deck = app.buttons["deck-1"]
        XCTAssertTrue(deck.waitForExistence(timeout: 30))
        tapTestControl(app.buttons.matching(identifier: "deck-1"), in: app)
        XCTAssertTrue(app.webViews.staticTexts["AnkiDroid API metadata verified"].waitForExistence(timeout: 30), app.debugDescription)
        XCTAssertTrue(app.webViews.staticTexts["MathJax typeset verified"].waitForExistence(timeout: 30), app.debugDescription)
        XCTAssertTrue(app.webViews.staticTexts["Stored LaTeX image verified"].waitForExistence(timeout: 30), app.debugDescription)
        XCTAssertTrue(app.webViews.staticTexts["Embedded frame loaded; native bridge denied"].waitForExistence(timeout: 30), app.debugDescription)
        app.webViews.buttons["API mutations"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.webViews.staticTexts["AnkiDroid API mutations verified"].waitForExistence(timeout: 30), app.debugDescription)
        guard waitForTestCardNoticeToClose(in: app) else { return }
        let menu = app.buttons["reviewer-menu"]
        menu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let actionsMenu = app.buttons["template-actions-menu"]
        XCTAssertTrue(actionsMenu.waitForExistence(timeout: 20), app.debugDescription)
        actionsMenu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["template-action-9"].waitForExistence(timeout: 20), app.debugDescription)
        app.buttons["template-action-9"].tap()
        XCTAssertTrue(app.webViews.staticTexts["Template action 9 verified"].waitForExistence(timeout: 20), app.debugDescription)
        menu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        app.buttons["template-hint-next"].tap()
        XCTAssertTrue(app.webViews.staticTexts["Template hint revealed"].waitForExistence(timeout: 20), app.debugDescription)
        XCTAssertEqual(app.alerts.count, 0)
    }

    func testJavaScriptDialogsReturnNativeInputAndDecisions() {
        let app = makeApplication()
        app.launchArguments = ["--uitest-fixture"]
        app.launch()
        let deck = app.buttons["deck-1"]
        XCTAssertTrue(deck.waitForExistence(timeout: 30))
        tapTestControl(app.buttons.matching(identifier: "deck-1"), in: app)
        let button = app.webViews.buttons["API dialogs"]
        XCTAssertTrue(button.waitForExistence(timeout: 30))
        waitUntilHittable(button)
        tapScreenFrame(button, in: app)
        let input = app.alerts.textFields["card-js-prompt-input"]
        XCTAssertTrue(input.waitForExistence(timeout: 20), app.debugDescription)
        input.tap(); input.typeText("template input")
        app.alerts.buttons["OK"].tap()
        XCTAssertTrue(app.alerts.staticTexts["Template confirm"].waitForExistence(timeout: 20), app.debugDescription)
        app.alerts.buttons["OK"].tap()
        XCTAssertTrue(app.alerts.staticTexts["Template alert"].waitForExistence(timeout: 20), app.debugDescription)
        app.alerts.buttons["OK"].tap()
        XCTAssertTrue(app.webViews.staticTexts["Template dialogs verified"].waitForExistence(timeout: 20), app.debugDescription)
        waitUntilHittable(button)
        tapScreenFrame(button, in: app)
        XCTAssertTrue(input.waitForExistence(timeout: 20), app.debugDescription)
        app.alerts.buttons["キャンセル"].tap()
        XCTAssertTrue(app.alerts.staticTexts["Template cancel confirm"].waitForExistence(timeout: 20), app.debugDescription)
        app.alerts.buttons["キャンセル"].tap()
        XCTAssertTrue(app.webViews.staticTexts["Template dialog cancellation verified"].waitForExistence(timeout: 20), app.debugDescription)
        XCTAssertEqual(app.alerts.count, 0)
    }

    func testNavigationAndReviewerOptionsAPIOpenNativePanels() {
        let app = makeApplication()
        app.launchArguments = ["--uitest-fixture"]
        app.launch()
        let deck = app.buttons["deck-1"]
        XCTAssertTrue(deck.waitForExistence(timeout: 30))
        tapTestControl(app.buttons.matching(identifier: "deck-1"), in: app)
        let web = app.webViews.firstMatch
        XCTAssertTrue(web.staticTexts["AnkiDroid API metadata verified"].waitForExistence(timeout: 30), app.debugDescription)
        web.buttons["API options"].tap()
        let info = app.buttons["review-option-info"]
        XCTAssertTrue(info.waitForExistence(timeout: 20), app.debugDescription)
        info.tap()
        let bar = app.navigationBars["カード情報"]
        XCTAssertTrue(bar.waitForExistence(timeout: 30), app.debugDescription)
        let close = bar.buttons["閉じる"]
        waitUntilHittable(close)
        close.tap()
        XCTAssertTrue(bar.waitForNonExistence(timeout: 30), "Card information must dismiss before using the underlying card")
        XCTAssertTrue(web.buttons["API navigation"].waitForExistence(timeout: 20))
        waitUntilHittable(web.buttons["API navigation"])
        web.buttons["API navigation"].tap()
        let decks = app.buttons["destination-decks"]
        XCTAssertTrue(decks.waitForExistence(timeout: 20), app.debugDescription)
        decks.tap()
        XCTAssertTrue(deck.waitForExistence(timeout: 30), app.debugDescription)
        XCTAssertEqual(app.alerts.count, 0)
    }

    func testUnsafeCollectionAPIRequiresExplicitSetting() {
        let app = makeApplication()
        app.launchArguments = ["--uitest-fixture"]
        app.launch()
        let deck = app.buttons["deck-1"]
        XCTAssertTrue(deck.waitForExistence(timeout: 30))
        tapTestControl(app.buttons.matching(identifier: "deck-1"), in: app)
        let web = app.webViews.firstMatch
        XCTAssertTrue(web.staticTexts["AnkiDroid API metadata verified"].waitForExistence(timeout: 30), app.debugDescription)
        web.buttons["API collection query"].tap()
        XCTAssertTrue(web.staticTexts["Collection access denied"].waitForExistence(timeout: 20), app.debugDescription)
        tapTestControl(app.navigationBars.buttons.matching(NSPredicate(format: "label == %@", "デッキ")), in: app)
        setCollectionPermission(app, enabled: true)
        XCTAssertTrue(deck.waitForExistence(timeout: 30))
        tapTestControl(app.buttons.matching(identifier: "deck-1"), in: app)
        XCTAssertTrue(web.staticTexts["AnkiDroid API metadata verified"].waitForExistence(timeout: 30))
        web.buttons["API collection query"].tap()
        XCTAssertTrue(web.staticTexts["Collection query verified"].waitForExistence(timeout: 30), app.debugDescription)
        tapTestControl(app.navigationBars.buttons.matching(NSPredicate(format: "label == %@", "デッキ")), in: app)
        setCollectionPermission(app, enabled: false)
        XCTAssertEqual(app.alerts.count, 0)
    }

    func testPreviewCardAPIReadsAndRestoresFlag() {
        let app = makeApplication()
        app.launchArguments = ["--uitest-fixture"]
        app.launch()
        let menu = app.buttons["collection-menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 30))
        setCollectionPermission(app, enabled: false)
        tapTestControl(app.buttons.matching(identifier: "collection-menu"), in: app)
        app.buttons["browser-open"].tap()
        let search = app.searchFields.matching(NSPredicate(format: "placeholderValue BEGINSWITH %@", "検索（")).firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 20))
        search.tap(); search.typeText("Rust")
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "browser-card-")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 30))
        row.press(forDuration: 1)
        tapTestMenuAction(titles: ["プレビュー"], in: app)
        let web = app.webViews.firstMatch
        XCTAssertTrue(web.staticTexts["AnkiDroid API metadata verified"].waitForExistence(timeout: 30), app.debugDescription)
        let probe = web.buttons["Preview API check"]
        XCTAssertTrue(probe.waitForExistence(timeout: 30), app.debugDescription)
        probe.tap()
        XCTAssertTrue(web.staticTexts["Preview API verified"].waitForExistence(timeout: 20), app.debugDescription)
        web.buttons["API mutations"].tap()
        XCTAssertTrue(web.staticTexts["AnkiDroid API mutations verified"].waitForExistence(timeout: 20), app.debugDescription)
        web.buttons["API collection query"].tap()
        XCTAssertTrue(web.staticTexts["Collection access denied"].waitForExistence(timeout: 20), app.debugDescription)
        app.buttons["preview-close"].tap()
        XCTAssertTrue(row.waitForExistence(timeout: 20))
        XCTAssertEqual(app.alerts.count, 0)
    }

    func testPreviewNativeToastAndTagDialogPersistToPreviewedNote() {
        let app = makeApplication()
        app.launch()
        let menu = app.buttons["collection-menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 30)); tapTestControl(app.buttons.matching(identifier: "collection-menu"), in: app); app.buttons["browser-open"].tap()
        let search = app.searchFields.matching(NSPredicate(format: "placeholderValue BEGINSWITH %@", "検索（")).firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 20)); search.tap(); search.typeText("Rust")
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'browser-card-'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 30)); row.press(forDuration: 1); tapTestMenuAction(titles: ["プレビュー"], in: app)
        let web = app.webViews.firstMatch
        let toast = web.buttons["Preview native toast"]
        XCTAssertTrue(toast.waitForExistence(timeout: 30)); toast.tap()
        let shown = app.staticTexts.matching(NSPredicate(format: "identifier == %@ AND label == %@", "preview-script-toast", "プレビューの通知を確認"))
        guard requireTestCondition("Preview native toast appears with decoded text", in: app, timeout: 10, condition: {
            shown.count == 1
        }) else { return }
        XCTAssertTrue(web.staticTexts["Preview toast requested"].waitForExistence(timeout: 10), app.debugDescription)
        guard requireTestCondition("Preview native toast dismisses cleanly", in: app, timeout: 10, condition: {
            app.staticTexts.matching(identifier: "preview-script-toast").count == 0
        }) else { return }
        let tags = web.buttons["Preview native tags"]
        XCTAssertTrue(tags.waitForExistence(timeout: 20)); tags.tap()
        let tagList = app.collectionViews.matching(identifier: "tag-picker-list")
        _ = waitForTestControl(tagList, in: app, purpose: .observation)
        guard tapTestControl(app.buttons.matching(identifier: "tag-picker-add"), in: app) != nil else { return }
        let tagForm = app.collectionViews["tag-picker-create-form"]
        typeInEmptyTestField(app.textFields.matching(identifier: "tag-picker-name"), text: "preview-native-tag", in: app, form: tagForm)
        guard tapTestControl(app.buttons.matching(identifier: "tag-picker-create-confirm"), in: app) != nil else { return }
        let addedChoice = app.buttons.matching(identifier: "tag-picker-choice-preview-native-tag")
        guard requireTestCondition("Added tag is selected in tag picker", in: app, condition: {
            addedChoice.count == 1 && addedChoice.element(boundBy: 0).value as? String == "選択中"
        }) else { return }
        guard tapTestControl(app.buttons.matching(identifier: "tag-picker-apply"), in: app) != nil else { return }
        guard requireTestCondition("Tag picker closes after apply", in: app, condition: {
            tagList.count == 0
        }) else { return }
        XCTAssertTrue(tags.waitForExistence(timeout: 30)); tags.tap()
        guard requireTestCondition("Reopened tag picker retains preview-native-tag", in: app, condition: {
            addedChoice.count == 1 && addedChoice.element(boundBy: 0).value as? String == "選択中"
        }) else { return }
        tapTestControl(app.buttons.matching(identifier: "tag-picker-cancel"), in: app)
        requireTestCondition("Tag picker closes after cancel", in: app) { tagList.count == 0 }
        app.buttons["preview-close"].tap()
        app.terminate(); app.launchArguments = []; app.launch()
        assertBrowserContains(app, text: "tag:preview-native-tag", exists: true)
        XCTAssertEqual(app.alerts.count, 0)
    }

    func testPreviewFlagPersistsAfterClosing() {
        let app = makeApplication()
        app.launch()
        let menu = app.buttons["collection-menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 30))
        tapTestControl(app.buttons.matching(identifier: "collection-menu"), in: app)
        app.buttons["browser-open"].tap()
        let search = app.searchFields.matching(NSPredicate(format: "placeholderValue BEGINSWITH %@", "検索（")).firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 20))
        search.tap(); search.typeText("Rust")
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "browser-card-")).firstMatch
        func openPreview() {
            XCTAssertTrue(row.waitForExistence(timeout: 30), app.debugDescription)
            row.press(forDuration: 1)
            tapTestMenuAction(titles: ["プレビュー"], in: app)
            let flags = app.buttons["preview-flags"]
            XCTAssertTrue(flags.waitForExistence(timeout: 30), app.debugDescription)
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: flags)
            XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 20), .completed)
        }
        openPreview()
        let mark = app.buttons["preview-mark"]
        let originalMarkLabel = mark.label
        let toggledMarkLabel = originalMarkLabel == "マークを外す" ? "マークを付ける" : "マークを外す"
        mark.tap()
        let markChanged = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", toggledMarkLabel), object: mark)
        XCTAssertEqual(XCTWaiter.wait(for: [markChanged], timeout: 20), .completed)
        let flags = app.buttons["preview-flags"]
        flags.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        app.buttons["preview-flag-4"].tap()
        let saved = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "青"), object: flags)
        XCTAssertEqual(XCTWaiter.wait(for: [saved], timeout: 20), .completed)
        app.buttons["preview-close"].tap()
        openPreview()
        XCTAssertEqual(flags.label, "青", app.debugDescription)
        XCTAssertEqual(mark.label, toggledMarkLabel, app.debugDescription)
        mark.tap()
        let markRestored = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", originalMarkLabel), object: mark)
        XCTAssertEqual(XCTWaiter.wait(for: [markRestored], timeout: 20), .completed)
        flags.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        app.buttons["preview-flag-0"].tap()
        let restored = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "フラグなし"), object: flags)
        XCTAssertEqual(XCTWaiter.wait(for: [restored], timeout: 20), .completed)
        XCTAssertEqual(app.alerts.count, 0)
    }

}

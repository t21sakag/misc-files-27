import XCTest

final class ReviewerFlowTests: StudyFlowTestSupport {
    func testReviewVoicePanelClosesWithoutChangingCard() {
        let app = makeApplication()
        app.launchArguments = ["--uitest-fixture"]
        app.launch()
        let deck = app.buttons["deck-1"]
        XCTAssertTrue(deck.waitForExistence(timeout: 30))
        tapTestControl(app.buttons.matching(identifier: "deck-1"), in: app)
        let web = app.webViews.firstMatch
        XCTAssertTrue(web.staticTexts["AnkiDroid API metadata verified"].waitForExistence(timeout: 30), app.debugDescription)
        let options = web.buttons["API options"]
        XCTAssertTrue(options.waitForExistence(timeout: 30))
        options.tap()
        let list = app.collectionViews["reviewer-options-list"]
        XCTAssertTrue(list.waitForExistence(timeout: 20), app.debugDescription)
        tapTestControl(app.buttons.matching(identifier: "review-option-voice"), in: app, form: list)
        let voiceClose = app.buttons.matching(identifier: "voice-close")
        let voiceRecord = app.buttons.matching(identifier: "voice-record")
        let voiceReplay = app.buttons.matching(identifier: "voice-replay")
        guard let record = waitForTestControl(voiceRecord, in: app, purpose: .observation) else { return }
        XCTAssertEqual(record.label, "録音を開始")
        XCTAssertEqual(voiceReplay.count, 0)
        tapTestControl(voiceClose, in: app, keyboard: .keep)
        guard requireTestCondition("Voice bar closes cleanly", in: app, condition: {
            voiceClose.count == 0
        }) else { return }
        XCTAssertTrue(options.waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["reveal"].exists)
        XCTAssertTrue(web.staticTexts["AnkiDroid API metadata verified"].exists)
        XCTAssertEqual(app.alerts.count, 0)
    }

    func testAutoAdvancePausesWhileEditing() {
        let app = makeApplication()
        // The toggle is offered only when the deck has seconds to wait.
        app.launchArguments = ["--uitest-fixture", "--uitest-auto-advance"]
        app.launch()
        tapTestControl(app.buttons.matching(identifier: "deck-1"), in: app)
        tapTestControl(app.buttons.matching(identifier: "reveal"), in: app)
        let good = app.buttons.matching(identifier: "answer-2")
        let menu = app.buttons.matching(identifier: "reviewer-menu")
        let edit = app.buttons.matching(identifier: "review-edit-note")
        waitForTestControl(good, in: app)
        guard waitForTestCardNoticeToClose(in: app) else { return }
        tapTestControl(menu, in: app)
        tapTestMenuAction(titles: ["自動進行"], in: app)
        if edit.count == 0 { tapTestControl(menu, in: app) }
        tapTestControl(edit, in: app)
        let close = app.buttons.matching(identifier: "note-close")
        guard waitForTestControl(close, in: app) != nil else { return }
        Thread.sleep(forTimeInterval: 21)
        tapTestControl(close, in: app)
        XCTAssertNotNil(waitForTestControl(good, in: app), "The answer changed while its note editor was open")
        // Back on the card, the same seconds now answer it without a tap.
        requireTestCondition("Auto advance answers after returning to the card", in: app, timeout: 60) { good.count == 0 }
    }

    func testCustomSchedulingChangesAnswerInterval() {
        let app = makeApplication()
        app.launchArguments = ["--uitest-fixture"]
        app.launch()
        let deck = app.buttons["deck-1"]
        XCTAssertTrue(deck.waitForExistence(timeout: 30))
        waitForTestControl(app.buttons.matching(identifier: "deck-1"), in: app)?.press(forDuration: 1)
        app.buttons["デッキオプション"].tap()
        let web = app.webViews.firstMatch
        XCTAssertTrue(web.waitForExistence(timeout: 30))
        let custom = web.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "カスタムスケジューリング")).firstMatch
        for _ in 0..<15 { if custom.exists && custom.isHittable { break }; web.swipeUp() }
        waitUntilHittable(custom)
        XCTAssertTrue(custom.exists, app.debugDescription)
        custom.tap()
        let code = web.textViews.firstMatch
        XCTAssertTrue(code.waitForExistence(timeout: 15), app.debugDescription)
        code.tap()
        code.typeText("states.easy.normal.review.scheduledDays = 7;")
        let save = web.buttons["保存"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 15), app.debugDescription)
        save.tap()
        XCTAssertTrue(deck.waitForExistence(timeout: 30), app.debugDescription)
        tapTestControl(app.buttons.matching(identifier: "deck-1"), in: app)
        let reveal = app.buttons["reveal"]
        XCTAssertTrue(reveal.waitForExistence(timeout: 30), app.debugDescription)
        expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: reveal)
        waitForExpectations(timeout: 30)
        tapTestControl(app.buttons.matching(identifier: "reveal"), in: app)
        let easy = app.buttons["answer-3"]
        XCTAssertTrue(easy.waitForExistence(timeout: 20), app.debugDescription)
        XCTAssertTrue(easy.label.contains("7"), easy.label)
        XCTAssertEqual(app.alerts.count, 0)
    }

    func testFullscreenCanBeRestoredWithTripleTap() {
        let app = makeApplication()
        app.launchArguments = ["--uitest-fixture"]
        app.launch()
        let menu = app.buttons["collection-menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 30))
        tapTestControl(app.buttons.matching(identifier: "collection-menu"), in: app)
        tapTestMenuAction(titles: ["設定"], in: app)
        let mode = app.buttons["review-display-mode"]
        revealSettingsControl(mode, in: app)
        mode.tap()
        app.buttons["カードのみ"].tap()
        app.buttons["settings-save"].tap()
        let deck = app.buttons["deck-1"]
        XCTAssertTrue(deck.waitForExistence(timeout: 30))
        tapTestControl(app.buttons.matching(identifier: "deck-1"), in: app)
        let web = app.webViews.firstMatch
        XCTAssertTrue(web.waitForExistence(timeout: 30))
        XCTAssertFalse(app.buttons["reveal"].exists)
        web.tap(withNumberOfTaps: 3, numberOfTouches: 1)
        XCTAssertTrue(app.buttons["reveal"].waitForExistence(timeout: 20), app.debugDescription)
    }

    func testImportedDeckCanBeReviewedAndUndone() {
        let app = makeApplication()
        app.launchArguments = ["--uitest-fixture"]
        app.launch()
        let deck = app.buttons["deck-1"]
        XCTAssertTrue(deck.waitForExistence(timeout: 60), app.debugDescription)
        XCTAssertTrue(deck.isEnabled)
        tapTestControl(app.buttons.matching(identifier: "deck-1"), in: app)
        let reveal = app.buttons["reveal"]
        XCTAssertTrue(reveal.waitForExistence(timeout: 30), app.debugDescription)
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 20))
        app.buttons["whiteboard-toggle"].tap()
        let board = app.scrollViews["whiteboard"]
        XCTAssertTrue(board.waitForExistence(timeout: 10), app.debugDescription)
        tapTestControl(app.buttons.matching(identifier: "whiteboard-toggle"), in: app)
        requireTestCondition("Whiteboard closes", in: app) { !board.exists }
        tapTestControl(app.buttons.matching(identifier: "reveal"), in: app)
        let good = app.buttons.matching(identifier: "answer-2")
        guard waitForTestControl(good, in: app) != nil else { return }
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "iPad-answer-screen"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        tapTestControl(good, in: app)
        // Undoing before the answer is recorded would undo the import instead.
        guard requireTestCondition("The answer is recorded", in: app, condition: { good.count == 0 }) else { return }
        tapTestControl(app.buttons.matching(identifier: "review-undo"), in: app)
        XCTAssertTrue(reveal.waitForExistence(timeout: 30), app.debugDescription)
        XCTAssertTrue(app.staticTexts["新規 1 · 学習 0 · 復習 0"].waitForExistence(timeout: 20), app.debugDescription)
        XCTAssertEqual(app.alerts.count, 0, app.debugDescription)
    }

    func testWhiteboardUndoesStrokesAndKeepsPerDeckVisibility() {
        let app = makeApplication()
        app.launchArguments = ["--uitest-fixture"]
        app.launch()
        let deck = app.buttons["deck-1"]
        XCTAssertTrue(deck.waitForExistence(timeout: 60), app.debugDescription)
        tapTestControl(app.buttons.matching(identifier: "deck-1"), in: app)
        let reveal = app.buttons["reveal"]
        XCTAssertTrue(reveal.waitForExistence(timeout: 30), app.debugDescription)
        app.buttons["whiteboard-toggle"].tap()
        let board = app.descendants(matching: .any).matching(identifier: "whiteboard").firstMatch
        XCTAssertTrue(board.waitForExistence(timeout: 20), app.debugDescription)
        func strokes() -> Int? {
            guard board.exists, let value = board.value as? String else { return nil }
            return value.components(separatedBy: CharacterSet.decimalDigits.inverted).compactMap(Int.init).first
        }
        func waitForStrokes(_ count: Int) {
            let done = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in strokes() == count }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [done], timeout: 20), .completed, app.debugDescription)
        }
        board.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.4)).press(forDuration: 0.1,
            thenDragTo: board.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.45)))
        waitForStrokes(1)
        board.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.6)).press(forDuration: 0.1,
            thenDragTo: board.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.65)))
        waitForStrokes(2)
        let undo = app.buttons["review-undo"]
        undo.tap()
        waitForStrokes(1)
        undo.tap()
        waitForStrokes(0)
        XCTAssertTrue(reveal.exists, "Undoing strokes must not leave the question side")

        guard waitForTestCardNoticeToClose(in: app) else { return }
        let menu = app.buttons["reviewer-menu"]
        menu.tap()
        let visibility = app.buttons["whiteboard-visibility"].firstMatch
        XCTAssertTrue(visibility.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertEqual(visibility.label, "手書きを隠す")
        visibility.tap()
        XCTAssertTrue(board.waitForNonExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(reveal.isHittable)

        app.terminate()
        app.launchArguments = []
        app.launch()
        XCTAssertTrue(deck.waitForExistence(timeout: 60), app.debugDescription)
        tapTestControl(app.buttons.matching(identifier: "deck-1"), in: app)
        XCTAssertTrue(reveal.waitForExistence(timeout: 30), app.debugDescription)
        XCTAssertFalse(board.exists, "Hidden whiteboard must stay hidden for this deck after relaunch")
        guard waitForTestCardNoticeToClose(in: app) else { return }
        menu.tap()
        XCTAssertTrue(visibility.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertEqual(visibility.label, "手書きを表示", "The deck must remember that its whiteboard is enabled")
        visibility.tap()
        XCTAssertTrue(board.waitForExistence(timeout: 20), app.debugDescription)
        app.buttons["whiteboard-toggle"].tap()
        XCTAssertTrue(board.waitForNonExistence(timeout: 10), app.debugDescription)
        menu.tap()
        XCTAssertFalse(app.buttons["whiteboard-visibility"].firstMatch.waitForExistence(timeout: 3), "Disabling removes the visibility option")
    }

    func testSwipeCanRevealAndAnswerThenUndo() {
        let app = makeApplication()
        app.launchArguments = ["--uitest-fixture"]
        app.launch()
        tapTestControl(app.buttons.matching(identifier: "deck-1"), in: app)
        let reveal = app.buttons.matching(identifier: "reveal")
        waitForTestControl(reveal, in: app)
        _ = waitForTestCardWebView(in: app)
        swipeTestCardHorizontal(in: app, left: true)
        let good = app.buttons.matching(identifier: "answer-2")
        waitForTestControl(good, in: app)
        swipeTestCardHorizontal(in: app, left: true)
        requireTestCondition("Left swipe answers the revealed card", in: app,
                             failureContext: { app.staticTexts["review-swipe-diagnostics"].label }) {
            good.count == 0
        }
        tapTestControl(app.buttons.matching(identifier: "review-undo"), in: app)
        waitForTestControl(reveal, in: app)
        XCTAssertEqual(app.alerts.count, 0)
    }

}

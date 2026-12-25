import XCTest

/// Taps which belong to the whole card, as upstream's double tap and taps with several fingers.
final class CardGestureFlowTests: TypographyTestSupport {
    func testDoubleTapAndTwoFingerTapRunTheirActions() {
        let app = makeApplication()
        app.launch()
        tapTestControl(app.buttons.matching(identifier: "collection-menu"), in: app)
        tapTestMenuAction(titles: ["設定"], in: app)
        let link = app.buttons.matching(identifier: "touch-settings-open")
        revealSettingsControl(link.element, in: app)
        tapTestControl(link, in: app)
        let form = app.collectionViews["touch-settings-form"]
        guard setTestSwitch(app.switches.matching(identifier: "touch-enabled"), enabled: true, in: app) else { return }
        for (gesture, action) in [("doubleTap", "ノートを編集"), ("twoFingerTap", "解答を表示")] {
            tapTestControl(app.buttons.matching(identifier: "touch-" + gesture), in: app, form: form)
            tapTestMenuAction(titles: [action], in: app)
        }
        capture("Actions of the whole card", in: app)
        let back = NSPredicate(format: "label MATCHES %@", ControlLabelMatch.pattern(["設定", "戻る", "Back"]))
        tapTestControl(app.navigationBars["タッチ領域の割り当て"].buttons.matching(back), in: app)
        waitForTestControl(app.navigationBars.matching(identifier: "設定"), in: app, purpose: .observation)
        tapTestControl(app.buttons.matching(identifier: "settings-save"), in: app)
        tapTestControl(app.buttons.matching(identifier: "deck-1"), in: app)
        waitForTestControl(app.buttons.matching(identifier: "reveal"), in: app)
        waitForTestControl(app.webViews.staticTexts.matching(identifier: "AnkiDroid API metadata verified"), in: app, purpose: .observation)
        // The middle of this card is empty.
        guard let web = waitForTestCardWebView(in: app) else { return }
        app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
            .withOffset(CGVector(dx: web.frame.midX - app.frame.minX, dy: web.frame.midY - app.frame.minY)).doubleTap()
        guard waitForTestControl(app.collectionViews.matching(identifier: "note-form"), in: app, purpose: .observation) != nil else { return }
        capture("Editor after a double tap", in: app)
        tapTestControl(app.buttons.matching(identifier: "note-close"), in: app)
        waitForTestControl(app.buttons.matching(identifier: "reveal"), in: app)
        guard let card = waitForTestCardWebView(in: app) else { return }
        card.twoFingerTap()
        waitForTestControl(app.buttons.matching(identifier: "answer-2"), in: app)
        capture("Answer after a tap with two fingers", in: app)
    }
}

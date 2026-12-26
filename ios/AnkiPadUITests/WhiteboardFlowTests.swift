import XCTest

/// Drawing with a finger, and what several fingers do meanwhile.
final class WhiteboardFlowTests: TypographyTestSupport {
    func testSeveralFingersScrollTheCardAndRunWhiteboardActions() {
        let app = makeApplication()
        // The card fills the screen at its normal size, so it scrolls at this one.
        app.launchArguments += ["-reviewZoom", "<real>3</real>"]
        app.launch()
        tapTestControl(app.buttons.matching(identifier: "collection-menu"), in: app)
        tapTestMenuAction(titles: ["設定"], in: app)
        let link = app.buttons.matching(identifier: "touch-settings-open")
        revealSettingsControl(link.element, in: app)
        tapTestControl(link, in: app)
        let form = app.collectionViews["touch-settings-form"]
        guard setTestSwitch(app.switches.matching(identifier: "touch-enabled"), enabled: true, in: app) else { return }
        for (picker, action) in [("touch-fourFingerTap", "解答を表示"), ("touch-whiteboard-twoFingerTap", "手書きを取り消す"), ("touch-whiteboard-threeFingerTap", "手書きを消去")] {
            tapTestControl(app.buttons.matching(identifier: picker), in: app, form: form)
            tapTestMenuAction(titles: [action], in: app)
        }
        capture("Actions while the whiteboard is shown", in: app)
        let back = NSPredicate(format: "label MATCHES %@", ControlLabelMatch.pattern(["設定", "戻る", "Back"]))
        tapTestControl(app.navigationBars["タッチ領域の割り当て"].buttons.matching(back), in: app)
        waitForTestControl(app.navigationBars.matching(identifier: "設定"), in: app, purpose: .observation)
        tapTestControl(app.buttons.matching(identifier: "settings-save"), in: app)
        guard let board = openWhiteboard(in: app) else { return }
        draw(from: CGVector(dx: 0.25, dy: 0.3), to: CGVector(dx: 0.6, dy: 0.35), on: board)
        guard waitForStrokes(1, in: app) else { return }
        draw(from: CGVector(dx: 0.25, dy: 0.6), to: CGVector(dx: 0.6, dy: 0.65), on: board)
        guard waitForStrokes(2, in: app) else { return }

        // Scrolling draws nothing and leaves the strokes where they are.
        let lines = app.webViews.staticTexts.matching(identifier: "MathJax typeset verified")
        guard let text = waitForTestControl(lines, in: app, purpose: .observation) else { return }
        let before = text.frame.minY
        XCTAssertLessThanOrEqual(text.frame.maxX, board.frame.maxX + 1, "An enlarged card wraps inside the screen")
        capture("Before scrolling with two fingers", in: app)
        guard dragTwoFingers(from: CGPoint(x: board.frame.midX, y: board.frame.minY + board.frame.height * 0.75),
                             by: CGVector(dx: 0, dy: -200)),
              requireTestCondition("Two fingers scroll the card under the whiteboard", in: app, failureContext: { "y \(before) -> \(text.frame.minY)" },
                                   condition: { text.frame.minY < before - 100 }) else { return }
        capture("After scrolling with two fingers", in: app)
        XCTAssertEqual(strokes(in: app), 2, "Two moving fingers must not draw")

        let middle = CGPoint(x: board.frame.midX, y: board.frame.midY)
        tapFingers(2, at: middle)
        guard waitForStrokes(1, in: app) else { return }
        XCTAssertTrue(app.buttons["reveal"].exists, "The whiteboard's action comes before the card's")
        tapFingers(3, at: middle)
        guard waitForStrokes(0, in: app) else { return }
        // Without an action for the whiteboard, the card's own action runs.
        tapFingers(4, at: middle)
        waitForTestControl(app.buttons.matching(identifier: "answer-2"), in: app)
        XCTAssertEqual(strokes(in: app), 0)
    }

    /// Upstream takes back everything one drag erased, and brings it away again.
    func testOneDragOfTheEraserIsUndoneAndRedoneAtOnce() {
        let app = makeApplication()
        app.launch()
        guard let board = openWhiteboard(in: app) else { return }
        for column in 0..<3 {
            let x = 0.3 + Double(column) * 0.15
            draw(from: CGVector(dx: x, dy: 0.35), to: CGVector(dx: x, dy: 0.6), on: board)
            guard waitForStrokes(column + 1, in: app) else { return }
        }
        tapTestControl(app.buttons.matching(identifier: "reviewer-menu"), in: app)
        tapTestMenuAction(titles: ["消しゴム"], in: app)
        draw(from: CGVector(dx: 0.2, dy: 0.47), to: CGVector(dx: 0.72, dy: 0.49), on: board)
        guard waitForStrokes(0, in: app) else { return }
        capture("Three strokes erased in one drag", in: app)
        tapTestControl(app.buttons.matching(identifier: "review-undo"), in: app)
        guard waitForStrokes(3, in: app) else { return }
        tapTestControl(app.buttons.matching(identifier: "reviewer-menu"), in: app)
        tapTestMenuAction(titles: ["手書きをやり直す"], in: app)
        guard waitForStrokes(0, in: app) else { return }
        capture("The same drag done again", in: app)
        // Opening a menu over the palette used to bring the keyboard up, on iPadOS 27.
        tapTestControl(app.buttons.matching(identifier: "reviewer-menu"), in: app)
        guard waitForTestControl(menuActions(titles: ["ペンの色・道具を隠す"], in: app), in: app, keyboard: .keep, purpose: .observation) != nil else { return }
        let typing = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in app.keys.count > 0 && app.keys.firstMatch.isHittable }, object: nil)
        typing.isInverted = true
        XCTAssertEqual(XCTWaiter.wait(for: [typing], timeout: 5), .completed, "The whiteboard is not a place to type")
        capture("A menu while drawing", in: app)
    }

    private func openWhiteboard(in app: XCUIApplication) -> XCUIElement? {
        tapTestControl(app.buttons.matching(identifier: "deck-1"), in: app)
        guard waitForTestControl(app.buttons.matching(identifier: "reveal"), in: app) != nil, waitForTestCardNoticeToClose(in: app) else { return nil }
        tapTestControl(app.buttons.matching(identifier: "whiteboard-toggle"), in: app)
        return waitForTestControl(board(in: app), in: app, purpose: .observation)
    }
    private func board(in app: XCUIApplication) -> XCUIElementQuery { app.descendants(matching: .any).matching(identifier: "whiteboard") }
    private func draw(from start: CGVector, to end: CGVector, on board: XCUIElement) {
        board.coordinate(withNormalizedOffset: start).press(forDuration: 0.1, thenDragTo: board.coordinate(withNormalizedOffset: end))
    }
    private func strokes(in app: XCUIApplication) -> Int? {
        let boards = board(in: app)
        guard boards.count == 1, let value = boards.element.value as? String else { return nil }
        return value.components(separatedBy: CharacterSet.decimalDigits.inverted).compactMap(Int.init).first
    }
    private func waitForStrokes(_ count: Int, in app: XCUIApplication) -> Bool {
        requireTestCondition("The whiteboard has \(count) strokes", in: app, failureContext: { "strokes: " + String(describing: self.strokes(in: app)) }) {
            self.strokes(in: app) == count
        }
    }
}

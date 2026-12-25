import XCTest

final class MotionFlowTests: StudyFlowTestSupport {
    func testMotionSettingPersistsCancelsAndControlsNativePresentation() {
        let app = makeApplication()
        app.launchArguments = []
        app.launch()
        XCTAssertTrue(app.buttons["add-note"].waitForExistence(timeout: 30)); tapTestControl(app.buttons.matching(identifier: "add-note"), in: app)
        let front = app.textViews["note-field-0"]
        XCTAssertTrue(front.waitForExistence(timeout: 20)); front.tap()
        front.typeText("""
        <button style="min-height:48px;padding:12px" id="motion-dialog">Check motion dialog</button><div id="motion-result" aria-live="polite"></div><script>document.getElementById('motion-dialog').onclick=()=>{alert('Motion transition check');document.getElementById('motion-result').textContent='Motion dialog returned';};</script>
        """)
        app.buttons["note-save"].tap()
        XCTAssertTrue(app.staticTexts["note-added"].waitForExistence(timeout: 30)); app.buttons["note-close"].tap()
        let probe = app.otherElements["motion-transaction"]
        func observation(_ fragment: String) {
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND value CONTAINS %@", fragment), object: probe)
            XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 20), .completed, "Observed: \(String(describing: probe.value))\n" + app.debugDescription)
        }
        func settings() {
            XCTAssertTrue(app.buttons["collection-menu"].waitForExistence(timeout: 30))
            tapTestControl(app.buttons.matching(identifier: "collection-menu"), in: app); tapTestMenuAction(titles: ["設定"], in: app)
        }
        func animationToggleQuery() -> XCUIElementQuery {
            let outer = app.switches.matching(identifier: "remove-app-animations")
            revealSettingsControl(app.switches["remove-app-animations"], in: app)
            return outer
        }
        func animationToggleValue() -> String? {
            readTestSwitchValue(animationToggleQuery(), in: app)
        }
        func setReduced(_ reduced: Bool) {
            XCTAssertTrue(setTestSwitch(animationToggleQuery(), enabled: reduced, in: app))
        }
        func save() {
            app.buttons["settings-save"].tap()
            XCTAssertTrue(app.navigationBars["設定"].waitForNonExistence(timeout: 30))
        }
        func checkDialog(animated: Bool) {
            tapTestControl(app.buttons.matching(identifier: "deck-1"), in: app)
            guard let web = waitForTestCardWebView(in: app, purpose: .observation) else { return }
            guard let button = waitForTestControl(
                web.buttons.matching(NSPredicate(format: "label == %@", "Check motion dialog")),
                in: app, timeout: 60
            ) else { return }
            tapScreenFrame(button, in: app)
            guard requireTestCondition("Motion transition alert appears", in: app, timeout: 30, condition: {
                app.alerts.staticTexts["Motion transition check"].exists
            }) else { return }
            app.alerts.buttons["OK"].tap()
            guard waitForTestControl(
                web.staticTexts.matching(NSPredicate(format: "label == %@", "Motion dialog returned")),
                in: app, timeout: 30, purpose: .observation
            ) != nil else { return }
            observation("presentation=" + (animated ? "animated" : "none"))
            tapTestControl(app.navigationBars.buttons.matching(NSPredicate(format: "label == %@", "デッキ")), in: app)
        }
        // System Reduce Motion is observed, never overridden by this test.
        observation("system=normal")
        observation("transaction=normal")
        checkDialog(animated: true)
        settings(); setReduced(true)
        app.navigationBars["設定"].buttons["キャンセル"].tap()
        observation("transaction=normal")
        settings(); XCTAssertEqual(animationToggleValue(), "0", "Cancelling must not save")
        setReduced(true); save()
        app.terminate(); app.launch()
        XCTAssertTrue(app.buttons["deck-1"].waitForExistence(timeout: 30))
        observation("transaction=disabled;animation=none")
        checkDialog(animated: false)
        settings(); XCTAssertEqual(animationToggleValue(), "1", "Saved choice must survive relaunch")
        setReduced(false); save()
        // The last update can be the settings dismissal under the previous
        // transaction. Check the current policy and an actual new presentation.
        observation("policy=normal")
        checkDialog(animated: true)
        app.terminate(); app.launch()
        XCTAssertTrue(app.buttons["deck-1"].waitForExistence(timeout: 30))
        observation("policy=normal;transaction=normal")
        settings()
        let appearance = app.buttons["app-theme-mode"]
        revealSettingsControl(appearance, in: app); appearance.tap(); app.buttons["ライト"].firstMatch.tap()
        let day = app.buttons["day-theme"]
        revealSettingsControl(day, in: app); day.tap(); app.buttons["E Ink"].tap(); save()
        observation("transaction=disabled;animation=none")
        checkDialog(animated: false)
        XCTAssertEqual(app.alerts.count, 0)
    }
}

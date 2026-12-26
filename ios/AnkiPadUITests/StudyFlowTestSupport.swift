import XCTest

class StudyFlowTestSupport: XCTestCase {
    override func setUpWithError() throws {
        try super.setUpWithError()
        continueAfterFailure = false
    }

    private var launchedApplications: [XCUIApplication] = []

    override func tearDownWithError() throws {
        // Release WebKit/audio/keyboard activity before the next case starts.
        for app in launchedApplications where app.state != .notRunning { app.terminate() }
        launchedApplications.removeAll()
        if XCUIDevice.shared.orientation != .portrait { XCUIDevice.shared.orientation = .portrait }
        try super.tearDownWithError()
    }

    func reminderFailureContext(_ app: XCUIApplication) -> String {
        let state = app.staticTexts["reminder-native-schedule"]
        let phase = app.staticTexts["reminder-save-state"]
        return "OS schedule: " + (state.exists ? String(describing: state.value) : "missing")
            + "\nSave phase: " + (phase.exists ? String(describing: phase.value) : "missing")
            + "\n" + app.debugDescription
    }

    func waitUntilHittable(_ element: XCUIElement, timeout: TimeInterval = 30) {
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND hittable == true"), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: timeout), .completed)
    }

    /// WebKit exports multiple nested WebView AX wrappers for one card. Resolve
    /// the unique native host's direct WebView, rather than selecting a wrapper
    /// by index or treating all descendants as independent card surfaces.
    func waitForTestCardWebView(in app: XCUIApplication, purpose: TestControlPurpose = .action,
                                timeout: TimeInterval = 60) -> XCUIElement? {
        let roots = app.descendants(matching: .other).children(matching: .webView)
        return waitForTestControl(roots, in: app, timeout: timeout, purpose: purpose)
    }

    func tapScreenFrame(_ element: XCUIElement, in app: XCUIApplication,
                        normalizedOffset: CGVector = CGVector(dx: 0.5, dy: 0.5)) {
        waitUntilHittable(element)
        let frame = element.frame, origin = app.frame.origin
        guard normalizedOffset.dx.isFinite, normalizedOffset.dy.isFinite,
              (0...1).contains(normalizedOffset.dx), (0...1).contains(normalizedOffset.dy) else {
            XCTFail("Screen-frame tap needs a normalized point inside the resolved element"); return
        }
        let point = CGPoint(x: frame.minX + frame.width * normalizedOffset.dx,
                            y: frame.minY + frame.height * normalizedOffset.dy)
        guard app.frame.contains(point) else {
            XCTFail("Resolved screen-frame tap point is outside the application"); return
        }
        print("Screen-frame tap: element=\(frame) point=\(point)")
        // WebKit can add its content offset again to element-relative taps.
        // Anchor at the native app instead of using the Web accessibility node.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
            .withOffset(CGVector(dx: point.x - origin.x, dy: point.y - origin.y)).tap()
    }

    /// The fixture card shows a notice for its first twelve seconds. It lies above the lower part of the card and takes
    /// a tap there (51925144013). When it goes, the rows of an open menu are rebuilt, and XCTest fails instead of
    /// answering when the row it was asked about is gone by then (51890546732, 51936137804).
    @discardableResult
    func waitForTestCardNoticeToClose(in app: XCUIApplication) -> Bool {
        let notice = app.staticTexts.matching(identifier: "card-script-toast")
        return requireTestCondition("The card's notice has closed", in: app) { notice.count == 0 }
    }

    /// Taps the card itself, not a control on it.
    @discardableResult
    func tapTestCard(in app: XCUIApplication, normalizedOffset: CGVector) -> Bool {
        guard waitForTestCardNoticeToClose(in: app), let web = waitForTestCardWebView(in: app) else { return false }
        tapScreenFrame(web, in: app, normalizedOffset: normalizedOffset)
        return true
    }

    /// Perform a controlled horizontal drag across the card WebView so high-load
    /// simulator scheduling cannot compress the gesture below minimumDistance.
    func swipeTestCardHorizontal(in app: XCUIApplication, left: Bool = true) {
        guard let web = waitForTestCardWebView(in: app) else { return }
        let bounds = web.frame.intersection(app.frame)
        guard bounds.width > 200, bounds.height > 120 else {
            controlFailure(app.descendants(matching: .other).children(matching: .webView), in: app,
                           reason: "Card web view lacks horizontal swipe area")
            return
        }
        let start = CGPoint(x: bounds.minX + bounds.width * (left ? 0.80 : 0.20), y: bounds.midY)
        let end = CGPoint(x: bounds.minX + bounds.width * (left ? 0.20 : 0.80), y: bounds.midY)
        let origin = app.frame.origin
        XCTContext.runActivity(named: "Swipe card web view from \(start) to \(end)") { _ in
            app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
                .withOffset(CGVector(dx: start.x - origin.x, dy: start.y - origin.y))
                .press(forDuration: 0.08,
                       thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
                        .withOffset(CGVector(dx: end.x - origin.x, dy: end.y - origin.y)),
                       withVelocity: .slow, thenHoldForDuration: 0.05)
        }
    }

    /// A semantic transition needs the same terminal-state evidence as a
    /// control lookup. A waiter timeout alone is not its current-state verdict.
    @discardableResult
    func requireTestCondition(_ description: String, in app: XCUIApplication, timeout: TimeInterval = 30,
                              failureContext: (() -> String)? = nil,
                              condition: @escaping () -> Bool) -> Bool {
        if condition() { return true }
        let expected = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in condition() }, object: nil)
        let result = XCTWaiter.wait(for: [expected], timeout: timeout)
        if result == .completed || condition() { return true }
        XCTContext.runActivity(named: "Required UI state failed: " + description) { activity in
            // AX may itself be the failing service; retain the screen first.
            let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            screenshot.name = "Terminal state for " + description; screenshot.lifetime = .keepAlways
            activity.add(screenshot)
            let hierarchy = XCTAttachment(string: "Application state: \(app.state)\n" + app.debugDescription
                + (failureContext.map { "\nAdditional process evidence:\n" + $0() } ?? ""))
            hierarchy.name = "Terminal hierarchy for " + description; hierarchy.lifetime = .keepAlways
            activity.add(hierarchy)
        }
        XCTFail("Required UI state did not arrive: " + description)
        return false
    }

    /// Permission can arrive after the native save has begun. Observe the OS
    /// prompt and the app outcome together, rather than probing permission once
    /// and then waiting only for a transition blocked by that prompt.
    func completeTestReminderSave(in app: XCUIApplication) {
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = system.alerts.buttons.matching(NSPredicate(format: "label IN %@", ["Allow", "許可"]))
        let form = app.collectionViews["reminder-form"], list = app.collectionViews["reminder-list"]
        guard requireTestCondition("Reminder permission prompt or save outcome", in: app,
                                   failureContext: { system.debugDescription }, condition: {
            allow.count > 0 || app.alerts.count > 0
                || (!form.exists && list.exists)
        }) else { return }
        if allow.count > 0 {
            tapTestControl(allow, in: system, keyboard: .keep)
        }
        guard requireTestCondition("Reminder save outcome after authorization", in: app,
                                   failureContext: { system.debugDescription }, condition: {
            app.alerts.count > 0 || (!form.exists && list.exists)
        }) else { return }
        XCTAssertEqual(app.alerts.count, 0, reminderFailureContext(app))
        XCTAssertFalse(form.exists, reminderFailureContext(app))
        XCTAssertTrue(list.exists, reminderFailureContext(app))
        // The list of reminders is one level below the settings.
        tapTestControl(app.navigationBars["学習リマインダー"].buttons.matching(NSPredicate(format: "label == %@", "設定")), in: app)
        requireTestCondition("Settings are foreground after leaving reminders", in: app) {
            !list.exists && app.navigationBars["設定"].exists
        }
    }

    /// The settings link opens the list. Edit its only reminder, or add the first one.
    func openTestReminderForm(in app: XCUIApplication) {
        let list = app.collectionViews["reminder-list"], form = app.collectionViews["reminder-form"]
        let rows = list.buttons.matching(identifier: "reminder-row-0"), add = list.buttons.matching(identifier: "reminder-add")
        guard requireTestCondition("Reminder list is foreground", in: app, condition: { list.isHittable && add.count == 1 && add.element.isEnabled }) else { return }
        tapTestControl(rows.count == 1 ? rows : add, in: app)
        requireTestCondition("Reminder form is foreground", in: app) { form.isHittable }
    }

    enum TestKeyboardPolicy { case keep, dismiss }
    enum TestControlPurpose { case action, observation }

    private func controlFailure(_ query: XCUIElementQuery, in app: XCUIApplication, reason: String) {
        var evidence = reason
        XCTContext.runActivity(named: "Control prerequisite failed") { activity in
            let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); screenshot.lifetime = .keepAlways
            activity.add(screenshot)
            let matches = query.allElementsBoundByIndex.prefix(12).map {
                "id=\($0.identifier) label=\($0.label) frame=\($0.frame) enabled=\($0.isEnabled) hittable=\($0.isHittable)"
            }.joined(separator: "\n")
            evidence = reason + "\nApplication state: \(app.state)\n" + query.debugDescription + "\n" + matches + "\n" + app.debugDescription
            let hierarchy = XCTAttachment(string: evidence); hierarchy.name = "Hierarchy and target frames"; hierarchy.lifetime = .keepAlways
            activity.add(hierarchy)
        }
        XCTFail(evidence)
    }

    @discardableResult
    func dismissTestKeyboard(in app: XCUIApplication) -> Bool {
        let hide = app.buttons.matching(NSPredicate(format: "label IN %@", ["Hide keyboard", "キーボードを隠す"]))
        func hittableHideButtons() -> [XCUIElement] {
            let count = hide.count
            guard count > 0 else { return [] }
            if count == 1 {
                let candidate = hide.element(boundBy: 0)
                return candidate.isHittable ? [candidate] : []
            }
            return hide.allElementsBoundByIndex.filter { $0.isHittable }
        }
        func visible(hittableHide: [XCUIElement]? = nil) -> Bool {
            let buttons = hittableHide ?? hittableHideButtons()
            if !buttons.isEmpty { return true }
            // iPadOS 27 can retain a Keyboard at (inf, inf, 0, 0).
            // Asking that container for isHittable raises an XCTest failure
            // instead of returning false (42753168312). Observe actual keys
            // or its native dismiss button, without hit-testing the container,
            // iterating all offscreen keys, or racing a separate exists/frame
            // read against its dismissal.
            return app.keys.count > 0 && app.keys.firstMatch.isHittable
        }
        let initialButtons = hittableHideButtons()
        guard visible(hittableHide: initialButtons) else { return true }
        guard app.alerts.count == 0 else {
            // A keyboard action is outside a native alert. XCTest can treat
            // that intended alert as an interruption and cancel its edits.
            // Input and alert actions must preserve this foreground keyboard.
            controlFailure(hide, in: app, reason: "Cannot dismiss the keyboard outside a foreground alert; use the input/alert keep policy")
            return false
        }
        var buttons = initialButtons
        if buttons.count != 1 {
            let settled = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                let current = hittableHideButtons()
                return current.count == 1 || !visible(hittableHide: current)
            }, object: nil)
            // AX evaluation can itself outlast the observer deadline. A timeout
            // is not proof that the keyboard/control is still in that old state.
            // Recheck the same required postcondition before failing or acting.
            _ = XCTWaiter.wait(for: [settled], timeout: 10)
            buttons = hittableHideButtons()
            if !visible(hittableHide: buttons) { return true }
        }
        guard buttons.count == 1 else {
            controlFailure(hide, in: app, reason: "Cannot uniquely dismiss the keyboard before a control action")
            return false
        }
        // A stalled simulator can hold this key for over a second (51767151620);
        // the system treats that as a long press and keeps the keyboard. Only
        // that observed, unchanged state is pressed again, and only once.
        for press in 0..<2 {
            buttons[0].tap()
            if !visible() { return true }
            let closed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in !visible() }, object: nil)
            let closedResult = XCTWaiter.wait(for: [closed], timeout: 10)
            if closedResult == .completed || !visible() { return true }
            buttons = hittableHideButtons()
            guard press == 0, buttons.count == 1 else { break }
            print("Hide keyboard: the first press left the keyboard open")
        }
        controlFailure(hide, in: app, reason: "Keyboard did not close")
        return false
    }

    /// New control actions resolve a typed, unique query, handle the keyboard,
    /// reveal lazy rows when requested, and wait for actual hit testing. Failure
    /// records the hierarchy, screen and target coordinates before any retry.
    /// Only optional transient prompts may supply an explicit alreadySatisfied
    /// postcondition. Required controls never skip their readiness checks.
    @discardableResult
    func tapTestControl(_ query: XCUIElementQuery, in app: XCUIApplication, form: XCUIElement? = nil,
                        keyboard: TestKeyboardPolicy = .dismiss, alreadySatisfied: (() -> Bool)? = nil,
                        searchUpward: Bool = true) -> XCUIElement? {
        guard let element = waitForTestControl(query, in: app, form: form, keyboard: keyboard,
                                               alreadySatisfied: alreadySatisfied, searchUpward: searchUpward) else { return nil }
        XCTContext.runActivity(named: "Tap native control: " + element.identifier + " " + String(describing: element.frame)) { _ in
            element.tap()
        }
        return element
    }

    /// Wait for the prior simulator process to finish tearing down before
    /// relaunching so SpringBoard accessibility injection is not raced.
    func relaunchTestApplication(_ app: XCUIApplication, arguments: [String]? = nil) {
        if app.state != .notRunning {
            app.terminate()
            _ = app.wait(for: .notRunning, timeout: 20)
        }
        if let arguments {
            app.launchArguments = arguments
        }
        app.launch()
    }

    /// Native alerts/confirmation sheets can export a Button containing a second Button with the
    /// same identifier/frame. In the observed action row, only the outer action
    /// is a direct child of an Other container; containing() includes self and
    /// does not disambiguate these wrappers. Preserve strict unique readiness.
    @discardableResult
    func tapTestAlertAction(_ identifier: String, in alert: XCUIElementQuery, application: XCUIApplication) -> XCUIElement? {
        let actions = alert.descendants(matching: .other).children(matching: .button).matching(identifier: identifier)
        return tapTestControl(actions, in: application, keyboard: .keep)
    }

    @discardableResult
    func tapTestAlertAction(titles: [String], in alert: XCUIElementQuery, application: XCUIApplication) -> XCUIElement? {
        tapTestControl(alertActions(titles: titles, in: alert), in: application, keyboard: .keep)
    }

    /// Disabled native alert actions still need unique passive observation.
    /// Use the same foreground wrapper resolution for reads and activation.
    func alertActions(titles: [String], in alert: XCUIElementQuery) -> XCUIElementQuery {
        alert.descendants(matching: .other).children(matching: .button)
            .matching(NSPredicate(format: "label MATCHES %@", ControlLabelMatch.pattern(titles)))
    }

    /// iPad confirmation popovers can omit their Cancel row. Their frontmost
    /// native dismissal region consumes an outside touch without choosing an action.
    @discardableResult
    func dismissTestPopover(in app: XCUIApplication) -> Bool {
        guard let popover = waitForTestControl(app.popovers, in: app, keyboard: .keep,
                                               purpose: .observation) else { return false }
        let screen = app.frame
        let regions = app.otherElements.matching(identifier: "PopoverDismissRegion")
        let visibleRegions = {
            regions.allElementsBoundByIndex.filter { $0.isHittable && $0.frame == screen }
        }
        guard requireTestCondition("One frontmost native popover dismissal region", in: app,
                                   condition: { visibleRegions().count == 1 }) else { return false }
        guard visibleRegions().count == 1 else {
            controlFailure(regions, in: app, reason: "Popover dismissal region changed before input")
            return false
        }
        let excluded = popover.frame.insetBy(dx: -16, dy: -16)
        let points = [CGPoint(x: screen.midX, y: screen.maxY - 44),
                      CGPoint(x: screen.minX + 44, y: screen.midY),
                      CGPoint(x: screen.maxX - 44, y: screen.midY),
                      CGPoint(x: screen.midX, y: screen.minY + 44)]
        guard let point = points.first(where: { screen.contains($0) && !excluded.contains($0) }) else {
            controlFailure(regions, in: app, reason: "No safe dismissal point outside the actual popover")
            return false
        }
        XCTContext.runActivity(named: "Dismiss native popover outside \(excluded) at \(point)") { _ in
            app.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: point.x - screen.minX, dy: point.y - screen.minY)).tap()
        }
        return requireTestCondition("Native popover dismissed without selecting an action", in: app) {
            app.popovers.count == 0
        }
    }

    /// Native submenu cells can omit the source accessibility identifier.
    /// Match the full observed title within actual menu cell buttons, retaining
    /// the shared one-match/actionable checks instead of choosing the first.
    func menuActions(titles: [String], in app: XCUIApplication) -> XCUIElementQuery {
        app.collectionViews.children(matching: .cell).children(matching: .button)
            .matching(NSPredicate(format: "label MATCHES %@", ControlLabelMatch.pattern(titles)))
    }

    @discardableResult
    func tapTestMenuAction(titles: [String], in app: XCUIApplication) -> XCUIElement? {
        let actions = menuActions(titles: titles, in: app)
        func visible(_ row: XCUIElement) -> Bool {
            let frame = row.frame
            return !frame.isEmpty && app.frame.contains(CGPoint(x: frame.midX, y: frame.midY)) && row.isHittable
        }
        guard waitForTestCardNoticeToClose(in: app),
              requireTestCondition("One native menu action for \(titles)", in: app,
                                   condition: { actions.count == 1 && !actions.element.frame.isEmpty }) else { return nil }
        if !visible(actions.element) {
            let containers = app.collectionViews.allElementsBoundByIndex.filter {
                $0.children(matching: .cell).children(matching: .button)
                    .matching(NSPredicate(format: "label MATCHES %@", ControlLabelMatch.pattern(titles))).count == 1
            }
            guard containers.count == 1 else {
                controlFailure(actions, in: app, reason: "Cannot uniquely resolve the menu's scrolling collection")
                return nil
            }
            let menu = containers[0]
            for _ in 0..<8 {
                guard actions.count == 1 else {
                    controlFailure(actions, in: app, reason: "Menu action changed during scrolling")
                    return nil
                }
                if visible(actions.element) { break }
                // Menu CollectionView frames can extend below the clipped
                // popover. Derive the gesture from actual visible rows.
                let rows = menu.children(matching: .cell).children(matching: .button)
                    .allElementsBoundByIndex.filter(visible).map(\.frame).sorted { $0.midY < $1.midY }
                guard rows.count >= 4 else {
                    controlFailure(actions, in: app, reason: "Menu has no unambiguous visible scrolling area")
                    return nil
                }
                // AX can call a partially clipped edge row hittable even
                // when its centre falls outside the popover. Stay one row
                // inside both edges for the entire scrolling gesture.
                let top = rows[1], bottom = rows[rows.count - 2]
                let scrollDown = actions.element.frame.midY > bottom.midY
                let start = scrollDown ? bottom : top
                let end = scrollDown ? top : bottom
                let origin = app.coordinate(withNormalizedOffset: .zero)
                origin.withOffset(CGVector(dx: start.midX - app.frame.minX, dy: start.midY - app.frame.minY))
                    .press(forDuration: 0.1, thenDragTo: origin.withOffset(CGVector(dx: end.midX - app.frame.minX, dy: end.midY - app.frame.minY)),
                           withVelocity: .slow, thenHoldForDuration: 0.2)
            }
        }
        return tapTestControl(actions, in: app, keyboard: .keep)
    }

    /// SwiftUI can export a labelled full-row Switch wrapping the native
    /// thumb. Resolve its unique direct Switch child via bulk snapshot
    /// (`children(matching: .switch)` + `waitForTestControl`) for both reads
    /// and writes; avoid chained child-switch firstMatch queries which force
    /// XCTest into lazy node-by-node AX faulting (`XCTFilteringTransformerIterator`)
    /// across large SwiftUI Forms.
    private func resolveTestSwitchQuery(_ query: XCUIElementQuery, in app: XCUIApplication) -> XCUIElementQuery? {
        guard waitForTestControl(query, in: app, purpose: .observation) != nil else { return nil }
        let children = query.children(matching: .switch)
        return children.count > 0 ? children : query
    }

    func readTestSwitchValue(_ query: XCUIElementQuery, in app: XCUIApplication) -> String? {
        guard let native = resolveTestSwitchQuery(query, in: app),
              let control = waitForTestControl(native, in: app, purpose: .observation) else { return nil }
        let value = control.value as? String ?? ""
        guard ["0", "1"].contains(value) else {
            controlFailure(native, in: app, reason: "Switch does not expose an on/off value")
            return nil
        }
        return value
    }

    /// SwiftUI can export a labelled full-row Switch wrapping the native
    /// thumb. Activate its unique direct Switch child, not the row's centre.
    @discardableResult
    func setTestSwitch(_ query: XCUIElementQuery, enabled: Bool, in app: XCUIApplication,
                       failureContext: (() -> String)? = nil) -> Bool {
        guard let native = resolveTestSwitchQuery(query, in: app),
              let control = waitForTestControl(native, in: app) else { return false }
        let desired = enabled ? "1" : "0"
        guard ["0", "1"].contains(control.value as? String ?? "") else {
            controlFailure(native, in: app, reason: "Switch does not expose an on/off value"); return false
        }
        if control.value as? String != desired {
            guard let target = waitForTestControl(native, in: app) else { return false }
            // Observed native lens recognition needs a 10ms timer. Under
            // 5-runner CI CPU contention, phase=0 delivery took 66ms and
            // compressed a 150ms hold to 54ms of RunLoop time before phase=3,
            // failing UILongPressGestureRecognizer before its timer fired.
            // Use 300ms, safely below the observed 500ms cell context-menu threshold.
            XCTContext.runActivity(named: "Press native switch for 300ms: " + String(describing: target.frame)) { _ in
                target.press(forDuration: 0.30)
            }
        }
        let reached: () -> Bool = {
            native.count == 1 && native.element(boundBy: 0).value as? String == desired
        }
        if !reached() {
            let changed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in reached() }, object: nil)
            let result = XCTWaiter.wait(for: [changed], timeout: 10)
            guard result == .completed || reached() else {
                controlFailure(native, in: app, reason: "Native switch did not reach the requested state\n" + (failureContext?() ?? "")); return false
            }
        }
        return true
    }

    /// Native empty fields may export their placeholder as value. Prove the
    /// initial content by inserting a sentinel and checking the entire result;
    /// accepting value == placeholder alone would also accept literal content.
    @discardableResult
    func typeInEmptyTestField(_ query: XCUIElementQuery, text: String, in app: XCUIApplication,
                              form: XCUIElement? = nil) -> XCUIElement? {
        guard !text.isEmpty, let field = tapTestControl(query, in: app, form: form, keyboard: app.alerts.count == 0 ? .dismiss : .keep) else { return nil }
        let value = field.value as? String
        guard value == "" || (field.placeholderValue != nil && value == field.placeholderValue) else {
            controlFailure(query, in: app, reason: "Expected an empty field before inserting test text"); return nil
        }
        field.typeText(text)
        guard requireTestCondition("Inserted field text reaches the complete expected value", in: app, condition: {
            query.count == 1 && query.element.value as? String == text
        }) else { return nil }
        return query.element
    }

    /// Replacement starts from known content and verifies the entire result;
    /// native placeholder or duplicate fields must not be treated as data.
    @discardableResult
    func replaceTestField(_ query: XCUIElementQuery, expected: String, with text: String, in app: XCUIApplication,
                          form: XCUIElement? = nil) -> XCUIElement? {
        let editingAlert = app.alerts.count == 1
        guard var field = tapTestControl(query, in: app, form: form, keyboard: app.alerts.count == 0 ? .dismiss : .keep) else { return nil }
        guard field.value as? String == expected else {
            controlFailure(query, in: app, reason: "Field did not contain the expected replacement source"); return nil
        }
        // XCTest completing a key event is not proof that UIKit selected
        // the text. Observe the real focused storage before inserting anything;
        // a missing/partial selection must fail instead of appending test data.
        let observesSelection = field.elementType == .textField || field.elementType == .searchField
        let probe = app.staticTexts.matching(identifier: "incoming-native-state")
        var latestNativeInput = ""
        func nativeInput() -> (identity: String, length: Int, selection: Int, caret: Int)? {
            guard probe.count == 1, let state = probe.element.value as? String else { return nil }
            latestNativeInput = state
            let inputs = state.split(separator: "\n").filter { $0.hasPrefix("textInput:class=") }
            guard inputs.count == 1 else { return nil }
            let parts = inputs[0].split(separator: ";")
            func value(_ prefix: String) -> String? {
                parts.first(where: { $0.hasPrefix(prefix) }).map { String($0.dropFirst(prefix.count)) }
            }
            guard let identity = value("id="), let length = value("length=").flatMap(Int.init),
                  let selection = value("selection=").flatMap(Int.init),
                  let caret = value("caret=").flatMap(Int.init) else { return nil }
            return (identity, length, selection, caret)
        }
        var focusedIdentity: String?
        var initialInput: (identity: String, length: Int, selection: Int, caret: Int)?
        if observesSelection {
            guard requireTestCondition("Replacement source owns the native text input", in: app,
                failureContext: { latestNativeInput }, condition: {
                    guard let input = nativeInput(), input.length == expected.utf16.count else { return false }
                    focusedIdentity = input.identity
                    initialInput = input
                    return true
                }) else { return nil }
        }
        func captureFieldInput(_ stage: String) {
            guard app.launchArguments.contains("--uitest-browser-input-trace") else { return }
            let native = app.staticTexts.matching(identifier: "incoming-native-state")
            let state = native.count == 1 ? String(describing: native.element.value) : "Native input state unavailable"
            let evidence = XCTAttachment(string: state + "\n" + app.debugDescription)
            evidence.name = "Field replacement " + stage; evidence.lifetime = .keepAlways; add(evidence)
            let screen = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            screen.name = "Field replacement " + stage; screen.lifetime = .keepAlways; add(screen)
        }
        captureFieldInput("before clearing")
        if !expected.isEmpty {
            if field.elementType == .searchField {
                // UISearchTextField Clear reliably empties the entire value while preserving focus;
                // UIKit/SwiftUI key-chord Select All fails after app.terminate() on subsequent cases.
                let clear = query.buttons.matching(NSPredicate(format: "label IN %@", ["Clear text", "テキストを消去"]))
                let clearButton = clear.element(boundBy: 0)
                guard requireTestCondition("Search field clear button is actionable", in: app, timeout: 60,
                    failureContext: { latestNativeInput }, condition: {
                        clear.count == 1 && clearButton.isHittable
                    }) else { return nil }
                clearButton.tap()
                captureFieldInput("after clearing")
                guard requireTestCondition("Search field clears complete replacement source", in: app,
                    failureContext: { latestNativeInput }, condition: {
                        if let input = nativeInput() {
                            return input.identity == focusedIdentity && input.length == 0
                        }
                        guard query.count == 1 else { return false }
                        let current = query.element
                        let value = current.value as? String
                        let empty = value == "" || (current.placeholderValue != nil && value == current.placeholderValue)
                        return empty && clear.count == 0
                    }) else { return nil }
                if !text.isEmpty {
                    if nativeInput()?.length != 0 {
                        guard let refocused = tapTestControl(query, in: app, form: form, keyboard: .keep) else { return nil }
                        field = refocused
                        guard requireTestCondition("Cleared search field owns the native text input", in: app,
                            failureContext: { latestNativeInput }, condition: {
                                guard let input = nativeInput() else { return false }
                                return input.length == 0
                            }) else { return nil }
                    } else {
                        field = query.element
                    }
                } else {
                    field = query.element
                }
            } else if observesSelection {
                if let initial = initialInput, !(initial.selection == 0 && initial.caret == expected.utf16.count) {
                    field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
                }
                guard requireTestCondition("Text field caret reaches end of replacement source", in: app,
                    failureContext: { latestNativeInput }, condition: {
                        guard let input = nativeInput() else { return false }
                        return input.identity == focusedIdentity && input.length == expected.utf16.count
                            && input.selection == 0 && input.caret == expected.utf16.count
                    }) else { return nil }
                if editingAlert {
                    guard let focused = waitForTestControl(query, in: app, keyboard: .keep) else { return nil }
                    guard focused.value as? String == expected else {
                        controlFailure(query, in: app, reason: "Alert replacement source changed before clearing"); return nil
                    }
                    field = focused
                }
                field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: expected.count))
                captureFieldInput("after clearing")
                guard requireTestCondition("Text field clears complete replacement source", in: app,
                    failureContext: { latestNativeInput }, condition: {
                        guard let input = nativeInput() else { return false }
                        return input.identity == focusedIdentity && input.length == 0
                    }) else { return nil }
                if editingAlert {
                    guard let cleared = waitForTestControl(query, in: app, keyboard: .keep) else { return nil }
                    field = cleared
                }
            } else {
                field.typeKey("a", modifierFlags: .command)
                captureFieldInput("after selection")
                if editingAlert {
                    guard let selected = waitForTestControl(query, in: app, keyboard: .keep) else { return nil }
                    guard selected.value as? String == expected else {
                        controlFailure(query, in: app, reason: "Alert replacement source changed during selection"); return nil
                    }
                    field = selected
                }
            }
        }
        if !text.isEmpty { field.typeText(text) }
        guard requireTestCondition("Replacement field text reaches the complete expected value", in: app, condition: {
            query.count == 1 && query.element.value as? String == text
        }) else { return nil }
        return query.element
    }

    /// Evaluates enabled and hittable only after confirming finite bounds inside the host frame,
    /// avoiding XCTest crashes when WebKit or share-sheet containers briefly report invalid frames.
    func isTestElementActionable(_ element: XCUIElement, in app: XCUIApplication) -> Bool {
        let frame = element.frame
        guard frame.minX.isFinite, frame.minY.isFinite, frame.width.isFinite, frame.height.isFinite else { return false }
        let visible = frame.intersection(app.frame)
        guard !visible.isNull, visible.width > 0, visible.height > 0 else { return false }
        return element.isEnabled && element.isHittable
    }

    /// Readiness is also required before reading a value: remote widgets can
    /// expose both placeholder/redaction and live nodes with the same ID.
    @discardableResult
    func waitForTestControl(_ query: XCUIElementQuery, in app: XCUIApplication, form: XCUIElement? = nil,
                            keyboard: TestKeyboardPolicy = .dismiss, alreadySatisfied: (() -> Bool)? = nil,
                            timeout: TimeInterval = 20, purpose: TestControlPurpose = .action,
                            searchUpward: Bool = true) -> XCUIElement? {
        if alreadySatisfied?() == true { return nil }
        if case .dismiss = keyboard, !dismissTestKeyboard(in: app) { return nil }
        if let form {
            revealFormControl(matching: query, in: form, topInset: 40, bottomInset: 20,
                              maximumAttempts: 24, searchUpward: searchUpward)
        }
        let unique: () -> Bool = { alreadySatisfied?() == true || query.count == 1 }
        if !unique() {
            let exists = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in unique() }, object: nil)
            let existenceResult = XCTWaiter.wait(for: [exists], timeout: timeout)
            guard existenceResult == .completed || unique() else {
                controlFailure(query, in: app, reason: "Control did not settle to one match; scope its foreground container and semantic state"); return nil
            }
        }
        if alreadySatisfied?() == true { return nil }
        // While one page replaces another, the single match just seen can be gone again (51925144013).
        // The wait below asks for exactly one match each time, and fails when that does not last.
        let element = query.element(boundBy: 0)
        let actionable: () -> Bool = {
            if alreadySatisfied?() == true { return true }
            guard query.count == 1 else { return false }
            switch purpose {
            case .action:
                return self.isTestElementActionable(element, in: app)
            case .observation:
                let frame = element.frame
                guard frame.minX.isFinite, frame.minY.isFinite, frame.width.isFinite, frame.height.isFinite else { return false }
                let visible = frame.intersection(app.frame)
                return !visible.isNull && visible.width > 0 && visible.height > 0
            }
        }
        if !actionable() {
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in actionable() }, object: nil)
            let readinessResult = XCTWaiter.wait(for: [ready], timeout: max(timeout, 30))
            guard readinessResult == .completed || actionable() else {
                controlFailure(query, in: app, reason: query.count == 1 ? "Control did not become actionable"
                    : "Control query is ambiguous; scope its container/type explicitly"); return nil
            }
        }
        if alreadySatisfied?() == true { return nil }
        return element
    }

    /// Anki's bundled page owns the options of a received deck package. Learning
    /// progress is imported only while its switch is on, and the result stays on
    /// screen until the page is closed. The switch is a DOM checkbox, so its AX
    /// type is not assumed; tapping its row title would open a help dialog.
    @discardableResult
    func completeTestPackageImport(in app: XCUIApplication, learningProgress: Bool, resultPrefix: String) -> Bool {
        guard let web = waitForTestCardWebView(in: app, purpose: .observation) else { return false }
        let load = web.buttons.matching(NSPredicate(format: "label == %@", "読み込む"))
        guard waitForTestControl(load, in: app) != nil else { return false }
        let progress = web.descendants(matching: .any).matching(NSPredicate(
            format: "label MATCHES %@ AND (value == %@ OR value == %@)",
            ControlLabelMatch.pattern(["学習進捗も読み込む"]), "0", "1"))
        guard let option = waitForTestControl(progress, in: app, purpose: .observation) else { return false }
        let desired = learningProgress ? "1" : "0"
        // The web page reports the whole row as the switch, but only its right end reacts.
        if option.value as? String != desired { tapScreenFrame(option, in: app, normalizedOffset: CGVector(dx: 0.94, dy: 0.5)) }
        guard requireTestCondition("Learning progress option reaches \(desired)", in: app, condition: {
            progress.count == 1 && progress.element.value as? String == desired
        }), let start = waitForTestControl(load, in: app) else { return false }
        tapScreenFrame(start, in: app)
        let result = web.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", resultPrefix))
        guard waitForTestControl(result, in: app, timeout: 60, purpose: .observation) != nil,
              tapTestControl(app.buttons.matching(identifier: "backend-close"), in: app) != nil else { return false }
        return requireTestCondition("Import page closes after showing its result", in: app) {
            app.buttons.matching(identifier: "backend-close").count == 0
                && app.buttons.matching(identifier: "collection-menu").count == 1
        }
    }

    func openTestShareService(in host: XCUIApplication, useAppsList: Bool = false) {
        let composer = host.textFields.matching(identifier: "share-subject")
        let apps = host.otherElements.matching(identifier: "AppsView").tables.matching(identifier: "tableView")
        let service = host.cells.matching(NSPredicate(format: "identifier == %@ AND label == %@", "shareCell", "AnkiPad"))
        let more = host.cells.matching(NSPredicate(format: "identifier == %@ AND label IN %@", "shareCell", ["More", "その他"]))
        let knownScreen = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            composer.firstMatch.exists || apps.firstMatch.exists
                || (!useAppsList && service.firstMatch.exists && service.firstMatch.isHittable)
                || (more.firstMatch.exists && more.firstMatch.isHittable)
        }, object: nil)
        guard XCTWaiter.wait(for: [knownScreen], timeout: 20) == .completed else {
            controlFailure(host.cells, in: host, reason: "No known foreground share presentation"); return
        }
        if !composer.firstMatch.exists {
            if !useAppsList && !apps.firstMatch.exists && service.firstMatch.exists && service.firstMatch.isHittable {
                guard tapTestControl(service, in: host) != nil else { return }
            } else {
                if !apps.firstMatch.exists {
                    guard tapTestControl(more, in: host) != nil else { return }
                }
                guard apps.firstMatch.waitForExistence(timeout: 20), apps.count == 1 else {
                    controlFailure(apps, in: host, reason: "More did not present one foreground Apps table"); return
                }
                // Apps rows have no label themselves. The label is on their
                // activityTitleLabel child; the old icon remains behind this
                // sheet and must never be reused as the selection target.
                let row = apps.cells.containing(.staticText, identifier: "AnkiPad")
                guard tapTestControl(row, in: host, form: apps.element(boundBy: 0)) != nil else { return }
            }
        }
        guard waitForTestControl(composer, in: host, keyboard: .keep, timeout: 30) != nil else { return }
    }

    func completeTestShare(in host: XCUIApplication, subject: String) {
        let query = host.textFields.matching(identifier: "share-subject")
        guard let field = tapTestControl(query, in: host, keyboard: .keep) else { return }
        let old = field.value as? String ?? ""
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count)+subject)
        tapTestControl(host.buttons.matching(identifier: "share-submit"), in: host)
        tapTestControl(host.buttons.matching(identifier: "share-complete"), in: host)
    }

    /// Photos exposes its grid before the delayed first-launch sheet appears.
    /// Keep this environment prerequisite ahead of the actual share journey.
    func prepareTestPhotoLibrary(_ photos: XCUIApplication) {
        XCTContext.runActivity(named: "Prerequisite: photo host and imported fixture") { _ in
            photos.launch()
            let welcome = photos.buttons.matching(NSPredicate(format: "label IN %@", ["Continue", "続ける"]))
            let images = photos.images.matching(identifier: "PXGGridLayout-Info")
            let share = photos.buttons.matching(NSPredicate(format: "label IN %@", ["Share", "共有"]))
            for _ in 0..<3 {
                guard requireTestCondition("Photos reaches onboarding or library grid", in: photos, timeout: 30, condition: {
                    (welcome.count == 1 && welcome.element(boundBy: 0).isHittable) || images.count > 0
                }) else { return }
                if welcome.count == 1 && welcome.element(boundBy: 0).isHittable {
                    guard tapTestControl(welcome, in: photos, keyboard: .keep, alreadySatisfied: {
                        welcome.count == 0
                    }) != nil else { return }
                    guard requireTestCondition("Photos onboarding closes", in: photos, timeout: 15, condition: {
                        welcome.count == 0
                    }) else { return }
                    continue
                }
                guard requireTestCondition("Photos fixture thumbnail is actionable or onboarding appeared", in: photos, timeout: 30, condition: {
                    (welcome.count == 1 && welcome.element(boundBy: 0).isHittable)
                        || (images.count > 0 && images.element(boundBy: images.count - 1).isHittable)
                }) else { return }
                if welcome.count == 1 && welcome.element(boundBy: 0).isHittable { continue }
                // All Photos is chronological. Current-year labels omit the year.
                let image = images.element(boundBy: images.count - 1)
                XCTContext.runActivity(named: "Select fixture image: " + String(describing: image.frame)) { _ in
                    image.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                }
                guard requireTestCondition("Photos opens selected fixture or presents delayed onboarding", in: photos, timeout: 20, condition: {
                    (share.count == 1 && share.element(boundBy: 0).isHittable)
                        || (welcome.count == 1 && welcome.element(boundBy: 0).isHittable)
                }) else { return }
                if share.count == 1 && share.element(boundBy: 0).isHittable { return }
            }
            controlFailure(share, in: photos, reason: "Photos did not reach Share button after dismissing onboarding")
        }
    }

    func revealSettingsControl(_ item: XCUIElement, in app: XCUIApplication) {
        guard let form = waitForTestControl(app.scrollViews.matching(identifier: "settings-form"),
                                            in: app, keyboard: .keep, purpose: .observation) else { return }
        revealFormControl(item, in: form)
    }

    /// Inspect only mounted native cells before asking for their text children.
    /// Resolving an offscreen lazy descendant can stall XCTest before it can
    /// perform the scroll that would make that descendant available.
    @discardableResult
    func scanTestCollectionPages(_ query: XCUIElementQuery, in app: XCUIApplication,
                                 description: String, maximumPages: Int = 12,
                                 failureContext: @escaping () -> String,
                                 inspect: @escaping ([XCUIElement]) -> (ready: Bool, complete: Bool, fingerprint: String)) -> Bool {
        var traversal = CollectionPageScanState()
        for pageIndex in 0..<maximumPages {
            guard let collection = waitForTestControl(query, in: app, keyboard: pageIndex == 0 ? .dismiss : .keep) else { return false }
            let appFrame = app.frame
            var viewport = CGRect.zero
            var page: (ready: Bool, complete: Bool, fingerprint: String) = (false, false, "")
            guard requireTestCondition("Mounted native page: " + description, in: app, timeout: 30,
                failureContext: failureContext, condition: {
                    let bounds = collection.frame.intersection(appFrame)
                    guard bounds.width > 20, bounds.height > 270 else { return false }
                    viewport = CGRect(x: bounds.minX, y: bounds.minY + 150,
                                      width: bounds.width, height: bounds.height - 230)
                    // Mounting uses the real clip bounds. The larger gesture
                    // insets must not exclude the last cell at the scroll end.
                    let cells = collection.children(matching: .cell).allElementsBoundByIndex.filter {
                        let frame = $0.frame
                        return CollectionPageScanState.containsFullyMountedCell(frame, in: bounds) && $0.isHittable
                    }
                    page = inspect(cells)
                    return page.ready
                }) else { return false }
            if page.complete { return true }
            guard let towardsStart = traversal.nextDirection(after: page.fingerprint) else { break }
            let x = viewport.minX + min(12, max(4, viewport.width * 0.02))
            let start = CGPoint(x: x, y: viewport.minY + viewport.height * (towardsStart ? 0.25 : 0.75))
            let end = CGPoint(x: x, y: viewport.minY + viewport.height * (towardsStart ? 0.75 : 0.25))
            let origin = appFrame.origin
            XCTContext.runActivity(named: "Scroll mounted collection from \(start) to \(end)") { _ in
                app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: start.x - origin.x, dy: start.y - origin.y))
                    .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: .zero)
                        .withOffset(CGVector(dx: end.x - origin.x, dy: end.y - origin.y)),
                           withVelocity: .slow, thenHoldForDuration: 0.2)
            }
        }
        controlFailure(query, in: app, reason: "Collection pages did not reach " + description + "\n" + failureContext())
        return false
    }

    /// Drags start in the margin of a form. The divider beside a narrow pane covers the first 12 points of it (51890546732).
    private func formDragEdge(_ viewport: CGRect) -> CGFloat { viewport.width < 400 ? 16 / max(viewport.width, 32) : 0.02 }

    /// Resolve form controls via bulk-snapshot query count and bound index
    /// rather than first-match traversal, avoiding lazy node-by-node AX
    /// faulting across SwiftUI Forms under load.
    func revealFormControl(matching query: XCUIElementQuery, in form: XCUIElement,
                           topInset: CGFloat = 150, bottomInset: CGFloat = 80, maximumAttempts: Int = 40, searchUpward: Bool = true) {
        if !form.exists { XCTAssertTrue(form.waitForExistence(timeout: 20)) }
        var last = CGRect.zero, unmoved = 0
        for attempt in 0..<maximumAttempts {
            let viewport = form.frame
            let lower = viewport.maxY - bottomInset, upper = viewport.minY + topInset
            let matches = query.count
            if matches > 1 { return }
            let item = matches == 1 ? query.element(boundBy: 0) : nil
            let frame = item?.frame ?? .zero
            let located = frame.width > 0 && frame.height > 0
            let oversized = located && frame.height > lower - upper
            let fullyVisible = frame.minY >= upper && frame.maxY <= lower
            let largeCentreVisible = oversized && frame.minY <= upper && frame.maxY >= lower
                && frame.midY >= upper && frame.midY <= lower
            if let item, located && (fullyVisible || largeCentreVisible) && item.isHittable {
                print("UI reveal: \(attempt) drags")
                return
            }
            let upward = located ? (oversized ? frame.midY > (upper + lower) / 2 : frame.maxY > lower) : searchUpward
            let far = min(0.45, max(0.1, (lower - upper - 80) / viewport.height))
            let delta = oversized
                ? (upward ? frame.midY - lower : upper - frame.midY)
                : (upward ? frame.maxY - lower : upper - frame.minY)
            let distance = located ? min(far, max(0.1, delta / viewport.height + 0.03)) : far
            // A known row which stays where it is after several drags is not reached by more of them.
            unmoved = located && frame == last ? unmoved + 1 : 0
            last = located ? frame : .zero
            if unmoved == 4 { break }
            let start: CGFloat = upward ? 0.75 : 0.25
            let edge = formDragEdge(viewport)
            form.coordinate(withNormalizedOffset: CGVector(dx: edge, dy: start))
                .press(forDuration: 0.1, thenDragTo: form.coordinate(withNormalizedOffset: CGVector(dx: edge, dy: start + (upward ? -distance : distance))), withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        // A visible control that never becomes hittable has another cause than scrolling.
        let control = query.count == 1 ? query.element(boundBy: 0) : nil
        let evidence = "Form control did not become fully visible; searchUpward=\(searchUpward); viewport=\(form.frame)"
            + "; frame=\(control?.frame ?? .zero); hittable=\(control?.isHittable == true)\n"
            + query.debugDescription + "\n" + form.debugDescription
        XCTContext.runActivity(named: "Form reveal terminal state") { activity in
            let hierarchy = XCTAttachment(string: evidence)
            hierarchy.name = "Target query and terminal form"; hierarchy.lifetime = .keepAlways
            let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            screenshot.name = "Terminal form viewport"; screenshot.lifetime = .keepAlways
            activity.add(hierarchy); activity.add(screenshot)
        }
        XCTFail(evidence)
    }

    func revealFormControl(_ item: XCUIElement, in form: XCUIElement,
                           topInset: CGFloat = 150, bottomInset: CGFloat = 80, maximumAttempts: Int = 40, searchUpward: Bool = true) {
        XCTAssertTrue(form.waitForExistence(timeout: 20))
        var last = CGRect.zero, unmoved = 0
        for attempt in 0..<maximumAttempts {
            let viewport = form.frame
            let lower = viewport.maxY - bottomInset, upper = viewport.minY + topInset
            let frame = item.exists ? item.frame : .zero
            let located = frame.width > 0 && frame.height > 0
            let oversized = located && frame.height > lower - upper
            // A multiline editor can be taller than the whole sheet. Its
            // entire frame cannot fit, so require the full usable viewport
            // and its actual centre to be exposed before native hit testing.
            let fullyVisible = frame.minY >= upper && frame.maxY <= lower
            let largeCentreVisible = oversized && frame.minY <= upper && frame.maxY >= lower
                && frame.midY >= upper && frame.midY <= lower
            if located && (fullyVisible || largeCentreVisible) && item.isHittable {
                print("UI reveal: \(attempt) drags")
                return
            }
            let upward = located ? (oversized ? frame.midY > (upper + lower) / 2 : frame.maxY > lower) : searchUpward
            // Large steps retain at least 80pt of overlap in the usable area;
            // when the row is known, stop near it rather than overshooting.
            let far = min(0.45, max(0.1, (lower - upper - 80) / viewport.height))
            let delta = oversized
                ? (upward ? frame.midY - lower : upper - frame.midY)
                : (upward ? frame.maxY - lower : upper - frame.minY)
            let distance = located ? min(far, max(0.1, delta / viewport.height + 0.03)) : far
            // A known row which stays where it is after several drags is not reached by more of them.
            unmoved = located && frame == last ? unmoved + 1 : 0
            last = located ? frame : .zero
            if unmoved == 4 { break }
            let start: CGFloat = upward ? 0.75 : 0.25
            let edge = formDragEdge(viewport)
            form.coordinate(withNormalizedOffset: CGVector(dx: edge, dy: start))
                .press(forDuration: 0.1, thenDragTo: form.coordinate(withNormalizedOffset: CGVector(dx: edge, dy: start + (upward ? -distance : distance))), withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        let evidence = "Form control did not become fully visible; searchUpward=\(searchUpward)\n"
            + item.debugDescription + "\n" + form.debugDescription
        XCTContext.runActivity(named: "Form reveal terminal state") { activity in
            let hierarchy = XCTAttachment(string: evidence)
            hierarchy.name = "Target query and terminal form"; hierarchy.lifetime = .keepAlways
            let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            screenshot.name = "Terminal form viewport"; screenshot.lifetime = .keepAlways
            activity.add(hierarchy); activity.add(screenshot)
        }
        XCTFail(evidence)
    }

    var syncFixturePort: Int { 18891 }
    func syncEndpoint(delayed: Bool = false) -> String {
        "http://127.0.0.1:\(syncFixturePort + (delayed ? 2 : 0))/"
    }

    func makeApplication(automaticSync: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        launchedApplications.append(app)
        app.launchEnvironment["ANKIPAD_UI_TEST_NAMESPACE"] = UUID().uuidString
        app.launchEnvironment["ANKIPAD_UI_TEST_INPUT_OBSERVATION"] = "1"
        app.launchArguments = ["--uitest-fixture"]
        if !automaticSync { app.launchEnvironment["ANKIPAD_UI_TEST_DISABLE_AUTOSYNC"] = "1" }
        return app
    }

    func prepareSyncProfile(_ app: XCUIApplication, name: String, withFixture: Bool = true, extraArguments: [String] = []) -> String {
        // Each case already owns a unique root and Keychain namespace. Use its
        // real default profile instead of creating/deleting another via UI in
        // every sync case. Profile CRUD/isolation has its own dedicated case.
        XCTAssertNotNil(UUID(uuidString: app.launchEnvironment["ANKIPAD_UI_TEST_NAMESPACE"] ?? ""))
        app.launchArguments = (withFixture ? ["--uitest-fixture"] : []) + extraArguments
        app.launch()
        XCTAssertTrue(app.buttons["collection-menu"].waitForExistence(timeout: 30), app.debugDescription)
        XCTAssertTrue(app.buttons["login-entry"].waitForExistence(timeout: 30), app.debugDescription)
        return "profile-default"
    }

    func removeSyncProfile(_ app: XCUIApplication, id: String) {
        // Do not delete a default/legacy profile. The entire case root is
        // isolated and no later case can read it, including its Keychain items.
        XCTAssertEqual(id, "profile-default")
        XCTAssertNotNil(UUID(uuidString: app.launchEnvironment["ANKIPAD_UI_TEST_NAMESPACE"] ?? ""))
        XCTAssertEqual(app.alerts.count, 0, app.debugDescription)
        app.terminate()
    }

    func configureSyncEndpoint(_ app: XCUIApplication, server: String) {
        guard let form = waitForTestControl(app.collectionViews.matching(identifier: "account-form"), in: app,
                                            keyboard: .keep, purpose: .observation) else { return }
        let toggle = form.switches.matching(identifier: "custom-server-toggle")
        guard waitForTestControl(toggle, in: app, form: form, purpose: .observation) != nil else { return }
        if app.launchArguments.contains("--uitest-presentation-trace") {
            guard let state = waitForTestControl(app.staticTexts.matching(identifier: "account-native-input-state"),
                                                  in: app, keyboard: .keep, purpose: .observation) else { return }
            XCTAssertTrue((state.value as? String)?.hasPrefix("server=") == true, "Native input diagnostic must expose its full live value")
            XCTContext.runActivity(named: "Before custom server native switch") { activity in
                let hierarchy = XCTAttachment(string: accountInputDiagnostic(in: app) + "\n" + app.debugDescription)
                hierarchy.name = "Native input state before switch"; hierarchy.lifetime = .keepAlways
                let screen = XCTAttachment(screenshot: app.screenshot()); screen.lifetime = .keepAlways
                activity.add(hierarchy); activity.add(screen)
            }
        }
        guard setTestSwitch(toggle, enabled: true, in: app,
                            failureContext: { self.accountInputDiagnostic(in: app) }) else { return }
        if app.launchArguments.contains("--uitest-presentation-trace") {
            XCTContext.runActivity(named: "After custom server native switch") { activity in
                let value = accountInputDiagnostic(in: app)
                let state = XCTAttachment(string: value)
                state.name = "Native responder and binding after switch"; state.lifetime = .keepAlways
                activity.add(state)
                XCTAssertTrue(value.contains("server=true;"), "Native switch and its actual model binding must agree")
            }
        }
        typeInEmptyTestField(form.textFields.matching(identifier: "custom-server-endpoint"), text: server, in: app, form: form)
    }

    private func accountInputDiagnostic(in app: XCUIApplication) -> String {
        guard app.launchArguments.contains("--uitest-presentation-trace") else { return "Native input trace disabled" }
        guard app.state == .runningForeground else { return "Native input application state=\(app.state)" }
        let values = app.staticTexts.matching(identifier: "account-native-input-state")
        guard values.count == 1 else { return "Native input diagnostic count=\(values.count)" }
        return "Native input diagnostic: " + (values.element.value as? String ?? "missing value")
    }

    func loginToSyncFixture(_ app: XCUIApplication, username value: String, server: String? = nil) {
        tapTestControl(app.buttons.matching(identifier: "ankiweb-account"), in: app)
        guard let form = waitForTestControl(app.collectionViews.matching(identifier: "account-form"), in: app,
                                            purpose: .observation) else { return }
        typeInEmptyTestField(form.textFields.matching(identifier: "login-username"), text: value, in: app, form: form)
        guard let password = tapTestControl(form.secureTextFields.matching(identifier: "login-password"), in: app, form: form) else { return }
        password.typeText("fixture-password")
        configureSyncEndpoint(app, server: server ?? syncEndpoint())
        tapTestControl(form.buttons.matching(identifier: "login-submit"), in: app, form: form)
    }

    func waitForSyncIdle(_ app: XCUIApplication) {
        let sync = app.buttons["sync"]
        let idle = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND enabled == true"), object: sync)
        XCTAssertEqual(XCTWaiter.wait(for: [idle], timeout: 30), .completed, app.debugDescription)
    }

    func addUnsyncedNote(_ app: XCUIApplication, frontText: String = "Automatic sync verification") {
        tapTestControl(app.buttons.matching(identifier: "add-note"), in: app)
        typeInEmptyTestField(app.textViews.matching(identifier: "note-field-0"), text: frontText, in: app, form: app.collectionViews["note-form"])
        app.buttons["note-save"].tap()
        XCTAssertTrue(app.staticTexts["note-added"].waitForExistence(timeout: 30), app.debugDescription)
        app.buttons["note-close"].tap()
        XCTAssertTrue(app.staticTexts["sync-local-changes"].waitForExistence(timeout: 20), app.debugDescription)
    }

    func waitForSyncTimestamp(_ app: XCUIApplication, since: TimeInterval) {
        let timestamp = app.staticTexts["sync-completed-at"]
        let updated = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            timestamp.exists && (Double(timestamp.label) ?? 0) >= since
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [updated], timeout: 60), .completed, app.debugDescription)
    }

    func openMaintenance(_ app: XCUIApplication) {
        let menu = app.buttons["collection-menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 30))
        tapTestControl(app.buttons.matching(identifier: "collection-menu"), in: app)
        tapTestMenuAction(titles: ["バックアップとチェック"], in: app)
        XCTAssertTrue(app.buttons["backup-create"].waitForExistence(timeout: 20))
    }

    func createStoredBackup(_ app: XCUIApplication) -> String {
        app.buttons["backup-create"].tap()
        XCTAssertTrue(app.staticTexts["バックアップを作成しました"].waitForExistence(timeout: 30), app.debugDescription)
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "backup-restore-")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20), app.debugDescription)
        return String(row.identifier.dropFirst("backup-restore-".count))
    }

    func assertBrowserContains(_ app: XCUIApplication, text: String, exists: Bool) {
        tapTestControl(app.buttons.matching(identifier: "collection-menu"), in: app)
        app.buttons["browser-open"].tap()
        let search = app.searchFields.matching(NSPredicate(format: "placeholderValue BEGINSWITH %@", "検索（")).firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 20))
        search.tap()
        let clear = search.buttons["Clear text"]
        if clear.exists { clear.tap(); search.tap() }
        search.typeText(text)
        let results = app.staticTexts["browser-results"]
        let completed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", text), object: results)
        XCTAssertEqual(XCTWaiter.wait(for: [completed], timeout: 20), .completed, app.debugDescription)
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "browser-card-")).firstMatch
        if exists { XCTAssertTrue(row.waitForExistence(timeout: 20), app.debugDescription) }
        else {
            let absent = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: row)
            XCTAssertEqual(XCTWaiter.wait(for: [absent], timeout: 20), .completed, app.debugDescription)
        }
        app.buttons["閉じる"].firstMatch.tap()
    }

    func setCollectionPermission(_ app: XCUIApplication, enabled: Bool) {
        let menu = app.buttons["collection-menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 30))
        tapTestControl(app.buttons.matching(identifier: "collection-menu"), in: app)
        tapTestMenuAction(titles: ["設定"], in: app)
        let toggle = app.switches.matching(identifier: "allow-collection-card-api")
        revealSettingsControl(app.switches["allow-collection-card-api"], in: app)
        XCTAssertTrue(setTestSwitch(toggle, enabled: enabled, in: app))
        app.buttons["settings-save"].tap()
        XCTAssertTrue(app.navigationBars["設定"].waitForNonExistence(timeout: 30))
    }

}

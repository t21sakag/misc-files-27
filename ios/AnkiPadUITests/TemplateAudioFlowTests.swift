import XCTest

final class TemplateAudioFlowTests: StudyFlowTestSupport {
    func testTemplateMicrophoneConsentCancelCaptureStopAndRevoke() {
        let app = makeApplication()
        app.launchArguments = []
        app.launch()
        XCTAssertTrue(app.buttons["add-note"].waitForExistence(timeout: 30)); tapTestControl(app.buttons.matching(identifier: "add-note"), in: app)
        let front = app.textViews["note-field-0"]
        XCTAssertTrue(front.waitForExistence(timeout: 20)); front.tap()
        let captureHTML = """
        <button id="start-capture">Start template microphone</button><button id="stop-capture">Stop template microphone</button><button id="check-tracks">Check template tracks</button><div id="capture-status" aria-live="polite">Capture ready</div><script>window.addEventListener('error',e=>{document.getElementById('capture-status').textContent='Capture script error: '+e.message;});</script><script>(()=>{let stream,recorder,chunks=[],attempt=0;const out=document.getElementById('capture-status');document.getElementById('start-capture').onclick=async()=>{const current=++attempt;out.textContent='Capture requesting '+current;try{stream=await navigator.mediaDevices.getUserMedia({audio:true});chunks=[];recorder=new MediaRecorder(stream);recorder.ondataavailable=e=>{if(e.data.size)chunks.push(e.data);};recorder.onstop=()=>{const blob=new Blob(chunks);out.textContent=blob.size>0&&stream.getTracks().every(t=>t.readyState==='ended')?'Capture saved and tracks ended':'Capture stop failed';};recorder.start(100);out.textContent=stream.getAudioTracks().some(t=>t.readyState==='live')?'Capture live':'Capture not live';}catch(e){out.textContent='Capture rejected '+current+': '+e.name;}};document.getElementById('check-tracks').onclick=async()=>{const native=await window.webkit.messageHandlers.templateCaptureStatus.postMessage({});const ended=!!stream&&stream.getTracks().every(t=>t.readyState==='ended');out.textContent='Native capture '+native.state+'; background stops '+native.backgroundStops+'; tracks ended '+ended;};document.getElementById('stop-capture').onclick=()=>{if(recorder?.state==='recording'){recorder.stop();stream.getTracks().forEach(t=>t.stop());}};out.textContent='Capture script ready';})();</script>
        """
        front.typeText(captureHTML)
        XCTAssertEqual(front.value as? String, captureHTML, "The template script must be entered without text substitutions")
        app.buttons["note-save"].tap()
        XCTAssertTrue(app.staticTexts["note-added"].waitForExistence(timeout: 30)); app.buttons["note-close"].tap()
        let deck = app.buttons["deck-1"]
        XCTAssertTrue(deck.waitForExistence(timeout: 30)); tapTestControl(app.buttons.matching(identifier: "deck-1"), in: app)
        func tapWeb(_ button: XCUIElement) {
            waitUntilHittable(button)
            // XCTest's WebKit activation point was 52pt below the actual frame.
            button.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        let start = app.webViews.buttons["Start template microphone"]
        XCTAssertTrue(start.waitForExistence(timeout: 30))
        XCTAssertTrue(app.webViews.staticTexts["Capture script ready"].waitForExistence(timeout: 30), app.debugDescription)
        tapWeb(start)
        let consent = app.alerts["カードの録音"]
        XCTAssertTrue(consent.waitForExistence(timeout: 20), app.debugDescription); consent.buttons["キャンセル"].tap()
        let rejected = app.webViews.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Capture rejected 1:'")).firstMatch
        XCTAssertTrue(rejected.waitForExistence(timeout: 20), app.debugDescription)
        tapWeb(start)
        let secondRejected = app.webViews.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Capture rejected 2:'")).firstMatch
        XCTAssertTrue(secondRejected.waitForExistence(timeout: 20))
        XCTAssertFalse(consent.exists, "Declining must not cause repeated prompts in this view")
        tapTestControl(app.navigationBars.buttons.matching(NSPredicate(format: "label == %@", "デッキ")), in: app); XCTAssertTrue(deck.waitForExistence(timeout: 30)); tapTestControl(app.buttons.matching(identifier: "deck-1"), in: app)
        XCTAssertTrue(start.waitForExistence(timeout: 30)); tapWeb(start)
        XCTAssertTrue(consent.waitForExistence(timeout: 20), app.debugDescription); consent.buttons["許可"].tap()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons.matching(NSPredicate(format: "label IN %@", ["Allow", "許可", "OK"])).firstMatch
        if allow.waitForExistence(timeout: 8) { allow.tap() }
        XCTAssertTrue(app.webViews.staticTexts["Capture live"].waitForExistence(timeout: 30), app.debugDescription)
        tapWeb(app.webViews.buttons["Stop template microphone"])
        XCTAssertTrue(app.webViews.staticTexts["Capture saved and tracks ended"].waitForExistence(timeout: 30), app.debugDescription)
        tapWeb(start)
        XCTAssertTrue(app.webViews.staticTexts["Capture live"].waitForExistence(timeout: 30))
        XCUIDevice.shared.press(.home)
        let backgrounded = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            app.state == .runningBackground || app.state == .runningBackgroundSuspended
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [backgrounded], timeout: 15), .completed)
        app.activate()
        let checkTracks = app.webViews.buttons["Check template tracks"]
        XCTAssertTrue(checkTracks.waitForExistence(timeout: 30)); tapWeb(checkTracks)
        let stopped = app.webViews.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "Native capture none; background stops [1-9][0-9]*; tracks ended (true|false)")).firstMatch
        XCTAssertTrue(stopped.waitForExistence(timeout: 20), app.debugDescription)
        print("Background microphone observation: " + stopped.label)
        tapTestControl(app.navigationBars.buttons.matching(NSPredicate(format: "label == %@", "デッキ")), in: app)
        tapTestControl(app.buttons.matching(identifier: "collection-menu"), in: app); tapTestMenuAction(titles: ["設定"], in: app)
        let outer = app.switches.matching(identifier: "allow-template-audio-recording")
        revealSettingsControl(outer.firstMatch, in: app)
        let toggle = outer.children(matching: .switch).count > 0 ? outer.children(matching: .switch) : outer
        guard let initial = waitForTestControl(toggle, in: app, purpose: .observation) else { return }
        XCTAssertEqual(initial.value as? String, "1", "Successful card consent persists the app permission")
        XCTAssertTrue(setTestSwitch(outer, enabled: false, in: app))
        app.buttons["settings-save"].tap()
        XCTAssertTrue(app.navigationBars["設定"].waitForNonExistence(timeout: 30))
        app.terminate(); app.launch()
        XCTAssertTrue(deck.waitForExistence(timeout: 30)); tapTestControl(app.buttons.matching(identifier: "deck-1"), in: app)
        XCTAssertTrue(start.waitForExistence(timeout: 30)); tapWeb(start)
        XCTAssertTrue(consent.waitForExistence(timeout: 20), "Revoking must require consent again")
        consent.buttons["キャンセル"].tap()
        XCTAssertTrue(rejected.waitForExistence(timeout: 20))
        XCTAssertEqual(app.alerts.count, 0)
    }
}

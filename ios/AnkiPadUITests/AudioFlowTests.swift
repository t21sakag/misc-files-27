import XCTest
import AVFoundation

final class AudioFlowTests: StudyFlowTestSupport {
    @MainActor
    func testCardAudioQueueCompletesOnceAndCancellationDoesNotReplay() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        func wave(_ name: String, samples: Int) throws {
            var data = Data()
            func text(_ value: String) { data.append(contentsOf: value.utf8) }
            func u16(_ number: UInt16) { var value = number.littleEndian; withUnsafeBytes(of: &value) { data.append(contentsOf: $0) } }
            func u32(_ number: UInt32) { var value = number.littleEndian; withUnsafeBytes(of: &value) { data.append(contentsOf: $0) } }
            text("RIFF"); u32(UInt32(36 + samples * 2)); text("WAVEfmt "); u32(16)
            u16(1); u16(1); u32(8000); u32(16000); u16(2); u16(16)
            text("data"); u32(UInt32(samples * 2)); data.append(Data(repeating: 0, count: samples * 2))
            try data.write(to: root.appendingPathComponent(name))
        }
        try wave("short.wav", samples: 1600)
        try wave("long.wav", samples: 24000)
        let audio = CardAudio()
        defer { audio.stop() }
        var completions = 0
        let sequence = expectation(description: "Both actual PCM clips finish")
        let start = Date()
        audio.play([["soundOrVideo": "short.wav"], ["soundOrVideo": "short.wav"]], media: root) {
            completions += 1; sequence.fulfill()
        }
        await fulfillment(of: [sequence], timeout: 5)
        XCTAssertEqual(completions, 1)
        XCTAssertGreaterThan(Date().timeIntervalSince(start), 0.25, "A rejected/no-output play must not masquerade as completed playback")
        XCTAssertFalse(audio.isPlaying)
        let pendingCancellation = expectation(description: "Cancelled preparation must not start playback or completion")
        pendingCancellation.isInverted = true
        audio.play([["soundOrVideo": "long.wav"]], media: root) { pendingCancellation.fulfill() }
        XCTAssertTrue(audio.isPreparing)
        audio.stop()
        let cancelled = expectation(description: "Cancelled comparison must not start own recording")
        cancelled.isInverted = true
        audio.play([["soundOrVideo": "long.wav"]], media: root) { cancelled.fulfill() }
        XCTAssertTrue(audio.isPlaying)
        let outputStarted = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            audio.isPlaying && !audio.isPreparing
        }, object: nil)
        await fulfillment(of: [outputStarted], timeout: 5)
        audio.stop()
        let replacement = expectation(description: "New audio completes independently")
        audio.play([["soundOrVideo": "short.wav"]], media: root) { replacement.fulfill() }
        await fulfillment(of: [replacement], timeout: 5)
        await fulfillment(of: [cancelled, pendingCancellation], timeout: 1.1)
        XCTAssertFalse(audio.isPlaying)
    }

    func testReviewRecordingReferenceComparisonAndTemporaryCleanup() {
        let app = makeApplication()
        app.launch()
        let add = app.buttons["add-note"]
        XCTAssertTrue(add.waitForExistence(timeout: 30)); tapTestControl(app.buttons.matching(identifier: "add-note"), in: app)
        let front = app.textViews["note-field-0"]
        XCTAssertTrue(front.waitForExistence(timeout: 20)); front.tap(); front.typeText("Next card clears temporary recording")
        app.buttons["note-save"].tap()
        XCTAssertTrue(app.staticTexts["note-added"].waitForExistence(timeout: 30)); app.buttons["note-close"].tap()
        let deck = app.buttons["deck-1"]
        XCTAssertTrue(deck.waitForExistence(timeout: 30)); tapTestControl(app.buttons.matching(identifier: "deck-1"), in: app)
        XCTAssertTrue(app.webViews.staticTexts["AnkiDroid API metadata verified"].waitForExistence(timeout: 30))
        let reveal = app.buttons["reveal"]
        XCTAssertTrue(reveal.waitForExistence(timeout: 30)); reveal.tap()
        XCTAssertTrue(app.buttons["answer-2"].waitForExistence(timeout: 20))
        let voiceClose = app.buttons.matching(identifier: "voice-close")
        let recordQuery = app.buttons.matching(identifier: "voice-record")
        let replayQuery = app.buttons.matching(identifier: "voice-replay")
        func openVoice() {
            tapTestControl(app.buttons.matching(identifier: "reviewer-menu"), in: app)
            tapTestMenuAction(titles: ["自分の声を録音・再生"], in: app)
            _ = waitForTestControl(voiceClose, in: app, purpose: .observation)
            _ = waitForTestControl(recordQuery, in: app, purpose: .observation)
        }
        openVoice()
        let record = app.buttons["voice-record"]
        XCTAssertTrue(record.waitForExistence(timeout: 20)); record.tap()
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = system.alerts.buttons.matching(NSPredicate(format: "label IN %@", ["Allow", "許可", "OK"])).firstMatch
        if allow.waitForExistence(timeout: 8) { allow.tap() }
        let stop = app.buttons["voice-stop"]
        XCTAssertTrue(stop.waitForExistence(timeout: 20), app.debugDescription)
        let seconds = app.staticTexts["voice-recording-seconds"]
        let captured = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            seconds.exists && (Double(seconds.value as? String ?? "") ?? 0) >= 15.0
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [captured], timeout: 30), .completed)
        stop.tap()
        guard tapTestControl(replayQuery, in: app, keyboard: .keep) != nil else { return }
        guard requireTestCondition("Voice replay starts playing", in: app, timeout: 20, condition: {
            replayQuery.count == 1 && replayQuery.element(boundBy: 0).label == "録音を一時停止"
        }) else { return }
        guard tapTestControl(replayQuery, in: app, keyboard: .keep) != nil else { return }
        guard requireTestCondition("Voice replay pauses while clip is active", in: app, timeout: 20, condition: {
            replayQuery.count == 1 && replayQuery.element(boundBy: 0).label == "録音を再生"
        }) else { return }
        guard tapTestControl(app.buttons.matching(identifier: "voice-compare"), in: app, keyboard: .keep) != nil else { return }
        guard requireTestCondition("Voice comparison starts playing", in: app, timeout: 20, condition: {
            replayQuery.count == 1 && replayQuery.element(boundBy: 0).label == "録音を一時停止"
        }) else { return }
        tapTestControl(voiceClose, in: app, keyboard: .keep)
        guard requireTestCondition("Voice bar closes without changing reviewer state", in: app, condition: {
            voiceClose.count == 0
        }) else { return }
        XCTAssertTrue(app.buttons["answer-2"].waitForExistence(timeout: 20), "Recording must not change reviewer state")
        openVoice()
        _ = waitForTestControl(replayQuery, in: app, purpose: .observation)
        tapTestControl(voiceClose, in: app, keyboard: .keep)
        guard requireTestCondition("Voice bar closes before answering", in: app, condition: {
            voiceClose.count == 0
        }) else { return }
        app.buttons["answer-2"].tap()
        guard let nextWeb = waitForTestCardWebView(in: app, purpose: .observation) else { return }
        guard requireTestCondition("Next card loads and replaces previous card content", in: app, timeout: 60, condition: {
            nextWeb.staticTexts.matching(NSPredicate(format: "label == %@", "Next card clears temporary recording")).count == 1
        }) else { return }
        openVoice()
        XCTAssertEqual(replayQuery.count, 0, "Advancing to another card must remove the old temporary recording")
        XCTAssertEqual(recordQuery.count, 1)
        XCTAssertEqual(app.alerts.count, 0)
    }
}

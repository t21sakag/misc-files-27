import XCTest

final class MediaFlowTests: StudyFlowTestSupport {
    func testPhotoEditsAndDrawingPersistWhenReeditingNote() {
        let app = makeApplication()
        app.launch()
        XCTAssertTrue(app.buttons["add-note"].waitForExistence(timeout: 30))
        tapTestControl(app.buttons.matching(identifier: "add-note"), in: app)
        let front = app.textViews["note-field-0"]
        XCTAssertTrue(front.waitForExistence(timeout: 20))
        front.tap(); front.typeText("Image editing verification")
        let attach = app.buttons["note-attachment-0"]
        func openAttachment() {
            let hideKeyboard = app.buttons["Hide keyboard"]
            if hideKeyboard.exists && hideKeyboard.isHittable { hideKeyboard.tap() }
            let form = app.collectionViews["note-form"]
            for _ in 0..<10 {
                let viewport = form.frame.insetBy(dx: 0, dy: 72)
                if attach.exists && attach.isHittable && viewport.contains(attach.frame) { break }
                let below = !attach.exists || attach.frame.midY > form.frame.midY
                // A full swipe can overshoot this short row. Controlled drag,
                // release at rest, and scroll back down when it is above us.
                form.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55)).press(forDuration: 0.05,
                    thenDragTo: form.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: below ? 0.32 : 0.78)),
                    withVelocity: .slow, thenHoldForDuration: 0.2)
            }
            waitUntilHittable(attach)
            XCTAssertTrue(form.frame.insetBy(dx: 0, dy: 72).contains(attach.frame), app.debugDescription)
            attach.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        openAttachment()
        let choosePhoto = app.buttons["note-photo-0"].firstMatch
        XCTAssertTrue(choosePhoto.waitForExistence(timeout: 20), app.debugDescription)
        choosePhoto.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let photo = app.images.matching(identifier: "PXGGridLayout-Info").firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 30), app.debugDescription)
        photo.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let image = app.images["image-editor-image"]
        XCTAssertTrue(image.waitForExistence(timeout: 30), app.debugDescription)
        func dimensions() -> [Int] {
            (image.value as? String ?? "").components(separatedBy: CharacterSet.decimalDigits.inverted).compactMap(Int.init)
        }
        XCTAssertEqual(dimensions(), [512, 384])
        app.buttons["image-editor-rotate"].tap()
        let rotated = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in image.exists && dimensions() == [384, 512] }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [rotated], timeout: 20), .completed)
        app.buttons["image-editor-mirror"].tap()
        XCTAssertEqual(dimensions(), [384, 512])
        image.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.2)).press(forDuration: 0.1,
            thenDragTo: image.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.7)))
        let crop = app.buttons["image-editor-crop"]
        let selected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: crop)
        XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 20), .completed)
        crop.tap()
        let cropped = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let size = dimensions(); return size.count == 2 && size[0] > 10 && size[0] < 384 && size[1] > 10 && size[1] < 512
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [cropped], timeout: 20), .completed)
        let savedSize = dimensions()
        let drawing = app.switches.matching(identifier: "image-editor-drawing")
        func setDrawing(_ enabled: Bool) {
            XCTAssertTrue(setTestSwitch(drawing, enabled: enabled, in: app))
        }
        setDrawing(true)
        let canvas = app.descendants(matching: .any).matching(identifier: "whiteboard").firstMatch
        XCTAssertTrue(canvas.waitForExistence(timeout: 20), app.debugDescription)
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5)).press(forDuration: 0.1,
            thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.5)))
        let ink = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard canvas.exists, let value = canvas.value as? String else { return false }
            return (value.components(separatedBy: CharacterSet.decimalDigits.inverted).compactMap(Int.init).first ?? 0) > 0
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [ink], timeout: 20), .completed, app.debugDescription)
        setDrawing(false)
        app.buttons["image-editor-insert"].tap()
        XCTAssertTrue(image.waitForNonExistence(timeout: 30))
        XCTAssertTrue(front.waitForExistence(timeout: 20))
        let firstHTML = front.value as? String ?? ""
        XCTAssertEqual(firstHTML.components(separatedBy: "<img ").count - 1, 1)
        app.buttons["note-save"].tap()
        XCTAssertTrue(app.staticTexts["note-added"].waitForExistence(timeout: 30))
        app.buttons["note-close"].tap()
        app.terminate(); app.launchArguments = []; app.launch()
        XCTAssertTrue(app.buttons["collection-menu"].waitForExistence(timeout: 30))
        tapTestControl(app.buttons.matching(identifier: "collection-menu"), in: app); app.buttons["browser-open"].tap()
        let search = app.searchFields.matching(NSPredicate(format: "placeholderValue BEGINSWITH %@", "検索（")).firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 20))
        search.tap(); search.typeText("Image editing verification")
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'browser-card-' AND label CONTAINS 'Image editing verification'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20)); row.tap()
        XCTAssertTrue(front.waitForExistence(timeout: 20))
        XCTAssertEqual(front.value as? String, firstHTML)
        openAttachment()
        let editImage = app.buttons["note-edit-image-0"].firstMatch
        XCTAssertTrue(editImage.waitForExistence(timeout: 20), app.debugDescription)
        editImage.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let existing = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'field-image-'")).firstMatch
        XCTAssertTrue(existing.waitForExistence(timeout: 20)); existing.tap()
        XCTAssertTrue(image.waitForExistence(timeout: 30))
        XCTAssertEqual(dimensions(), savedSize, "Read the saved media file, not a retained draft image")
        app.buttons["image-editor-mirror"].tap()
        app.buttons["image-editor-insert"].tap()
        XCTAssertTrue(image.waitForNonExistence(timeout: 30))
        let replacement = front.value as? String ?? ""
        XCTAssertTrue(replacement.hasPrefix("Image editing verification"))
        XCTAssertNotEqual(replacement, firstHTML, "Existing image source must be replaced with the new media file")
        XCTAssertEqual(replacement.components(separatedBy: "<img ").count - 1, 1, "Editing must not append a second image")
        app.buttons["note-save"].tap()
        XCTAssertTrue(front.waitForNonExistence(timeout: 30))
        XCTAssertTrue(row.waitForExistence(timeout: 20)); row.tap()
        XCTAssertTrue(front.waitForExistence(timeout: 20))
        XCTAssertEqual(front.value as? String, replacement, "The replacement must persist in the existing note")
        XCTAssertEqual(app.alerts.count, 0)
    }

    private func createOcclusionFromPhoto() -> XCUIApplication {
        let app = makeApplication()
        app.launchArguments = ["--uitest-fixture"]
        app.launch()
        let deck = app.buttons["deck-1"]
        XCTAssertTrue(deck.waitForExistence(timeout: 30))
        func firstNumber(_ value: String) -> Int {
            value.components(separatedBy: CharacterSet.decimalDigits.inverted).compactMap(Int.init).first ?? -1
        }
        let original = firstNumber(deck.label)
        XCTAssertGreaterThanOrEqual(original, 0)
        tapTestControl(app.buttons.matching(identifier: "collection-menu"), in: app)
        app.buttons["add-occlusion"].tap()
        let photos = app.buttons["occlusion-select-photo"]
        XCTAssertTrue(photos.waitForExistence(timeout: 20))
        photos.tap()
        let cancel = app.buttons.matching(NSPredicate(format: "label IN %@", ["Cancel", "キャンセル"])).firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 30), app.debugDescription)
        let photo = app.images.matching(identifier: "PXGGridLayout-Info").firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 30), app.debugDescription)
        photo.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let web = app.webViews.firstMatch
        XCTAssertTrue(web.waitForExistence(timeout: 30), app.debugDescription)
        let imageReady = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            web.images.allElementsBoundByIndex.contains { $0.frame.width > 100 && $0.frame.height > 100 }
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [imageReady], timeout: 45), .completed, app.debugDescription)
        guard let image = web.images.allElementsBoundByIndex.max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }) else { XCTFail(app.debugDescription); return app }
        image.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.2)).press(forDuration: 0.1, thenDragTo: image.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: 0.55)))
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "iPad-image-occlusion-mask"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        app.buttons["occlusion-save"].tap()
        let closed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: web)
        XCTAssertEqual(XCTWaiter.wait(for: [closed], timeout: 30), .completed, app.debugDescription)
        XCTAssertTrue(deck.waitForExistence(timeout: 30), app.debugDescription)
        let updated = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in firstNumber(deck.label) == original + 1 }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [updated], timeout: 20), .completed, deck.label)
        XCTAssertEqual(app.alerts.count, 0)
        return app
    }
    func testZImageOcclusionCanBeCreatedFromPhoto() {
        _ = createOcclusionFromPhoto()
    }
    func testImageOcclusionMaskCopyPersistsAndDiscardPreservesSavedMasks() {
        let app = createOcclusionFromPhoto()
        func findNote() {
            let menu = app.buttons["collection-menu"]
            XCTAssertTrue(menu.waitForExistence(timeout: 30)); tapTestControl(app.buttons.matching(identifier: "collection-menu"), in: app); app.buttons["browser-open"].tap()
            let search = app.searchFields.matching(NSPredicate(format: "placeholderValue BEGINSWITH %@", "検索（")).firstMatch
            XCTAssertTrue(search.waitForExistence(timeout: 20)); search.tap()
            let clear = search.buttons["Clear text"]
            if clear.exists { clear.tap(); search.tap() }
            search.typeText("image-occlusion")
            let searched = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "image-occlusion"), object: app.staticTexts["browser-results"])
            XCTAssertEqual(XCTWaiter.wait(for: [searched], timeout: 20), .completed)
        }
        func openNote() {
            let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'browser-card-'")).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 30), app.debugDescription); row.tap()
            XCTAssertTrue(app.buttons["occlusion-edit"].waitForExistence(timeout: 20), app.debugDescription)
        }
        func openMasks() -> XCUIElement {
            let button = app.buttons["occlusion-edit"]
            let form = app.collectionViews["note-form"]
            for _ in 0..<12 {
                let bounds = form.frame.insetBy(dx: 0, dy: 24)
                if button.exists && button.isHittable && bounds.contains(button.frame) { break }
                let up = !button.exists || button.frame.maxY > bounds.maxY
                form.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: up ? 0.65 : 0.35))
                    .press(forDuration: 0.1, thenDragTo: form.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: up ? 0.4 : 0.6)), withVelocity: .slow, thenHoldForDuration: 0.2)
            }
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND enabled == true"), object: button)
            XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 20), .completed, app.debugDescription)
            tapScreenFrame(button, in: app)
            let web = app.webViews.firstMatch
            XCTAssertTrue(web.waitForExistence(timeout: 30))
            let tool = web.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'duplicate' OR label CONTAINS '複製'")).firstMatch
            XCTAssertTrue(tool.waitForExistence(timeout: 60), app.debugDescription)
            XCTAssertTrue(requireTestCondition("Image occlusion canvas renders image", in: app, timeout: 30) {
                web.images.allElementsBoundByIndex.contains { $0.frame.width > 100 && $0.frame.height > 100 }
            })
            return web
        }
        // The note editor hides the mask field, as upstream does; the browser row shows its text.
        func requireMasks(_ count: Int, _ reason: String) {
            let fronts = app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH %@", "browser-front-"))
            requireTestCondition("Browser shows \(count) saved masks: \(reason)", in: app) {
                let labels = fronts.allElementsBoundByIndex.map(\.label)
                return !labels.isEmpty && labels.allSatisfy { $0.components(separatedBy: "image-occlusion:").count - 1 == count }
            }
        }
        findNote()
        requireMasks(1, "one mask was drawn")
        openNote()
        let web = openMasks()
        guard let image = web.images.allElementsBoundByIndex.max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }) else { XCTFail(app.debugDescription); return }
        image.coordinate(withNormalizedOffset: CGVector(dx: 0.37, dy: 0.37)).tap()
        let duplicate = web.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'duplicate' OR label CONTAINS '複製'")).firstMatch
        XCTAssertTrue(duplicate.waitForExistence(timeout: 20), app.debugDescription); duplicate.tap()
        app.buttons["occlusion-save"].tap()
        XCTAssertTrue(web.waitForNonExistence(timeout: 30), app.debugDescription)
        tapTestControl(app.buttons.matching(identifier: "note-save"), in: app)
        XCTAssertTrue(app.navigationBars["ノートを編集"].waitForNonExistence(timeout: 30))
        requireMasks(2, "copied masks are saved to the actual note")
        app.terminate(); app.launchArguments = []; app.launch()
        findNote()
        requireMasks(2, "the copy persists across app relaunch")
        openNote()
        let reopened = openMasks()
        guard let again = reopened.images.allElementsBoundByIndex.max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }) else { XCTFail(app.debugDescription); return }
        again.coordinate(withNormalizedOffset: CGVector(dx: 0.37, dy: 0.37)).tap()
        reopened.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'duplicate' OR label CONTAINS '複製'")).firstMatch.tap()
        app.buttons["backend-close"].tap()
        XCTAssertTrue(app.alerts["マスクの変更を破棄しますか？"].waitForExistence(timeout: 20))
        app.buttons["occlusion-continue"].firstMatch.tap()
        XCTAssertTrue(reopened.exists, "Cancel discard must keep the editor open")
        app.buttons["backend-close"].tap(); app.buttons["occlusion-discard"].firstMatch.tap()
        XCTAssertTrue(reopened.waitForNonExistence(timeout: 30))
        tapTestControl(app.buttons.matching(identifier: "note-close"), in: app)
        XCTAssertTrue(app.navigationBars["ノートを編集"].waitForNonExistence(timeout: 30))
        requireMasks(2, "discard does not replace saved masks")
        XCTAssertEqual(app.alerts.count, 0)
    }

}

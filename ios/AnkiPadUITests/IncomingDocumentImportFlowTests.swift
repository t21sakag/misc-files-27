import XCTest

final class IncomingDocumentImportFlowTests: StudyFlowTestSupport {
    private func temporaryFile(_ name: String, data: Data) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent(name)
        try data.write(to: file)
        return file
    }
    private func fixture(_ ext: String) throws -> URL {
        let source = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "received", withExtension: ext, subdirectory: "ReceivedFixtures"))
        return try temporaryFile("received." + ext, data: Data(contentsOf: source))
    }
    private func applicationWithSentinel(_ text: String) -> XCUIApplication {
        let app = makeApplication()
        app.launchArguments = []
        app.launch()
        XCTAssertTrue(app.buttons["add-note"].waitForExistence(timeout: 30))
        addUnsyncedNote(app, frontText: text)
        return app
    }
    func testReceivedAPKGImportsAfterOriginalIsRemovedAndPreservesExistingNotes() throws {
        let file = try fixture("apkg")
        let app = applicationWithSentinel("APKG existing sentinel")
        app.open(file)
        let confirm = app.buttons["incoming-import-confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 30), app.debugDescription)
        // The confirmation sheet must already own a copy. The importer must
        // also retain that lease after the sheet and original both disappear.
        try FileManager.default.removeItem(at: file)
        tapTestControl(app.buttons.matching(identifier: "incoming-import-confirm"), in: app)
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 20))
        guard completeTestPackageImport(in: app, learningProgress: false, resultPrefix: "Received APKG question") else { return }
        waitForSyncIdle(app)
        assertBrowserContains(app, text: "Received APKG question", exists: true)
        assertBrowserContains(app, text: "APKG existing sentinel", exists: true)
        app.terminate(); app.launchArguments = []; app.launch()
        XCTAssertTrue(app.buttons["collection-menu"].waitForExistence(timeout: 30))
        assertBrowserContains(app, text: "Received APKG question", exists: true)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertEqual(app.alerts.count, 0)
    }
    func testReceivedCOLPKGReplacesOnlyAfterConfirmationAndBackupRestoresPreviousNotes() throws {
        let file = try fixture("colpkg")
        let app = applicationWithSentinel("COLPKG previous sentinel")
        app.open(file)
        let replace = app.buttons["incoming-import-replace"]
        XCTAssertTrue(replace.waitForExistence(timeout: 30), app.debugDescription)
        replace.tap()
        let confirm = app.buttons.matching(identifier: "incoming-import-replace-confirm").firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 10), app.debugDescription)
        try FileManager.default.removeItem(at: file)
        confirm.tap()
        XCTAssertTrue(replace.waitForNonExistence(timeout: 20))
        waitForSyncIdle(app)
        assertBrowserContains(app, text: "Received COLPKG question", exists: true)
        assertBrowserContains(app, text: "COLPKG previous sentinel", exists: false)
        openMaintenance(app)
        let backup = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "backup-restore-")).firstMatch
        XCTAssertTrue(backup.waitForExistence(timeout: 20), app.debugDescription)
        backup.tap()
        let restore = app.buttons["backup-confirm-restore"].firstMatch
        XCTAssertTrue(restore.waitForExistence(timeout: 10)); restore.tap()
        XCTAssertTrue(app.staticTexts["バックアップを復元しました"].waitForExistence(timeout: 40), app.debugDescription)
        app.buttons["maintenance-close"].tap()
        waitForSyncIdle(app)
        assertBrowserContains(app, text: "COLPKG previous sentinel", exists: true)
        assertBrowserContains(app, text: "Received COLPKG question", exists: false)
        XCTAssertEqual(app.alerts.count, 0)
    }
    func testReceivedTSVSurvivesSourceRemovalAndImportsThroughBundledWebInterface() throws {
        let file = try temporaryFile("received.tsv", data: Data("#separator:Tab\n#html:false\nReceived TSV question\tReceived TSV answer\n".utf8))
        let app = applicationWithSentinel("TSV existing sentinel")
        app.open(file)
        let confirm = app.buttons["incoming-import-confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 30), app.debugDescription)
        try FileManager.default.removeItem(at: file)
        tapTestControl(app.buttons.matching(identifier: "incoming-import-confirm"), in: app)
        let web = try XCTUnwrap(waitForTestCardWebView(in: app, purpose: .observation))
        let load = try XCTUnwrap(waitForTestControl(web.buttons.matching(NSPredicate(format: "label == %@", "読み込む")), in: app))
        tapScreenFrame(load, in: app)
        // Real result data from the bundled ImportLogPage remains visible;
        // receiving import_done must not dismiss it before it can be read.
        let importedRow = web.staticTexts.matching(NSPredicate(format: "label == %@", "Received TSV question,Received TSV answer"))
        XCTAssertNotNil(waitForTestControl(importedRow, in: app, purpose: .observation))
        tapTestControl(app.buttons.matching(identifier: "backend-close"), in: app)
        requireTestCondition("Import log closed explicitly", in: app) {
            app.buttons.matching(identifier: "backend-close").count == 0
                && app.buttons.matching(identifier: "collection-menu").count == 1
        }
        waitForSyncIdle(app)
        assertBrowserContains(app, text: "Received TSV question", exists: true)
        assertBrowserContains(app, text: "TSV existing sentinel", exists: true)
        app.terminate(); app.launchArguments = []; app.launch()
        XCTAssertTrue(app.buttons["collection-menu"].waitForExistence(timeout: 30))
        assertBrowserContains(app, text: "Received TSV question", exists: true)
        XCTAssertEqual(app.alerts.count, 0)
    }
    func testInvalidReceivedPackageReportsFailureAndKeepsPreviousCollection() throws {
        let bytes = Data("Synthetic invalid package".utf8)
        let file = try temporaryFile("broken.apkg", data: bytes)
        let app = applicationWithSentinel("Invalid import previous sentinel")
        app.open(file)
        let confirm = app.buttons["incoming-import-confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 30), app.debugDescription)
        tapTestControl(app.buttons.matching(identifier: "incoming-import-confirm"), in: app)
        let web = try XCTUnwrap(waitForTestCardWebView(in: app, purpose: .observation))
        let loads = web.buttons.matching(NSPredicate(format: "label == %@", "読み込む"))
        let load = try XCTUnwrap(waitForTestControl(loads, in: app))
        tapScreenFrame(load, in: app)
        // The bundled error page replaces the options. It has one message and
        // its own close button (help-ok); the import log has no such button.
        // The reason itself is library text, so only its presence is checked.
        let messages = web.staticTexts.matching(NSPredicate(format: "label != %@ AND label != %@", "閉じる", ""))
        guard requireTestCondition("Bundled page reports the unreadable package", in: app, timeout: 60, condition: {
            web.buttons.matching(NSPredicate(format: "label == %@", "閉じる")).count == 1 && loads.count == 0 && messages.count > 0
        }) else { return }
        XCTAssertEqual(app.alerts.count, 0)
        tapTestControl(app.buttons.matching(identifier: "backend-close"), in: app)
        requireTestCondition("Failed import page closes", in: app) {
            app.buttons.matching(identifier: "backend-close").count == 0
                && app.buttons.matching(identifier: "collection-menu").count == 1
        }
        waitForSyncIdle(app)
        assertBrowserContains(app, text: "Invalid import previous sentinel", exists: true)
        XCTAssertEqual(try Data(contentsOf: file), bytes)
        XCTAssertEqual(app.alerts.count, 0)
    }
}

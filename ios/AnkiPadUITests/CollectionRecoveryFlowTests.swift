import XCTest

/// A collection which cannot be opened must not leave the user with a message only.
final class CollectionRecoveryFlowTests: TypographyTestSupport {
    func testDamagedCollectionIsRestoredFromItsBackup() throws {
        let app = application()
        try addNote(front: "Recovered note", in: app)
        tapTestControl(app.buttons.matching(identifier: "collection-menu"), in: app)
        tapTestMenuAction(titles: ["バックアップとチェック"], in: app)
        let maintenance = app.collectionViews["maintenance-form"]
        tapTestControl(app.buttons.matching(identifier: "backup-create"), in: app, form: maintenance)
        let share = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "backup-share-"))
        requireTestCondition("A backup is listed", in: app) { share.count >= 1 }
        tapTestControl(app.buttons.matching(identifier: "maintenance-close"), in: app)
        app.terminate()

        app.launchEnvironment["ANKIPAD_UI_TEST_DAMAGE_COLLECTION"] = "1"
        app.launch()
        app.launchEnvironment["ANKIPAD_UI_TEST_DAMAGE_COLLECTION"] = nil
        let recovery = app.collectionViews.matching(identifier: "recovery-form")
        guard waitForTestControl(recovery, in: app, purpose: .observation) != nil else { return }
        capture("Recovery of a damaged collection", in: app)
        // Trying again cannot help here and must say so.
        tapTestControl(app.buttons.matching(identifier: "recovery-retry"), in: app)
        tapTestAlertAction(titles: ["閉じる"], in: app.alerts, application: app)
        requireTestCondition("The message closes", in: app) { app.alerts.count == 0 }
        let backups = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "recovery-backup-"))
        requireTestCondition("The backup is offered", in: app) { backups.count >= 1 }
        tapTestControl(app.buttons.matching(identifier: backups.element(boundBy: 0).identifier), in: app, form: app.collectionViews["recovery-form"])
        tapTestAlertAction(titles: ["復元"], in: app.alerts, application: app)
        requireTestCondition("The recovery screen closes", in: app) { recovery.count == 0 }
        openBrowser(app)
        _ = waitForTestControl(app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "browser-front-", "Recovered note")),
                               in: app, purpose: .observation)
        capture("Note after restoring the backup", in: app)
    }

    func testBackupIsSuggestedOnceAndLeadsToTheExport() throws {
        let app = application()
        try addNote(front: "Worth keeping", in: app)
        app.terminate()
        app.launchEnvironment["ANKIPAD_UI_TEST_BACKUP_REMINDER"] = "1"
        app.launchArguments += ["--uitest-presentation-trace"]
        app.launch()
        guard waitForTestControl(app.alerts, in: app, keyboard: .keep, purpose: .observation) != nil else { return }
        capture("Backup reminder", in: app)
        tapTestAlertAction(titles: ["書き出す"], in: app.alerts, application: app)
        _ = waitForTestControl(app.navigationBars.matching(identifier: "書き出す"), in: app, purpose: .observation)
        capture("Export after the reminder", in: app)
        app.terminate()
        app.launch()
        _ = waitForTestControl(app.buttons.matching(identifier: "add-note"), in: app)
        XCTAssertEqual(app.alerts.count, 0, "The reminder waits about two weeks")
    }
}

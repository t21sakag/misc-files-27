import XCTest

/// Both reminders repeat weekly at the same time, so their rows have no fixed
/// order. The first runs every day; the second leaves out some weekdays.
final class ReminderListFlowTests: ReminderFlowTestSupport {
    private let everyDay = "毎日"
    private let withoutSunday = "月 火 水 木 金 土"

    private func rows(_ days: String? = nil, in app: XCUIApplication) -> XCUIElementQuery {
        let all = app.collectionViews["reminder-list"].buttons
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "reminder-row-"))
        guard let days else { return all }
        return all.matching(NSPredicate(format: "label ENDSWITH %@", days))
    }

    private func expectRows(_ days: [String], in app: XCUIApplication) {
        requireTestCondition("Reminder list shows exactly \(days)", in: app) {
            self.rows(in: app).count == days.count && days.allSatisfy { self.rows($0, in: app).count == 1 }
        }
    }

    private func openRow(_ days: String, in app: XCUIApplication) {
        tapTestControl(rows(days, in: app), in: app, form: app.collectionViews["reminder-list"])
        requireTestCondition("Reminder opens for editing", in: app) {
            app.collectionViews["reminder-form"].isHittable
                && app.navigationBars.matching(identifier: "リマインダーを編集").count == 1
        }
    }

    private func addReminder(withoutSunday: Bool, in app: XCUIApplication) {
        openReminderList(in: app)
        let list = app.collectionViews["reminder-list"]
        tapTestControl(list.buttons.matching(identifier: "reminder-add"), in: app, form: list)
        requireTestCondition("A new reminder form opens", in: app) {
            app.collectionViews["reminder-form"].isHittable
                && app.navigationBars.matching(identifier: "リマインダーを追加").count == 1
        }
        if withoutSunday { setReminderSwitch("reminder-weekday-1", enabled: false, in: app) }
        changeReminderMinimum(increment: false, expected: 0, in: app) // No condition: one weekly request per day.
        saveReminderSettings(in: app)
    }

    private func applicationWithTwoReminders() -> XCUIApplication {
        let app = makeApplication()
        app.launchArguments = ["--uitest-reminders"]
        app.launch()
        addReminder(withoutSunday: false, in: app)
        addReminder(withoutSunday: true, in: app)
        openReminderList(in: app)
        expectRows([everyDay, withoutSunday], in: app)
        return app
    }

    /// Requests per weekday from the operating system for every saved reminder.
    private func scheduledDays(in app: XCUIApplication) throws -> [Int: Int] {
        let pending = try readReminderSchedule(in: app).pending
        XCTAssertTrue(pending.allSatisfy { $0["repeats"] as? Bool == true })
        return Dictionary(pending.compactMap { $0["weekday"] as? Int }.map { ($0, 1) }, uniquingKeysWith: +)
    }

    func testAddingSecondReminderKeepsBothAfterRelaunch() throws {
        let app = applicationWithTwoReminders()
        relaunchTestApplication(app, arguments: ["--uitest-reminders"])
        openReminderList(in: app)
        expectRows([everyDay, withoutSunday], in: app)
        openRow(withoutSunday, in: app)
        XCTAssertEqual(try scheduledDays(in: app), [1: 1, 2: 2, 3: 2, 4: 2, 5: 2, 6: 2, 7: 2])
        XCTAssertFalse(app.alerts.element.exists)
    }

    func testEditingSecondReminderLeavesFirstUnchanged() throws {
        let app = applicationWithTwoReminders()
        openRow(withoutSunday, in: app)
        setReminderSwitch("reminder-weekday-7", enabled: false, in: app)
        saveReminderSettings(in: app)
        openReminderList(in: app)
        expectRows([everyDay, "月 火 水 木 金"], in: app)
        openRow(everyDay, in: app)
        XCTAssertEqual(try scheduledDays(in: app), [1: 1, 2: 2, 3: 2, 4: 2, 5: 2, 6: 2, 7: 1])
        XCTAssertFalse(app.alerts.element.exists)
    }

    func testDeletingSecondReminderKeepsFirstScheduled() throws {
        let app = applicationWithTwoReminders()
        openRow(withoutSunday, in: app)
        tapTestControl(app.buttons.matching(identifier: "reminder-delete"), in: app,
                       form: app.collectionViews["reminder-form"])
        tapTestAlertAction("reminder-delete-confirm", in: app.popovers.sheets, application: app)
        requireTestCondition("Deleting returns to the reminder list", in: app) {
            !app.collectionViews["reminder-form"].exists && app.collectionViews["reminder-list"].exists
        }
        expectRows([everyDay], in: app)
        openRow(everyDay, in: app)
        XCTAssertEqual(try scheduledDays(in: app), [1: 1, 2: 1, 3: 1, 4: 1, 5: 1, 6: 1, 7: 1])
        XCTAssertFalse(app.alerts.element.exists)
    }
}

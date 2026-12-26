import SwiftUI

extension StudyModel {
    private var backupReminderKey: String { profilePreferenceKey("backupReminder") }
    var backupReminder: BackupReminder {
        get { UserDefaults.standard.data(forKey: backupReminderKey).flatMap { try? JSONDecoder().decode(BackupReminder.self, from: $0) } ?? BackupReminder() }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: backupReminderKey) }
    }
    /// Once after opening a collection.
    func checkBackupReminder() async {
        guard checkedBackupReminder != currentProfileID else { return }
        checkedBackupReminder = currentProfileID
        #if DEBUG
        // Other tests must not meet a question which depends on the date.
        if UITestIsolation.namespace() != nil, ProcessInfo.processInfo.environment["ANKIPAD_UI_TEST_BACKUP_REMINDER"] != "1" { return }
        #endif
        guard backupReminder.isDue(now: Date(), loggedIn: account != nil, syncsAutomatically: automaticSyncEnabled, lastSync: lastSync),
              let cards = try? await engine.call("SearchService.SearchCards", ["search": ""])["ids"] as? [Any], !cards.isEmpty else { return }
        backupReminderDue = true
    }
}

struct BackupReminderPrompt: ViewModifier {
    @ObservedObject var model: StudyModel
    let export: () -> Void
    @State private var disabling = false
    func body(content: Content) -> some View {
        content
            .alert(AppText.localized("コレクションをバックアップしましょう"), isPresented: $model.backupReminderDue.changesOnly) {
                Button(model.account == nil ? AppText.localized("書き出す") : AppText.localized("同期")) {
                    // Left to SwiftUI, the alert would clear this while the page opened below is already being drawn (51925144013).
                    model.backupReminderDue = false
                    model.backupReminder.postpone(from: Date(), dismissed: false)
                    if model.account == nil { export() } else { model.synchronize() }
                }
                if model.backupReminder.canDisable { Button(AppText.localized("今後は表示しない"), role: .destructive) { model.backupReminderDue = false; disabling = true } }
                Button(AppText.localized("あとで"), role: .cancel) { model.backupReminder.postpone(from: Date(), dismissed: true) }
            } message: { Text(AppText.localized("しばらくバックアップしていません。データを失わないように、今のうちに保存してください。")) }
            .alert(AppText.localized("今後は表示しませんか？"), isPresented: $disabling) {
                Button(AppText.localized("今後は表示しない"), role: .destructive) { model.backupReminder.disable() }
                Button(AppText.localized("キャンセル"), role: .cancel) { model.backupReminder.postpone(from: Date(), dismissed: true) }
            } message: { Text(AppText.localized("アプリを削除すると、コレクションと自動バックアップもiPadから消えます。")) }
    }
}

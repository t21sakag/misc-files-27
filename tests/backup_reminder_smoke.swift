import Foundation

@main struct BackupReminderSmoke {
    static func main() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000), day = 86_400.0
        var reminder = BackupReminder()
        func due(_ loggedIn: Bool, _ automatic: Bool = false, last: Double? = nil, at time: Date) -> Bool {
            reminder.isDue(now: time, loggedIn: loggedIn, syncsAutomatically: automatic, lastSync: last.map { time.addingTimeInterval(-$0 * day) })
        }
        precondition(due(false, at: now) && due(true, at: now) && due(true, last: 7, at: now))
        precondition(!due(true, last: 6.9, at: now) && !due(true, true, last: 400, at: now))
        precondition(due(false, true, at: now)) // Without an account nothing syncs, whatever the setting says.
        reminder.postpone(from: now, dismissed: true, days: 13)
        precondition(!due(false, at: now.addingTimeInterval(12.9 * day)) && due(false, at: now.addingTimeInterval(13 * day)) && !reminder.canDisable)
        reminder.postpone(from: now, dismissed: false, days: 13)
        precondition(!reminder.canDisable)
        reminder.postpone(from: now, dismissed: true)
        precondition(reminder.canDisable && reminder.next >= now.addingTimeInterval(13 * day) && reminder.next <= now.addingTimeInterval(16 * day))
        reminder.disable()
        precondition(!due(false, at: now.addingTimeInterval(400 * day)))
        let kept = try JSONDecoder().decode(BackupReminder.self, from: JSONEncoder().encode(reminder))
        precondition(kept == reminder)
        print("PASS: backup reminder conditions, intervals, disabling and storage")
    }
}

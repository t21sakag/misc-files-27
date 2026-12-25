import Foundation

/// When to suggest a backup, with upstream's intervals. Deleting an app deletes its collection and automatic backups too.
struct BackupReminder: Codable, Equatable {
    private(set) var dismissals = 0
    private(set) var disabled = false
    private(set) var next = Date.distantPast
    private static let day: TimeInterval = 86_400
    /// Offered only to someone who has put it off more than once.
    var canDisable: Bool { dismissals > 1 }
    /// An account which syncs by itself needs no reminder.
    func isDue(now: Date, loggedIn: Bool, syncsAutomatically: Bool, lastSync: Date?) -> Bool {
        guard !disabled, next <= now else { return false }
        guard loggedIn else { return true }
        return !syncsAutomatically && now.timeIntervalSince(lastSync ?? .distantPast) >= 7 * Self.day
    }
    mutating func postpone(from now: Date, dismissed: Bool, days: Int = .random(in: 13...16)) {
        if dismissed { dismissals += 1 }
        next = now.addingTimeInterval(Double(days) * Self.day)
    }
    mutating func disable() { disabled = true; dismissals = 0 }
}

import Foundation

struct ReviewReminderConfigurationError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

struct ReviewReminderConfiguration: Codable, Identifiable, Equatable {
    var id = "default"
    var enabled = false
    var hour = 19
    var minute = 0
    var weekdays = [1, 2, 3, 4, 5, 6, 7]
    var sound = true
    var requestIDs: [String] = []
    /// When each reservation for a single day is shown. It leaves the system's list then.
    var requestDates: [String: Date]?
    var minimumDue = 0
    var deckID: String?
    var onlyIfNoReviews = false
    var conditional: Bool { minimumDue > 0 || deckID != nil || onlyIfNoReviews }
    init() {}
    private enum CodingKeys: String, CodingKey { case id, enabled, hour, minute, weekdays, sound, requestIDs, requestDates, minimumDue, deckID, onlyIfNoReviews }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? "default"
        enabled = try c.decode(Bool.self, forKey: .enabled)
        hour = try c.decode(Int.self, forKey: .hour)
        minute = try c.decode(Int.self, forKey: .minute)
        weekdays = try c.decode([Int].self, forKey: .weekdays)
        sound = try c.decode(Bool.self, forKey: .sound)
        requestIDs = try c.decode([String].self, forKey: .requestIDs)
        requestDates = try c.decodeIfPresent([String: Date].self, forKey: .requestDates)
        minimumDue = try c.decodeIfPresent(Int.self, forKey: .minimumDue) ?? 0
        deckID = try c.decodeIfPresent(String.self, forKey: .deckID)
        onlyIfNoReviews = try c.decodeIfPresent(Bool.self, forKey: .onlyIfNoReviews) ?? false
    }
    /// The reservations the system should still hold.
    func outstandingRequests(at now: Date) -> [String] { requestIDs.filter { (requestDates?[$0] ?? .distantFuture) > now } }
    /// Same defaults as upstream: on, and quiet when nothing is due.
    static func new(deckID: String?) -> Self {
        var value = Self()
        value.id = UUID().uuidString; value.enabled = true; value.minimumDue = 1; value.deckID = deckID
        return value
    }
    /// Versions with a single reminder per profile stored it under another key.
    static func list(stored: Data?, legacy: Data?) throws -> [Self] {
        if let stored { return try JSONDecoder().decode([Self].self, from: stored) }
        return try legacy.map { [try JSONDecoder().decode(Self.self, from: $0)] } ?? []
    }
    func validate() throws {
        guard (0...100000).contains(minimumDue), deckID == nil || (Int64(deckID!) ?? 0) > 0 else {
            throw ReviewReminderConfigurationError(message: AppText.localized("通知の枚数と対象デッキを確認してください。"))
        }

        guard (0...23).contains(hour), (0...59).contains(minute), (!enabled || !weekdays.isEmpty),
              weekdays.allSatisfy({ (1...7).contains($0) }), Set(weekdays).count == weekdays.count else {
            throw ReviewReminderConfigurationError(message: AppText.localized("通知の時刻または曜日を確認してください。"))
        }
    }
}

/// iPadOS keeps at most 64 pending notifications for the whole app.
enum ReviewReminderRequestBudget {
    static let maximumPendingRequests = 60
    static let systemLimit = 64
}

/// Which notifications to reserve now for all reminders of a profile. Conditions
/// cannot be checked while the app is closed, so counts are predicted.
enum ReviewReminderPlan {
    /// Days with their own notification. A monthly one takes over afterwards.
    static let days = 24
    struct Item {
        let config: ReviewReminderConfiguration
        let forecasts: [ReviewReminderForecast]
    }
    enum Trigger: Equatable { case weekly(Int), date(Date), monthly(Int) }
    struct Entry: Equatable {
        let reminderID: String
        let trigger: Trigger
        let dueCount: Int?
    }

    static func entries(_ items: [Item], limit: Int, now: Date, calendar: Calendar = .current) throws -> [Entry] {
        var fixed: [Entry] = [], dated: [(date: Date, entry: Entry)] = [], endings: [Entry] = []
        for item in items where item.config.enabled {
            let config = item.config
            guard config.conditional else {
                fixed += config.weekdays.sorted().map { Entry(reminderID: config.id, trigger: .weekly($0), dueCount: nil) }
                continue
            }
            guard let last = item.forecasts.last else { continue }
            // Without studying, the cards due on the last predicted day stay due.
            let later = ReviewReminderDates.upcoming(config, now: now, calendar: calendar, days: days).filter { $0 > last.date }
                .map { ReviewReminderForecast(date: $0, dueCount: last.dueCount, reviewed: false) }
            dated += (item.forecasts + later).filter { $0.matches(config) }.map { ($0.date, Entry(reminderID: config.id, trigger: .date($0.date), dueCount: $0.dueCount)) }
            if let count = last.dueCount, count >= config.minimumDue {
                endings.append(Entry(reminderID: config.id, trigger: .monthly(monthlyDay(config, now: now, calendar: calendar)), dueCount: nil))
            }
        }
        let room = limit - fixed.count - endings.count
        guard room >= 0, room > 0 || dated.isEmpty else {
            throw ReviewReminderConfigurationError(message: AppText.localized("通知の予約枠が足りません。既存の予約は変更していません。リマインダーの数か通知する曜日を減らしてから、もう一度保存してください。"))
        }
        let nearest = dated.sorted { ($0.date, $0.entry.reminderID) < ($1.date, $1.entry.reminderID) }.prefix(room).map(\.entry)
        return fixed + nearest + endings
    }
    /// A repeating notification cannot start later, but the first occurrence of this
    /// day of the month is after the last dated notification.
    static func monthlyDay(_ config: ReviewReminderConfiguration, now: Date, calendar: Calendar = .current) -> Int {
        let today = calendar.startOfDay(for: now)
        let candidates = (days..<(days + 4)).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
            .filter { calendar.component(.day, from: $0) <= 28 }
        // Its first occurrence falls on a chosen weekday when one is in reach.
        let chosen = candidates.first { config.weekdays.contains(calendar.component(.weekday, from: $0)) } ?? candidates.first
        return chosen.map { calendar.component(.day, from: $0) } ?? 1
    }
}

struct ReviewReminderForecast {
    let date: Date
    let dueCount: Int?
    let reviewed: Bool
    func matches(_ config: ReviewReminderConfiguration) -> Bool {
        guard let dueCount else { return false }
        return dueCount >= config.minimumDue && (!config.onlyIfNoReviews || !reviewed)
    }
}
enum ReviewReminderDates {
    static func upcoming(_ config: ReviewReminderConfiguration, now: Date, calendar: Calendar = .current, days: Int = 14) -> [Date] {
        (0..<days).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now)),
                  config.weekdays.contains(calendar.component(.weekday, from: day)),
                  let date = calendar.date(bySettingHour: config.hour, minute: config.minute, second: 0, of: day), date > now else { return nil }
            return date
        }
    }
}

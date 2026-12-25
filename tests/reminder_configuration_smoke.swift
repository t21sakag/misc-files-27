import Foundation

@main struct ReminderConfigurationSmoke {
    static func main() throws {
        func rejects(_ config: ReviewReminderConfiguration) -> Bool {
            do { try config.validate(); return false } catch { return true }
        }
        var config = ReviewReminderConfiguration()
        try config.validate()
        config.weekdays = []
        try config.validate() // An empty day selection must not prevent disabling reminders.
        config.enabled = true
        precondition(rejects(config))
        config.weekdays = [1, 7]
        config.hour = 23; config.minute = 59
        config.sound = false; config.requestIDs = ["ankipad.review.default.fixture.1", "ankipad.review.default.fixture.7"]
        try config.validate()
        let restored = try JSONDecoder().decode(ReviewReminderConfiguration.self, from: JSONEncoder().encode(config))
        try restored.validate()
        precondition(restored.enabled && restored.hour == 23 && restored.minute == 59)
        precondition(restored.weekdays == [1, 7] && !restored.sound && restored.requestIDs == config.requestIDs)
        config.weekdays = [1, 1]
        precondition(rejects(config))
        config.weekdays = [0, 8]
        precondition(rejects(config))
        config.weekdays = [2]; config.hour = 24
        precondition(rejects(config))
        config.hour = 0; config.minute = -1
        precondition(rejects(config))
        let legacy = Data(#"{"enabled":true,"hour":19,"minute":0,"weekdays":[1,7],"sound":false,"requestIDs":["legacy-first","legacy-second"]}"#.utf8)
        let oldConfig = try JSONDecoder().decode(ReviewReminderConfiguration.self, from: legacy)
        try oldConfig.validate()
        precondition(oldConfig.enabled && oldConfig.weekdays == [1,7] && oldConfig.requestIDs == ["legacy-first","legacy-second"])
        precondition(oldConfig.minimumDue == 0 && oldConfig.deckID == nil && !oldConfig.onlyIfNoReviews && !oldConfig.conditional)
        var conditions = oldConfig
        conditions.minimumDue = 2
        precondition(conditions.conditional)
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        precondition(!ReviewReminderForecast(date: now, dueCount: 1, reviewed: false).matches(conditions))
        precondition(ReviewReminderForecast(date: now, dueCount: 2, reviewed: false).matches(conditions))
        conditions.onlyIfNoReviews = true
        precondition(!ReviewReminderForecast(date: now, dueCount: 3, reviewed: true).matches(conditions))
        precondition(!ReviewReminderForecast(date: now, dueCount: nil, reviewed: false).matches(conditions))
        conditions.weekdays = [1,2,3,4,5,6,7]
        var utc = Calendar(identifier: .gregorian); utc.timeZone = TimeZone(secondsFromGMT: 0)!
        let dates = ReviewReminderDates.upcoming(conditions, now: now, calendar: utc)
        precondition(!dates.isEmpty && dates.count <= 14 && dates.allSatisfy { $0 > now })
        // Several reminders share one system-wide limit.
        func plan(_ items: [(ReviewReminderConfiguration, [ReviewReminderForecast])], limit: Int = 60) throws -> [ReviewReminderPlan.Entry] {
            try ReviewReminderPlan.entries(items.map { ReviewReminderPlan.Item(config: $0.0, forecasts: $0.1) }, limit: limit, now: now, calendar: utc)
        }
        func forecasts(_ config: ReviewReminderConfiguration, count: Int?) -> [ReviewReminderForecast] {
            ReviewReminderDates.upcoming(config, now: now, calendar: utc).map { ReviewReminderForecast(date: $0, dueCount: count, reviewed: false) }
        }
        var weekly = ReviewReminderConfiguration(); weekly.enabled = true; weekly.id = "weekly"; weekly.weekdays = [2, 4]
        var deck = ReviewReminderConfiguration(); deck.enabled = true; deck.id = "deck"; deck.deckID = "5"; deck.minimumDue = 3
        var entries = try plan([(weekly, [])])
        precondition(entries.map(\.trigger) == [.weekly(2), .weekly(4)] && entries.allSatisfy { $0.reminderID == "weekly" })
        entries = try plan([(deck, forecasts(deck, count: 4))])
        let dated = entries.compactMap { entry -> Date? in if case .date(let date) = entry.trigger { return date }; return nil }
        precondition(dated.count > 14 && dated == dated.sorted() && Set(dated).count == dated.count, "Unopened days use the last forecast")
        precondition(entries.first?.dueCount == 4)
        // The reservation never ends: a monthly notice starts after the last date and repeats.
        guard case .monthly(let day)? = entries.last?.trigger else { preconditionFailure("The reminder stops when the app is not opened") }
        let next = utc.nextDate(after: now, matching: DateComponents(day: day, hour: 19, minute: 0), matchingPolicy: .nextTime)!
        precondition((1...28).contains(day) && next > dated.last! && next < utc.date(byAdding: .day, value: 28, to: now)!)
        let check1 = try plan([(deck, forecasts(deck, count: 2))]).isEmpty
        precondition(check1, "Too few cards")
        let check2 = try plan([(deck, forecasts(deck, count: nil))]).isEmpty
        precondition(check2, "A deleted deck")
        var disabled = weekly; disabled.enabled = false
        let check3 = try plan([(disabled, [])]).isEmpty
        precondition(check3)
        for start in 0..<400 { // Every calendar position, including short months.
            let current = utc.date(byAdding: .day, value: start, to: now)!
            let last = ReviewReminderDates.upcoming(deck, now: current, calendar: utc, days: ReviewReminderPlan.days).last!
            let day = ReviewReminderPlan.monthlyDay(deck, now: current, calendar: utc)
            let next = utc.nextDate(after: current, matching: DateComponents(day: day, hour: 19, minute: 0), matchingPolicy: .nextTime)!
            precondition(next > last && day <= 28, "\(current)")
            // When the four possible days include a chosen weekday, the notice starts on it.
            var weekday = deck; weekday.weekdays = [2]
            let start = utc.startOfDay(for: current)
            let reachable = (ReviewReminderPlan.days..<(ReviewReminderPlan.days + 4)).map { utc.date(byAdding: .day, value: $0, to: start)! }
                .first { utc.component(.weekday, from: $0) == 2 && utc.component(.day, from: $0) <= 28 }
            let chosen = ReviewReminderPlan.monthlyDay(weekday, now: current, calendar: utc)
            precondition(reachable.map { utc.component(.day, from: $0) == chosen } ?? (chosen <= 28), "\(current)")
        }
        // The nearest dates win when there is not enough room; nothing is silently dropped entirely.
        var second = deck; second.id = "second"; second.hour = 7
        entries = try plan([(deck, forecasts(deck, count: 4)), (second, forecasts(second, count: 4)), (weekly, [])], limit: 20)
        precondition(entries.count == 20 && Set(entries.map(\.reminderID)) == ["deck", "second", "weekly"])
        let kept = entries.compactMap { entry -> Date? in if case .date(let date) = entry.trigger { return date }; return nil }
        precondition(kept.count == 16 && kept.max()! < utc.date(byAdding: .day, value: 9, to: now)!)
        do { _ = try plan([(weekly, []), (deck, forecasts(deck, count: 4))], limit: 2); preconditionFailure("No room") } catch is ReviewReminderConfigurationError {}

        // One reminder per profile was stored before; it becomes the first of the list.
        let migrated = try ReviewReminderConfiguration.list(stored: nil, legacy: legacy)
        precondition(migrated.count == 1 && migrated[0].id == "default" && migrated[0].weekdays == [1, 7])
        let check4 = try ReviewReminderConfiguration.list(stored: try JSONEncoder().encode([deck, weekly]), legacy: legacy).map(\.id) == ["deck", "weekly"]
        precondition(check4)
        let check5 = try ReviewReminderConfiguration.list(stored: nil, legacy: nil).isEmpty
        precondition(check5)
        let created = ReviewReminderConfiguration.new(deckID: "9")
        precondition(created.enabled && created.minimumDue == 1 && created.deckID == "9" && created.id != ReviewReminderConfiguration.new(deckID: nil).id)
        let extended = try JSONDecoder().decode(ReviewReminderConfiguration.self, from: JSONEncoder().encode(conditions))
        precondition(extended.minimumDue == 2 && extended.onlyIfNoReviews)
        print("PASS: reminder disabling with empty days, enabled-day validation and schedule persistence")
    }
}

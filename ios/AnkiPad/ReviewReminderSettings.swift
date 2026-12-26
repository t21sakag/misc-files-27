import SwiftUI
import UserNotifications

#if DEBUG
/// Read-only service preflight in the actual installed app identity. This
/// neither requests authorization nor creates, replaces or removes requests.
struct NotificationReadinessApp: App {
    var body: some Scene {
        WindowGroup { Color.clear.task { await inspect() } }
    }

    @MainActor private func inspect() async {
        guard let namespace = UITestIsolation.namespace(), let root = UITestIsolation.support(),
              let bundle = Bundle.main.bundleIdentifier else { return }
        do {
            try UITestIsolation.prepare()
            let output = root.appendingPathComponent("notification-service.json")
            func write(_ phase: String, status: Int? = nil, pending: Int? = nil) throws {
                var record: [String: Any] = ["version": 1, "namespace": namespace,
                                             "bundle": bundle, "phase": phase]
                if let status { record["authorizationStatus"] = status }
                if let pending { record["pendingCount"] = pending }
                try JSONSerialization.data(withJSONObject: record, options: [.sortedKeys])
                    .write(to: output, options: .atomic)
            }
            try write("notificationSettings")
            let center = UNUserNotificationCenter.current()
            let settings = await center.notificationSettings()
            try write("pendingNotificationRequests", status: settings.authorizationStatus.rawValue)
            let pending = await center.pendingNotificationRequests()
            try write("complete", status: settings.authorizationStatus.rawValue, pending: pending.count)
        } catch {
            NSLog("Notification readiness probe failed: %@", String(describing: error))
        }
    }
}

@MainActor final class ReminderSaveDiagnostics: ObservableObject {
    static let shared = ReminderSaveDiagnostics()
    @Published var phase = "idle"
    func record(_ phase: String) {
        guard UITestIsolation.namespace() != nil, ProcessInfo.processInfo.arguments.contains("--uitest-reminders") else { return }
        self.phase = phase
        NSLog("reminder.save.trace %@", phase)
    }
}
#endif

@MainActor enum ReviewReminderStore {
    private static func record(_ phase: String) {
        #if DEBUG
        ReminderSaveDiagnostics.shared.record(phase)
        #endif
    }
    private static var saving = false
    private static var generations: [String: UUID] = [:]
    private static func key(_ profileID: String) -> String { "reviewReminders." + profileID }
    private static func legacyKey(_ profileID: String) -> String { "reviewReminder." + profileID }
    private static func prefix(_ profileID: String) -> String {
        var value = "ankipad.review." + profileID + "."
        #if DEBUG
        if let namespace = UITestIsolation.namespace() { value += "uitest." + namespace + "." }
        #endif
        return value
    }
    #if DEBUG
    // Read the OS schedule, not reconstructed settings. No mutation/injection.
    static func testSchedule(profileID: String) async throws -> String {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        let requests = await center.pendingNotificationRequests()
        let records: [[String: Any]] = requests.filter { $0.identifier.hasPrefix(prefix(profileID)) }.map { request in
            let trigger = request.trigger as? UNCalendarNotificationTrigger
            return ["id": request.identifier, "profileID": request.content.userInfo["profileID"] as? String ?? "",
                    "weekday": trigger?.dateComponents.weekday ?? -1, "hour": trigger?.dateComponents.hour ?? -1,
                    "minute": trigger?.dateComponents.minute ?? -1, "year": trigger?.dateComponents.year ?? -1, "month": trigger?.dateComponents.month ?? -1, "day": trigger?.dateComponents.day ?? -1, "repeats": trigger?.repeats ?? false,
                    "sound": request.content.sound != nil]
        }
        let configs = try load(profileID: profileID)
        let data = try JSONSerialization.data(withJSONObject: ["pending": records, "savedIDs": configs.flatMap(\.requestIDs),
            "authorizationStatus": settings.authorizationStatus.rawValue,
            "alertSetting": settings.alertSetting.rawValue, "soundSetting": settings.soundSetting.rawValue], options: [.sortedKeys])
        return String(decoding: data, as: UTF8.self)
    }
    #endif
    static func load(profileID: String) throws -> [ReviewReminderConfiguration] {
        let defaults = UserDefaults.standard
        let configs = try ReviewReminderConfiguration.list(stored: defaults.data(forKey: key(profileID)), legacy: defaults.data(forKey: legacyKey(profileID)))
        for config in configs { try config.validate() }
        return configs
    }
    static func snoozeIdentifier(profileID: String, reminderID: String) -> String { prefix(profileID) + reminderID + ".snooze" }

    /// Replaces every reminder of a profile and its reservations, or changes nothing.
    static func save(_ desired: [ReviewReminderConfiguration], profile: StudyProfile, engine: Engine, requestPermission: Bool = true) async throws {
        for config in desired { try config.validate() }
        guard !saving else { throw EngineError(message: AppText.localized("ほかの通知設定を保存中です。少し待ってから、もう一度保存してください。")) }
        saving = true
        record("begin")
        let generation = UUID()
        generations[profile.id] = generation
        defer { saving = false; record("finished") }
        record("load previous configuration")
        let old = try load(profileID: profile.id)
        record("create notification center")
        let center = UNUserNotificationCenter.current()
        record("notification center ready")
        var next = desired
        for index in next.indices { next[index].requestIDs = []; next[index].requestDates = nil }
        var requests: [UNNotificationRequest] = []
        let pending = await center.pendingNotificationRequests()
        let previous = Set(old.flatMap(\.requestIDs).filter { $0.hasPrefix(prefix(profile.id)) })
        if desired.contains(where: \.enabled) {
            let granted: Bool
            if requestPermission {
                record("await authorization settings")
                let settings = await center.notificationSettings()
                record("await authorization; status=" + String(settings.authorizationStatus.rawValue))
                granted = try await center.requestAuthorization(options: [.alert, .sound])
                record("authorization returned; granted=" + String(granted))
            }
            else {
                let status = await center.notificationSettings().authorizationStatus
                granted = status == .authorized || status == .provisional || status == .ephemeral
            }
            guard granted else { throw EngineError(message: AppText.localized("通知が許可されていません。iPadの設定からAnkiPadの通知を許可してください。")) }
            record("await forecast")
            let now = Date()
            var items: [ReviewReminderPlan.Item] = [], deckNames: [String: String] = [:]
            for config in desired where config.enabled {
                items.append(ReviewReminderPlan.Item(config: config, forecasts: config.conditional ? try await engine.reminderForecast(config, now: now) : []))
                if let id = config.deckID { deckNames[id] = try await engine.reminderDeckName(id) }
            }
            let others = Set(pending.map(\.identifier)).subtracting(previous)
            let entries = try ReviewReminderPlan.entries(items, limit: ReviewReminderRequestBudget.maximumPendingRequests - others.count, now: now)
            let batch = UUID().uuidString
            for (number, entry) in entries.enumerated() {
                guard let index = next.firstIndex(where: { $0.id == entry.reminderID }) else { continue }
                let identifier = prefix(profile.id) + batch + "." + String(number)
                requests.append(UNNotificationRequest(identifier: identifier,
                    content: content(next[index], entry: entry, profile: profile, deckName: next[index].deckID.flatMap { deckNames[$0] }),
                    trigger: trigger(next[index], entry: entry)))
                next[index].requestIDs.append(identifier)
                if case .date(let date) = entry.trigger { next[index].requestDates = (next[index].requestDates ?? [:]).merging([identifier: date]) { $1 } }
            }
        }
        try Task.checkCancellation()
        guard generations[profile.id] == generation else { throw CancellationError() }
        let replaced = pending.filter { previous.contains($0.identifier) }
        // Old reservations stay until the new ones exist, unless both cannot fit.
        let removesFirst = pending.count + requests.count > ReviewReminderRequestBudget.systemLimit
        if removesFirst { center.removePendingNotificationRequests(withIdentifiers: Array(previous)) }
        do {
            for (index, request) in requests.enumerated() {
                try Task.checkCancellation()
                record("await OS add " + String(index))
                try await center.add(request)
            }
            try Task.checkCancellation()
            guard generations[profile.id] == generation else { throw CancellationError() }
            UserDefaults.standard.set(try JSONEncoder().encode(next), forKey: key(profile.id))
            UserDefaults.standard.removeObject(forKey: legacyKey(profile.id))
        } catch {
            #if DEBUG
            // Synthetic-test diagnostics retain the native error identity,
            // without logging request content or changing the save result.
            let nativeError = error as NSError
            record("OS add failed; domain=" + nativeError.domain + "; code=" + String(nativeError.code))
            if let underlying = nativeError.userInfo[NSUnderlyingErrorKey] as? NSError {
                record("OS add underlying; domain=" + underlying.domain + "; code=" + String(underlying.code))
            }
            #endif
            center.removePendingNotificationRequests(withIdentifiers: requests.map(\.identifier))
            // A deleted profile must not get its notifications back.
            if removesFirst, generations[profile.id] == generation { for request in replaced { try? await center.add(request) } }
            throw error
        }
        center.removePendingNotificationRequests(withIdentifiers: Array(previous))
        center.removeDeliveredNotifications(withIdentifiers: Array(previous))
        let active = Set(desired.filter(\.enabled).map(\.id))
        center.removePendingNotificationRequests(withIdentifiers: old.map(\.id).filter { !active.contains($0) }
            .map { snoozeIdentifier(profileID: profile.id, reminderID: $0) })
    }
    private static func trigger(_ config: ReviewReminderConfiguration, entry: ReviewReminderPlan.Entry) -> UNCalendarNotificationTrigger {
        switch entry.trigger {
        case .weekly(let weekday):
            return UNCalendarNotificationTrigger(dateMatching: DateComponents(hour: config.hour, minute: config.minute, weekday: weekday), repeats: true)
        case .date(let date):
            return UNCalendarNotificationTrigger(dateMatching: Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date), repeats: false)
        case .monthly(let day):
            return UNCalendarNotificationTrigger(dateMatching: DateComponents(day: day, hour: config.hour, minute: config.minute), repeats: true)
        }
    }
    private static func content(_ config: ReviewReminderConfiguration, entry: ReviewReminderPlan.Entry, profile: StudyProfile, deckName: String?) -> UNNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = deckName.map { AppText.localized("「\(String($0))」の学習の時間です") } ?? AppText.localized("学習の時間です")
        switch entry.trigger {
        case .weekly: content.body = AppText.localized("\(profile.name)のカードを復習しましょう。")
        case .date: content.body = AppText.localized("学習するカードが\(entry.dueCount ?? 0)枚あります。")
        case .monthly: content.body = AppText.localized("学習するカードがたまっています。アプリを開くと、通知の予定を更新します。")
        }
        if config.sound { content.sound = .default }
        content.categoryIdentifier = ReviewNotificationAction.category
        content.threadIdentifier = config.id
        var info = ["profileID": profile.id, "reminderID": config.id]
        info["deckID"] = config.deckID
        content.userInfo = info
        return content
    }
    static func delete(profileID: String) {
        generations[profileID] = UUID()
        let center = UNUserNotificationCenter.current(), configs = (try? load(profileID: profileID)) ?? []
        let ids = configs.flatMap(\.requestIDs).filter { $0.hasPrefix(prefix(profileID)) } + configs.map { snoozeIdentifier(profileID: profileID, reminderID: $0.id) }
        center.removePendingNotificationRequests(withIdentifiers: ids)
        center.removeDeliveredNotifications(withIdentifiers: ids)
        UserDefaults.standard.removeObject(forKey: key(profileID))
        UserDefaults.standard.removeObject(forKey: legacyKey(profileID))
    }
}

private struct ReminderEditRequest: Identifiable, Hashable {
    let id = UUID()
    let config: ReviewReminderConfiguration
    let isNew: Bool
    static func == (left: Self, right: Self) -> Bool { left.id == right.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// All reminders of the profile, or only those of one deck.
struct ReviewReminderSettingsView: View {
    @ObservedObject var model: StudyModel
    var initialDeckID: String? = nil
    @State private var configs: [ReviewReminderConfiguration] = []
    @State private var editing: ReminderEditRequest?
    @State private var loaded = false
    @State private var busy = false
    @State private var error: String?
    @State private var diagnostics: [ReminderDiagnostic] = []
    /// Until the check is asked for, only problems of enabled reminders are listed.
    @State private var showsAllDiagnostics = false
    @Environment(\.scenePhase) private var phase
    private var profile: StudyProfile { model.currentProfile }
    private var shown: [ReviewReminderConfiguration] {
        configs.filter { initialDeckID == nil || $0.deckID == initialDeckID }.sorted { ($0.hour, $0.minute, $0.id) < ($1.hour, $1.minute, $1.id) }
    }
    var body: some View {
        List {
            Section {
                ForEach(Array(shown.enumerated()), id: \.element.id) { index, config in
                    HStack {
                        Button { editing = ReminderEditRequest(config: config, isNew: false) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(time(config)).font(.title2.monospacedDigit())
                                Text(deckName(config.deckID)).font(.subheadline)
                                Text(details(config)).font(.caption).foregroundStyle(.secondary)
                            }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                        }.buttonStyle(.borderless).foregroundStyle(.primary).accessibilityIdentifier("reminder-row-\(index)")
                        Toggle(AppText.localized("有効"), isOn: Binding(get: { config.enabled }, set: { enabled in
                            var changed = config; changed.enabled = enabled; store(replacing(changed))
                        })).labelsHidden().accessibilityIdentifier("reminder-row-enabled-\(index)")
                    }
                    .swipeActions { Button(AppText.localized("削除"), role: .destructive) { store(configs.filter { $0.id != config.id }) } }
                }
                Button(AppText.localized("リマインダーを追加"), systemImage: "plus") {
                    editing = ReminderEditRequest(config: .new(deckID: initialDeckID), isNew: true)
                }.accessibilityIdentifier("reminder-add")
                if busy { ProgressView() }
            } header: { Text(initialDeckID.map(deckName) ?? profile.name) } footer: {
                if loaded, shown.isEmpty { Text(AppText.localized("リマインダーはまだありません。")) }
            }
            Section(AppText.localized("通知の診断と設定")) {
                Button(AppText.localized("通知の診断"), systemImage: "stethoscope") {
                    showsAllDiagnostics = true
                    Task { await inspect() }
                }.accessibilityIdentifier("reminder-troubleshoot")
                ForEach(diagnostics) { item in
                    LabeledContent {
                        Text(item.value).foregroundStyle(item.warning ? .orange : .secondary)
                    } label: { Label(item.title, systemImage: item.warning ? "exclamationmark.triangle" : "checkmark.circle") }
                        .accessibilityIdentifier("reminder-diagnostic-" + item.id)
                }
                if showsAllDiagnostics, !diagnostics.isEmpty {
                    Button(AppText.localized("診断の内容をコピー"), systemImage: "doc.on.doc") {
                        UIPasteboard.general.string = diagnostics.map { $0.title + ": " + $0.value }.joined(separator: "\n")
                    }.accessibilityIdentifier("reminder-diagnostic-copy")
                }
                Button(AppText.localized("iPadの通知設定を開く"), systemImage: "gear") {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(url) }
                }.accessibilityIdentifier("reminder-notification-settings")
            }
        }
        .accessibilityIdentifier("reminder-list")
        .disabled(!loaded || busy)
        .studyThemeSurface().navigationTitle(AppText.localized("学習リマインダー"))
        .navigationDestination(item: $editing) { request in
            ReviewReminderForm(model: model, config: request.config, isNew: request.isNew) { changed in
                let next = changed.map(replacing) ?? configs.filter { $0.id != request.config.id }
                try await ReviewReminderStore.save(next, profile: profile, engine: model.engine)
                reload()
                editing = nil
            }
        }
        .onAppear { reload() }
        // Returning from the Settings app shows the new permission at once.
        .task(id: String(describing: phase) + String(configs.filter(\.enabled).count)) { if phase == .active { await inspect() } }
        .alert(AppText.localized("保存できませんでした"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button(AppText.localized("閉じる"), role: .cancel) { error = nil }
        } message: { Text(error ?? "") }
    }
    private func reload() {
        do { configs = try ReviewReminderStore.load(profileID: profile.id); loaded = true }
        catch { self.error = error.localizedDescription }
    }
    private func inspect() async {
        let found = await ReminderDiagnostic.inspect(reserved: configs.flatMap { $0.outstandingRequests(at: Date()) })
        guard !Task.isCancelled else { return }
        diagnostics = showsAllDiagnostics ? found : configs.contains(where: \.enabled) ? found.filter(\.warning) : []
    }
    private func replacing(_ config: ReviewReminderConfiguration) -> [ReviewReminderConfiguration] {
        configs.contains { $0.id == config.id } ? configs.map { $0.id == config.id ? config : $0 } : configs + [config]
    }
    private func store(_ next: [ReviewReminderConfiguration]) {
        busy = true
        Task {
            defer { busy = false }
            do { try await ReviewReminderStore.save(next, profile: profile, engine: model.engine) }
            catch { self.error = error.localizedDescription }
            reload()
        }
    }
    private func time(_ config: ReviewReminderConfiguration) -> String {
        let date = Calendar.current.date(from: DateComponents(year: 2001, month: 1, day: 1, hour: config.hour, minute: config.minute)) ?? Date()
        return date.formatted(.dateTime.hour().minute().locale(AppText.locale))
    }
    private func deckName(_ id: String?) -> String {
        guard let id else { return AppText.localized("すべてのデッキ") }
        return model.decks.first { $0.id == id }?.fullName ?? AppText.localized("削除されたデッキ")
    }
    private func details(_ config: ReviewReminderConfiguration) -> String {
        var values = [config.weekdays.count == 7 ? AppText.localized("毎日") : config.weekdays.sorted().map { AppText.calendar.shortWeekdaySymbols[$0 - 1] }.joined(separator: " ")]
        if config.minimumDue > 0 { values.append(AppText.localized("\(config.minimumDue)枚以上")) }
        if config.onlyIfNoReviews { values.append(AppText.localized("未学習の日だけ")) }
        return values.joined(separator: " · ")
    }
}

struct ReminderDiagnostic: Identifiable {
    let id: String
    let title: String
    let value: String
    let warning: Bool
    @MainActor static func inspect(reserved: [String]) async -> [Self] {
        let center = UNUserNotificationCenter.current(), settings = await center.notificationSettings()
        let pending = await center.pendingNotificationRequests()
        let status: String
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral: status = AppText.localized("許可済み")
        case .denied: status = AppText.localized("拒否")
        case .notDetermined: status = AppText.localized("未確認")
        @unknown default: status = AppText.localized("不明")
        }
        func setting(_ id: String, _ title: String, _ value: UNNotificationSetting) -> Self {
            Self(id: id, title: title, value: value == .enabled ? AppText.localized("オン") : AppText.localized("オフ"), warning: value != .enabled)
        }
        let own = pending.filter { reserved.contains($0.identifier) }.count
        return [Self(id: "permission", title: AppText.localized("通知の許可"), value: status, warning: settings.authorizationStatus == .denied),
                setting("banner", AppText.localized("バナー"), settings.alertSetting),
                setting("lock-screen", AppText.localized("ロック画面"), settings.lockScreenSetting),
                setting("center", AppText.localized("通知センター"), settings.notificationCenterSetting),
                setting("sound", AppText.localized("サウンド"), settings.soundSetting),
                Self(id: "pending", title: AppText.localized("このプロファイルの予約"), value: AppText.localized("\(own)件（全体\(pending.count)件）"), warning: own < reserved.count)]
    }
}

private struct ReviewReminderForm: View {
    @ObservedObject var model: StudyModel
    let isNew: Bool
    /// nil deletes the reminder. Saving also closes this page, see `NoteTypeEditorView`.
    let save: (ReviewReminderConfiguration?) async throws -> Void
    @State private var config: ReviewReminderConfiguration
    @State private var busy = false
    @State private var error: String?
    @State private var permission = ""
    @State private var choosingDeck = false
    @State private var confirmingDelete = false
    #if DEBUG
    @State private var nativeSchedule = ""
    @ObservedObject private var diagnostics = ReminderSaveDiagnostics.shared
    #endif
    init(model: StudyModel, config: ReviewReminderConfiguration, isNew: Bool, save: @escaping (ReviewReminderConfiguration?) async throws -> Void) {
        self.model = model; self.isNew = isNew; self.save = save
        _config = State(initialValue: config)
    }
    private var time: Binding<Date> {
        Binding(get: {
            Calendar.current.date(from: DateComponents(year: 2001, month: 1, day: 1, hour: config.hour, minute: config.minute)) ?? Date()
        }, set: {
            let parts = Calendar.current.dateComponents([.hour, .minute], from: $0)
            config.hour = parts.hour ?? 19
            config.minute = parts.minute ?? 0
        })
    }
    private var deckLabel: String {
        guard let id = config.deckID else { return AppText.localized("すべてのデッキ") }
        return model.decks.first { $0.id == id }?.fullName ?? AppText.localized("削除されたデッキ")
    }
    var body: some View {
        Form {
            Section(model.currentProfile.name) {
                Toggle(AppText.localized("学習リマインダー"), isOn: $config.enabled).accessibilityIdentifier("reminder-enabled")
                DatePicker(AppText.localized("通知時刻"), selection: time, displayedComponents: .hourAndMinute)
                Toggle(AppText.localized("通知音"), isOn: $config.sound).accessibilityIdentifier("reminder-sound")
            }
            Section(AppText.localized("通知する曜日")) {
                ForEach(1...7, id: \.self) { day in
                    Toggle(AppText.calendar.weekdaySymbols[day - 1], isOn: Binding(get: {
                        config.weekdays.contains(day)
                    }, set: { enabled in
                        config.weekdays.removeAll { $0 == day }
                        if enabled { config.weekdays.append(day) }
                    })).accessibilityIdentifier("reminder-weekday-\(day)")
                }
            }
            Section(AppText.localized("通知の条件")) {
                LabeledContent(AppText.localized("必要なカードの枚数")) {
                    TextField(AppText.localized("枚数"), value: Binding(get: { config.minimumDue }, set: { config.minimumDue = min(100_000, max(0, $0)) }), format: .number.grouping(.never))
                        .keyboardType(.numberPad).multilineTextAlignment(.trailing).accessibilityIdentifier("reminder-minimum-field")
                }
                Stepper(AppText.localized("必要なカード: \(config.minimumDue)枚以上（0で制限なし）"), value: $config.minimumDue, in: 0...100000)
                    .accessibilityIdentifier("reminder-minimum-due")
                Button { choosingDeck = true } label: { LabeledContent(AppText.localized("対象デッキ"), value: deckLabel) }
                    .accessibilityIdentifier("reminder-deck")
                Toggle(AppText.localized("その日にまだ学習していない場合だけ"), isOn: $config.onlyIfNoReviews).accessibilityIdentifier("reminder-no-reviews")
            }
            Section {
                Text(config.conditional ? AppText.localized("この先の枚数を予測して予約し、アプリの起動・学習・同期後に更新します。アプリを開かない間の変更は、通知時に再判定できません。しばらく開かないと、通知は月に1回になります。") : AppText.localized("選んだ曜日に、毎週同じ時刻で通知します。"))
                    .font(.caption).foregroundStyle(.secondary)
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("--uitest-reminders"), !nativeSchedule.isEmpty {
                    Text(AppText.localized("予約状態")).accessibilityIdentifier("reminder-native-schedule").accessibilityValue(nativeSchedule)
                }
                #endif
                if !permission.isEmpty { Text(permission).foregroundStyle(.secondary) }
                if busy { ProgressView() }
                Button(AppText.localized("リマインダーを保存")) { submit(config) }.accessibilityIdentifier("reminder-save")
                if !isNew {
                    Button(AppText.localized("リマインダーを削除"), role: .destructive) { confirmingDelete = true }.accessibilityIdentifier("reminder-delete")
                }
            }
        }
        .overlay(alignment: .bottomLeading) {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--uitest-reminders"), UITestIsolation.namespace() != nil {
                Text("Save state").font(.caption2).allowsHitTesting(false)
                    .accessibilityIdentifier("reminder-save-state").accessibilityValue(diagnostics.phase)
            }
            #endif
        }
        .accessibilityIdentifier("reminder-form")
        .disabled(busy)
        .studyThemeSurface().navigationTitle(isNew ? AppText.localized("リマインダーを追加") : AppText.localized("リマインダーを編集"))
        .sheet(isPresented: $choosingDeck) {
            DeckSelectionView(model: model, currentID: config.deckID, noneLabel: AppText.localized("すべてのデッキ"), allowsFiltered: true) { config.deckID = $0 }
        }
        .confirmationDialog(AppText.localized("このリマインダーを削除しますか？"), isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button(AppText.localized("削除"), role: .destructive) { submit(nil) }.accessibilityIdentifier("reminder-delete-confirm")
            Button(AppText.localized("キャンセル"), role: .cancel) {}
        }
        .task {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--uitest-reminders") {
                do { nativeSchedule = try await ReviewReminderStore.testSchedule(profileID: model.currentProfile.id) }
                catch { self.error = error.localizedDescription }
            }
            #endif
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            if settings.authorizationStatus == .denied { permission = AppText.localized("通知はiPadの設定で無効になっています。") }
        }
        .alert(AppText.localized("保存できませんでした"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button(AppText.localized("閉じる"), role: .cancel) { error = nil }
        } message: { Text(error ?? "") }
    }
    private func submit(_ value: ReviewReminderConfiguration?) {
        busy = true
        Task {
            defer { busy = false }
            do { try await save(value) }
            catch {
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("--uitest-reminders") {
                    nativeSchedule = (try? await ReviewReminderStore.testSchedule(profileID: model.currentProfile.id)) ?? ""
                }
                #endif
                self.error = error.localizedDescription
            }
        }
    }
}

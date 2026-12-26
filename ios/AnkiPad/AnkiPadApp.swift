import SwiftUI
import UniformTypeIdentifiers
import PencilKit
import UIKit
import AVFoundation

@main enum AppEntryPoint {
    @MainActor static func main() {
        #if DEBUG
        if UITestIsolation.namespace() != nil,
           ProcessInfo.processInfo.arguments.contains("--uitest-notification-readiness") {
            NotificationReadinessApp.main()
            return
        }
        if UITestIsolation.namespace() != nil,
           ProcessInfo.processInfo.arguments.contains("--uitest-toolbar-focus-parent") {
            ToolbarParentFocusReproductionApp.main()
            return
        }
        if UITestIsolation.namespace() != nil,
           ProcessInfo.processInfo.arguments.contains("--uitest-toolbar-focus-minimal") {
            ToolbarFocusReproductionApp.main()
            return
        }
        #endif
        AnkiPadApp.main()
    }
}

struct AnkiPadApp: App {
    @UIApplicationDelegateAdaptor(ReviewNotificationAppDelegate.self) private var notificationDelegate
    @AppStorage("appearance") private var appearance = "system"
    init() {
        #if DEBUG
        do { try UITestIsolation.prepare() }
        catch { fatalError("Could not initialize isolated UI test storage: \(error)") }
        UITestPasteboard.prepare()
        #endif
    }
    var body: some Scene {
        WindowGroup {
            StudyThemeContainer { ContentView() }
                .environment(\.locale, AppText.locale)
                .preferredColorScheme(appearance == "light" ? .light : appearance == "dark" ? .dark : nil)
        }
    }
}

struct NoteDeletionRequest {
    let cardKey: String
    let question: String
}

struct StudyCongratsInfo: Equatable {
    let learnRemaining: Int
    let secsUntilNextLearn: Int
    let reviewRemaining: Bool
    let newRemaining: Bool
    let haveSchedBuried: Bool
    let haveUserBuried: Bool
    let isFilteredDeck: Bool
    let deckDescription: String
    var haveBuried: Bool { haveSchedBuried || haveUserBuried }
    var hasNextLearn: Bool { secsUntilNextLearn < 86_400 }
    init(response: [String: Any]) {
        let learn = response["learnRemaining"] as? Int ?? 0
        learnRemaining = learn
        secsUntilNextLearn = response["secsUntilNextLearn"] as? Int ?? (learn > 0 ? 0 : 86_400)
        reviewRemaining = response["reviewRemaining"] as? Bool ?? false
        newRemaining = response["newRemaining"] as? Bool ?? false
        haveSchedBuried = response["haveSchedBuried"] as? Bool ?? false
        haveUserBuried = response["haveUserBuried"] as? Bool ?? false
        isFilteredDeck = response["isFilteredDeck"] as? Bool ?? false
        deckDescription = response["deckDescription"] as? String ?? ""
    }
    var plainDescription: String {
        guard !deckDescription.isEmpty else { return "" }
        let stripped = deckDescription
            .replacingOccurrences(of: #"<br\s*/?>"#, with: "\n", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: "&nbsp;", with: " ").replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">").replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'").replacingOccurrences(of: "&amp;", with: "&")
        return stripped.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

@MainActor final class StudyModel: ObservableObject {
    @Published var engine = Engine()
    let profileStore: ProfileRegistryStore = {
        #if DEBUG
        if let support = UITestIsolation.support() { return ProfileRegistryStore(support: support) }
        #endif
        return ProfileRegistryStore()
    }()
    @Published var profileRegistry = ProfileRegistry.initial {
        didSet {
            ProfileScope.profileID = profileRegistry.selectedID
            if ProfileSettings.adopt(profileRegistry.selectedID, existing: profileRegistry.profiles.map(\.id)) {
                reviewDisplayMode = ReviewDisplayMode(rawValue: UserDefaults.standard.integer(forKey: "reviewDisplayMode")) ?? .buttonsAndMenu
                showReviewTopbar = UserDefaults.standard.object(forKey: "showReviewTopbar") as? Bool ?? true
            }
            widgetRefreshNeeded = true; scheduleWidgetRefresh()
        }
    }
    @Published var profilesReady = false
    /// Why the collection cannot be opened, while its recovery screen is shown.
    @Published var openProblem: String?
    @Published var backupReminderDue = false {
        didSet { tracePresentationMutation("backupReminderDue", previous: String(oldValue), current: String(backupReminderDue)) }
    }
    var checkedBackupReminder: String?
    @Published var showingProfiles = false {
        didSet { tracePresentationMutation("showingProfiles", previous: String(oldValue), current: String(showingProfiles)) }
    }
    private var deferredProfileImport: URL?
    private var deferredProfileImportLease: IncomingImportFile?
    private var deferredProfileImportReceipt: SharedInboxReceipt?
    let audio = CardAudio()
    let cardSpeech = CardScriptSpeech()
    let cardRecognition = CardScriptRecognition()
    @Published var cardScriptEvents: [CardScriptEvent] = []
    let networkMetering = NetworkMetering()
    var cardAPIDenials = 0
    @Published var decks: [Deck] = [] {
        didSet { widgetRefreshNeeded = true; scheduleWidgetRefresh(); scheduleFlagLabelRefresh() }
    }
    @Published var flagLabels = FlagLabels()
    var flagLabelRefreshTask: Task<Void, Never>?
    var flagLabelSource: Engine?
    @Published var card: StudyCard?
    @Published var selected: Deck?
    @Published var revealed = false
    var reviewButtonTiming = ReviewButtonTiming()
    @Published var typedAnswer = ""
    @Published var answerOverride: String?
    @Published var autoAdvance = false
    @Published var reviewDisplayMode = ReviewDisplayMode(rawValue: UserDefaults.standard.integer(forKey: "reviewDisplayMode")) ?? .buttonsAndMenu {
        didSet {
            UserDefaults.standard.set(reviewDisplayMode.rawValue, forKey: "reviewDisplayMode")
            clearTemporaryFullscreenReveal()
        }
    }
    @Published var fullscreenControlsTemporarilyRevealed = false
    private var fullscreenRevealTask: Task<Void, Never>?
    var effectiveReviewDisplayMode: ReviewDisplayMode {
        // The finished screen has nothing to keep clear, and needs its way back.
        fullscreenControlsTemporarilyRevealed || finished ? .buttonsAndMenu : reviewDisplayMode
    }
    func revealFullscreenControlsTemporarily() {
        guard reviewDisplayMode.isFullscreen else { return }
        fullscreenControlsTemporarilyRevealed = true
        fullscreenRevealTask?.cancel()
        fullscreenRevealTask = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: 10_000_000_000) }
            catch { return }
            self?.fullscreenControlsTemporarilyRevealed = false
        }
    }
    private func clearTemporaryFullscreenReveal() {
        fullscreenRevealTask?.cancel()
        fullscreenRevealTask = nil
        if fullscreenControlsTemporarilyRevealed { fullscreenControlsTemporarilyRevealed = false }
    }
    @Published var showReviewTopbar = UserDefaults.standard.object(forKey: "showReviewTopbar") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showReviewTopbar, forKey: "showReviewTopbar") }
    }
    @Published var timedReminder = false
    @Published var noteDeletion: NoteDeletionRequest?
    @Published var cardToast: String?
    /// A page which explains the message, offered together with it.
    @Published var cardToastHelp: URL?
    /// The rating just given. Shown apart from toasts because it must never
    /// take a tap meant for the next card.
    @Published var answerFeedback: String?
    private var answerFeedbackTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    @Published var schedulerReady = true
    private var autoTask: Task<Void, Never>?
    private var stoppedAt: Date?
    private var interactionPauseStarted: Date?
    private var pausedReviewSeconds: TimeInterval = 0
    private var pendingQuestionAudio = false
    @Published private(set) var reviewSceneActive = true
    #if DEBUG
    @Published var reminderRefreshCompletions = 0
    #endif
    var reminderRefreshGeneration = UUID()
    var reminderRefreshTask: Task<Void, Never>?
    @Published var reminderUpdateError: String?
    var widgetRefreshNeeded = true
    var widgetRefreshGeneration = UUID()
    var widgetRefreshTask: Task<Void, Never>?
    #if DEBUG
    @Published var widgetSnapshotInspection = ""
    #endif
    @Published var widgetRefreshError: String?
    @Published var widgetNavigationActive = false
    @Published var busy = false {
        didSet { scheduleWidgetRefresh() }
    }
    @Published var cardDialogPresented = false
    @Published var error: String?
    @Published var finished = false
    @Published var congratsInfo: StudyCongratsInfo?
    @Published var account: SyncCredentials?
    @Published var showingAccount = false
    @Published var showingBrowser = false
    @Published var showingSharedDecks = false
    @Published var showingNavigationDrawer = false
    @Published var showingReviewerOptions = false
    @Published var showingTemplateActions = false
    @Published var speechRequest: ReviewSpeechRequest?
    @Published var speechPreparing = false
    var speechVoiceCache: [String: AVSpeechSynthesisVoice] = [:]
    var speechGeneration = UUID()
    var speechTask: Task<Void, Never>?
    var speechResume: (() -> Void)?
    var speechChoiceApplied = false
    @Published var speechContexts: [ReviewSpeechScope.Side: ReviewSpeechContext] = [:]
    var voiceContextTask: Task<Void, Never>?
    @Published var exportURL: URL?
    @Published var showingReviewVoice = false
    let reviewVoice = NoteAudioRecorder()
    var pendingNavigationChoice: AppNavigationChoice?
    @Published var showingSettings = false
    @Published var showingNoteTypes = false
    @Published var showingMaintenance = false
    /// The check the maintenance page asks about as soon as it opens.
    var maintenanceCheck: MaintenanceCheck?
    @Published var pendingCollectionImport: URL?
    /// The most recently answered card of this study session.
    private(set) var previousCardID: String?
    @Published var deckOptionsTargets: [DeckOptionsTarget] = []
    /// A finished shared deck download, in a folder of its own.
    var downloadedDeck: URL?
    @Published var browserSearch = ""
    /// Set when the browser is opened for one deck; it becomes the deck filter.
    var browserDeckID: String?
    /// The browser starts at this card, when it is opened while studying it.
    var browserCardID: String?
    @Published var editorRequest: EditorRequest?
    @Published var cardActionRequest: ReviewCardActionRequest?
    @Published var backendPage: BackendPageRequest?
    private var openImport: BackendPageRequest?
    @Published var isSyncing = false
    @Published var syncStatus = ""
    @Published var chooseFullSync = false {
        didSet { tracePresentationMutation("chooseFullSync", previous: String(oldValue), current: String(chooseFullSync)) }
    }
    @Published var meteredSyncPrompt = false
    /// Whether the pending full-sync choice was prepared with media syncing allowed.
    private var fullSyncIncludesMedia = true
    @Published var syncDecision: SyncDecision?
    @Published var confirmDirection: Bool? {
        didSet { tracePresentationMutation("confirmDirection", previous: String(describing: oldValue), current: String(describing: confirmDirection)) }
    }
    @Published var lastSync: Date?
    @Published var localSyncState: LocalSyncState?
    /// The last answer about changes waiting on the server, or nil when unknown.
    @Published var serverSyncStatus: SyncServerStatus?
    @Published var automaticSyncEnabled = true
    @Published var mediaSyncPending = false
    #if DEBUG
    @Published var debugBackgroundSyncCompletedAt: Date?
    #endif
    private var automaticSyncPolicy = AutomaticSyncPolicy()
    @Published var collectionPresentationActive = false
    private var syncCancelled = false
    private let syncActivity = SyncActivityStore()
    private var syncBackgroundTask: SyncBackgroundTask?
    private var syncSessionID: UUID?
    private var syncAbortTask: Task<Void, Never>?
    private var timebox = ReviewTimebox()
    @Published var timeboxReport: ReviewTimebox.Report? {
        didSet { tracePresentationMutation("timeboxReport", previous: String(oldValue != nil), current: String(timeboxReport != nil)) }
    }
    private var started = Date()

    private func tracePresentationMutation(_ property: String, previous: String, current: String) {
        #if DEBUG
        guard UITestIsolation.namespace() != nil,
              ProcessInfo.processInfo.arguments.contains("--uitest-presentation-trace") else { return }
        // Record only presentation state and its actual caller; no note,
        // account or sync payloads. Observing must not schedule a mutation.
        NSLog("ui.publication.trace property=%@ previous=%@ current=%@ stack=%@", property, previous, current,
              Thread.callStackSymbols.prefix(40).joined(separator: " | "))
        #endif
    }

    func run(automatic: Bool = false, _ operation: @escaping () async throws -> Void) {
        guard profilesReady, !busy else { return }
        busy = true
        syncCancelled = false
        Task {
            defer {
                isSyncing = false; busy = false
                scheduleConditionalReminderRefresh()
                showInterruptedSyncIfNeeded()
                processPendingAutomaticSync()
            }
            do { try await operation() }
            catch {
                if let failure = error as? EngineError, failure.kind == 7 {
                    try? AccountStore.delete(profileID: self.currentProfileID)
                    account = nil
                    if !automatic { showingAccount = true }
                }
                if !syncCancelled {
                    if let problem = await engine.openProblem() { openProblem = problem }
                    else if automatic { syncStatus = AppText.localized("自動同期できませんでした: ") + error.localizedDescription }
                    else { self.error = error.localizedDescription }
                }
            }
            localSyncState = try? await engine.localSyncState().applyingCleanStamp(UserDefaults.standard.string(forKey: profilePreferenceKey("syncCleanStamp")))
        }
    }
    func requestAutomaticSync(_ event: AutomaticSyncPolicy.Event) {
        #if DEBUG
        if ProcessInfo.processInfo.environment["ANKIPAD_UI_TEST_DISABLE_AUTOSYNC"] == "1" { return }
        #endif
        automaticSyncPolicy.request(event, syncing: isSyncing)
        processPendingAutomaticSync()
    }
    func setAutomaticSyncEnabled(_ enabled: Bool) {
        automaticSyncEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: profilePreferenceKey("automaticSync"))
        processPendingAutomaticSync()
    }
    func processPendingAutomaticSync() {
        guard profilesReady else { return }
        if syncDecision != nil {
            automaticSyncPolicy.discardPending()
            if UIApplication.shared.applicationState == .active && !busy && confirmDirection == nil { chooseFullSync = true }
            return
        }
        let modal = showingAccount || showingBrowser || showingSharedDecks || showingProfiles || showingSettings
            || showingMaintenance || showingNoteTypes || showingNavigationDrawer || showingReviewerOptions
            || showingReviewVoice || showingTemplateActions || editorRequest != nil || backendPage != nil
            || cardActionRequest != nil || exportURL != nil || error != nil || cardDialogPresented || collectionPresentationActive
            || speechPreparing || speechRequest != nil || timeboxReport != nil || widgetNavigationActive
        guard automaticSyncPolicy.take(profileID: currentProfileID, enabled: automaticSyncEnabled,
            hasAccount: account != nil, canStart: !busy && !modal,
            reviewActive: selected != nil || card != nil, uptime: ProcessInfo.processInfo.systemUptime) != nil else { return }
        runSync(automatic: true) { try await self.performSync(automatic: true) }
    }
    private func runSync(automatic: Bool = false, _ operation: @escaping () async throws -> Void) {
        run(automatic: automatic) { try await self.withSyncBackgroundTime(operation) }
    }
    private func withSyncBackgroundTime(_ operation: () async throws -> Void) async throws {
        let profileID = currentProfileID
        let sessionID = UUID()
        let background = SyncBackgroundTask { [weak self] in
            guard let self, self.syncSessionID == sessionID else { return }
            self.syncActivity.interrupt(profileID: profileID)
            self.requestSyncAbort(status: AppText.localized("同期が中断されました。前面に戻して再同期してください。"))
        }
        syncSessionID = sessionID
        syncBackgroundTask = background
        defer {
            background.end()
            syncBackgroundTask = nil
            syncSessionID = nil
            syncActivity.finish(profileID: profileID)
        }
        try background.begin()
        automaticSyncPolicy.recordAttempt(profileID: profileID, uptime: ProcessInfo.processInfo.systemUptime)
        syncActivity.begin(profileID: profileID)
        isSyncing = true
        let result: Result<Void, Error>
        do {
            await engine.beginSyncSession()
            guard !syncCancelled else { throw CancellationError() }
            try await operation()
            result = .success(())
        }
        catch { result = .failure(error) }
        if case .failure = result, syncAbortTask == nil {
            // A collection failure must not leave its media worker running after
            // releasing the background assertion. Preserve the original error.
            try? await engine.abortSync()
        }
        // Keep the busy/profile gate held until this session's native abort has
        // returned, so it cannot race a new sync or a replacement engine.
        if let abort = syncAbortTask { await abort.value }
        syncAbortTask = nil
        try result.get()
    }
    func showInterruptedSyncIfNeeded() {
        guard profilesReady, !busy, !isSyncing, error == nil,
              UIApplication.shared.applicationState == .active,
              syncActivity.consumeInterruption(profileID: currentProfileID) else { return }
        syncStatus = AppText.localized("前回の同期が中断されました")
        error = AppText.localized("前回の同期が中断されました。アプリを前面に開いたまま、もう一度同期してください。")
    }
    func bootstrap() {
        guard !profilesReady else { return }
        do {
            let registry = try profileStore.load()
            engine = Engine(root: try profileStore.root(for: registry.selectedID))
            engine.discardStagedImports()
            ProfileScope.separate(profileIDs: registry.profiles.map(\.id))
            profileRegistry = registry
            profilesReady = true
        } catch { self.error = error.localizedDescription; return }
        do { account = try AccountStore.load(profileID: currentProfileID) }
        catch { self.error = error.localizedDescription }
        lastSync = UserDefaults.standard.object(forKey: profilePreferenceKey("lastSync")) as? Date
        automaticSyncEnabled = UserDefaults.standard.object(forKey: profilePreferenceKey("automaticSync")) as? Bool ?? true
        mediaSyncPending = UserDefaults.standard.bool(forKey: profilePreferenceKey("syncMediaPending"))
        showInterruptedSyncIfNeeded()
        if let deferredProfileImport {
            let lease = deferredProfileImportLease, receipt = deferredProfileImportReceipt
            self.deferredProfileImport = nil; deferredProfileImportLease = nil; deferredProfileImportReceipt = nil
            importFile(deferredProfileImport, retaining: lease, sharedReceipt: receipt); return
        }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--uitest-fixture"),
           let fixture = Bundle.main.url(forResource: "fixture", withExtension: "apkg") {
            // Tests start with a studied deck; importing by hand goes through the bundled page.
            run {
                try await self.engine.importTestFixture(fixture)
                if ProcessInfo.processInfo.arguments.contains("--uitest-auto-advance") { try await self.engine.setTestAutoAdvance(seconds: 20) }
                self.decks = try await self.engine.decks()
            }
            return
        }
        #endif
        refresh()
    }
    func login(username: String, password: String, endpoint: String?) {
        runSync {
            self.isSyncing = true
            self.syncStatus = AppText.localized("AnkiWebにログイン中…")
            let credentials = try await self.engine.login(username: username, password: password, endpoint: endpoint)
            guard !self.syncCancelled else { throw CancellationError() }
            try AccountStore.save(credentials, profileID: self.currentProfileID)
            self.account = credentials
            self.showingAccount = false
            try await self.performSync()
        }
    }
    func synchronize(allowMeteredThisTime: Bool = false) {
        guard account != nil else { showingAccount = true; return }
        guard !allowMeteredThisTime else { runSync { try await self.performSync() }; return }
        let profile = currentProfileID
        Task {
            // Do not apply a delayed network decision to a different collection.
            let metered = await networkMetering.isMetered()
            guard currentProfileID == profile, account != nil, !busy else { return }
            // Upstream asks before using a metered connection unless the user allowed it permanently.
            if SyncNetworkPreferences.load().requiresMeteredConfirmation(metered: metered) {
                meteredSyncPrompt = true
            } else {
                runSync { try await self.performSync() }
            }
        }
    }
    func allowMeteredSyncAlways() {
        var preferences = SyncNetworkPreferences.load()
        preferences.allowMetered = true
        preferences.save()
        synchronize(allowMeteredThisTime: true)
    }
    func forceOneWaySync() async throws {
        try await engine.forceOneWaySync()
        localSyncState = try? await engine.localSyncState().applyingCleanStamp(UserDefaults.standard.string(forKey: profilePreferenceKey("syncCleanStamp")))
        syncStatus = AppText.localized("次回の同期では、どちらかのコレクション全体を選んで置き換えます")
    }
    private func performSync(automatic: Bool = false) async throws {
        guard let account else { return }
        let networkPreferences = SyncNetworkPreferences.load()
        let metered = await networkMetering.isMetered()
        if automatic && networkPreferences.requiresMeteredConfirmation(metered: metered) {
            syncStatus = AppText.localized("従量課金の回線のため、自動同期を見送りました")
            return
        }
        let syncMedia = networkPreferences.syncsMedia(metered: metered)
        isSyncing = true
        audio.stop()
        cardSpeech.stop()
        cardRecognition.cancel()
        cardScriptEvents.removeAll()
        autoTask?.cancel()
        selected = nil
        pendingQuestionAudio = false
        card = nil
        syncStatus = AppText.localized("コレクションを同期中…")
        mediaSyncPending = true
        UserDefaults.standard.set(true, forKey: profilePreferenceKey("syncMediaPending"))
        let decision = try await engine.sync(account, syncMedia: syncMedia)
        guard !syncCancelled else { throw CancellationError() }
        if let endpoint = decision.endpoint {
            var updated = account
            updated.endpoint = endpoint
            try AccountStore.save(updated, profileID: self.currentProfileID)
            self.account = updated
        }
        if !decision.message.isEmpty { syncStatus = decision.message }
        if decision.needsFull {
            if decision.automaticallyDownload && !automatic {
                syncStatus = AppText.localized("空のコレクションにAnkiWebからダウンロード中…")
                #if DEBUG
                scheduleSyncExpirationForTesting()
                #endif
                try await engine.fullSync(self.account ?? account, upload: false, serverUSN: decision.serverUSN, syncMedia: syncMedia)
                try await finishMediaSync(mediaSkipped: !syncMedia)
                return
            }
            guard decision.canUpload || decision.canDownload else {
                throw EngineError(message: AppText.localized("安全な同期方向を確認できませんでした。AnkiWebへのアップロードは行っていません。"))
            }
            syncDecision = decision
            fullSyncIncludesMedia = syncMedia
            syncStatus = AppText.localized("同期するデータを選択してください")
            if decision.required == "FULL_UPLOAD" && !automatic { confirmDirection = true }
            else { chooseFullSync = true }
            return
        }
        try await finishMediaSync(mediaSkipped: !syncMedia)
    }
    func fullSync(upload: Bool) {
        guard let decision = syncDecision, let account,
              upload ? decision.canUpload : decision.canDownload else { return }
        runSync {
            self.isSyncing = true
            self.syncStatus = upload ? AppText.localized("AnkiWebにアップロード中…") : AppText.localized("AnkiWebからダウンロード中…")
            self.syncDecision = nil
            #if DEBUG
            if !upload { self.scheduleSyncExpirationForTesting() }
            #endif
            let syncMedia = self.fullSyncIncludesMedia
            try await self.engine.fullSync(account, upload: upload, serverUSN: decision.serverUSN, syncMedia: syncMedia)
            try await self.finishMediaSync(mediaSkipped: !syncMedia)
        }
    }
    private func finishMediaSync(mediaSkipped: Bool = false) async throws {
        syncStatus = AppText.localized("画像・音声を同期中…")
        while true {
            guard !syncCancelled else { throw CancellationError() }
            let status = try await engine.mediaSyncStatus()
            if let progress = status["progress"] as? [String: Any] {
                syncStatus = [progress["checked"], progress["added"], progress["removed"]].compactMap { $0 as? String }.joined(separator: " · ")
            }
            if status["active"] as? Bool != true { break }
            try await Task.sleep(nanoseconds: 300_000_000)
        }
        guard !syncCancelled else { throw CancellationError() }
        decks = try await engine.decks()
        // Full upload can leave mod one millisecond newer than ls in the
        // upstream engine. Record the exact successful snapshot, never a time
        // tolerance; any subsequent mutation changes the stamp and stays dirty.
        let syncedState = try await engine.localSyncState()
        UserDefaults.standard.set(syncedState.modification, forKey: profilePreferenceKey("syncCleanStamp"))
        lastSync = Date()
        #if DEBUG
        if UIApplication.shared.applicationState == .background { debugBackgroundSyncCompletedAt = lastSync }
        #endif
        mediaSyncPending = false
        UserDefaults.standard.set(false, forKey: profilePreferenceKey("syncMediaPending"))
        UserDefaults.standard.set(lastSync, forKey: profilePreferenceKey("lastSync"))
        syncStatus = mediaSkipped ? AppText.localized("同期しました（画像・音声は設定により同期していません）") : AppText.localized("同期しました")
    }
    func cancelSync() {
        requestSyncAbort(status: AppText.localized("同期を中止しました"))
    }
    private func requestSyncAbort(status: String) {
        guard isSyncing else { return }
        syncCancelled = true
        syncStatus = status
        guard syncAbortTask == nil else { return }
        let syncingEngine = engine
        syncAbortTask = Task {
            do { try await syncingEngine.abortSync() }
            catch { self.error = error.localizedDescription }
        }
    }
    #if DEBUG
    private func scheduleSyncExpirationForTesting() {
        guard ProcessInfo.processInfo.arguments.contains("--uitest-expire-full-download") else { return }
        let sessionID = syncSessionID
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard let self, self.syncSessionID == sessionID else { return }
            self.syncBackgroundTask?.simulateExpiration()
        }
    }
    #endif
    func refreshAfterEditing() { run { try await self.reloadAfterEditing() } }
    /// The next card comes from the selected deck, so an open study screen needs its own deck back first.
    func refreshAfterEditing(returningTo deck: String?) {
        guard let deck else { refreshAfterEditing(); return }
        let engine = engine
        Task {
            do { try await engine.select(deck) } catch { self.error = error.localizedDescription }
            refreshAfterEditing()
        }
    }
    /// For use inside `run`, whose busy state rejects a nested `refreshAfterEditing`.
    func reloadAfterEditing() async throws {
        decks = try await engine.decks()
        if selected != nil { audio.stop(); try await loadNext() }
    }
    var reviewingInteractionBlocked: Bool {
        nonSpeechPresentationBlocked || speechPreparing || speechRequest != nil || timeboxReport != nil || noteDeletion != nil
    }
    var nonSpeechPresentationBlocked: Bool {
        !reviewSceneActive || cardDialogPresented || showingAccount || showingBrowser || showingSharedDecks || showingProfiles || showingSettings || showingMaintenance || showingNoteTypes
        || showingNavigationDrawer || showingReviewerOptions || showingTemplateActions || editorRequest != nil || backendPage != nil
        || cardActionRequest != nil || exportURL != nil || error != nil || collectionPresentationActive || widgetNavigationActive
    }
    func pauseReviewInteraction() {
        autoTask?.cancel()
        if card != nil, stoppedAt == nil, interactionPauseStarted == nil { interactionPauseStarted = Date() }
    }
    func resumeReviewInteraction() {
        guard reviewSceneActive, !reviewingInteractionBlocked else { return }
        UIApplication.shared.isIdleTimerDisabled = card != nil && UserDefaults.standard.bool(forKey: "keepScreenOn")
        if let paused = interactionPauseStarted { pausedReviewSeconds += Date().timeIntervalSince(paused); interactionPauseStarted = nil }
        if pendingQuestionAudio, !revealed, let card {
            pendingQuestionAudio = false
            if card.options.autoplay { playReviewSides([.question]) }
        }
        scheduleAutoAdvance()
    }
    func pauseReviewScene() { reviewSceneActive = false; pauseReviewInteraction() }
    func resumeReviewScene() { scheduleConditionalReminderRefresh(); reviewSceneActive = true; resumeReviewInteraction(); showInterruptedSyncIfNeeded() }
    func openReviewVoice() {
        guard card != nil, !busy else { return }
        stopCardAudioForRecognition()
        cardRecognition.cancel()
        setReviewVoiceBar(true)
        prepareVoiceSpeechContexts()
    }
    func closeReviewVoice() {
        stopCardAudioForRecognition()
        reviewVoice.finish()
        setReviewVoiceBar(false)
    }
    /// The recording bar stays open across cards and is remembered per deck.
    private func setReviewVoiceBar(_ visible: Bool) {
        showingReviewVoice = visible
        if let key = reviewVoiceBarKey { UserDefaults.standard.set(visible, forKey: key) }
    }
    private var reviewVoiceBarKey: String? { selected.map { profilePreferenceKey("reviewVoiceBar." + $0.id) } }
    var reviewVoiceHasReference: Bool {
        guard let card else { return false }
        let current = revealed ? card.answerAV : card.questionAV
        if !ReviewSpeechPreferences.enabled(profileID: currentProfileID) || !current.isEmpty { return !reviewVoiceReferenceTags.isEmpty }
        let sides: [ReviewSpeechScope.Side] = revealed ? (card.options.replayQuestion ? [.question, .answer] : [.answer]) : [.question]
        for side in sides {
            guard let context = speechContexts[side] else { continue }
            let choice = ReviewSpeechPreferences.load(profileID: currentProfileID, scope: context.scope)
            switch ReviewSpeechPlan.prepare(context.snippets, choice: choice, voices: installedSpeechVoices) {
            case .needsChoice: return true
            case .ready(let values): if !values.isEmpty { return true }
            }
        }
        return false
    }
    private var reviewVoiceReferenceTags: [[String: Any]] {
        guard let card else { return [] }
        return revealed ? ((card.options.replayQuestion ? card.questionAV : []) + card.answerAV) : card.questionAV
    }
    func recordReviewVoice() {
        guard let card, !busy, reviewSceneActive else { return }
        if reviewVoice.recording { saveReviewRecording(); return }
        let key = card.mutationKey
        openReviewVoice()
        Task {
            guard showingReviewVoice, self.card?.mutationKey == key, reviewSceneActive else { return }
            await reviewVoice.start()
        }
    }
    /// The assignable command starts, then saves, then plays: repeating it
    /// never overwrites a recording. The bar has its own button for that.
    func toggleReviewRecording() {
        if reviewVoice.file != nil, !reviewVoice.recording { replayReviewVoice() } else { recordReviewVoice() }
    }
    func saveReviewRecording() {
        guard card != nil, !busy, reviewSceneActive else { return }
        if !showingReviewVoice { openReviewVoice() }
        guard reviewVoice.recording else { return }
        reviewVoice.stop()
    }
    func replayReviewVoice() {
        guard card != nil, !busy, reviewSceneActive else { return }
        if !showingReviewVoice { openReviewVoice() }
        stopCardAudioForRecognition()
        prepareVoiceSpeechContexts()
        reviewVoice.togglePreview()
    }
    func playReviewVoiceReference() {
        guard showingReviewVoice, card != nil, !reviewVoice.recording, reviewSceneActive else { return }
        reviewVoice.finish()
        cardSpeech.stop()
        let sides: [ReviewSpeechScope.Side] = revealed ? (card?.options.replayQuestion == true ? [.question, .answer] : [.answer]) : [.question]
        playReviewSides(sides)
    }
    func compareReviewVoice() {
        guard showingReviewVoice, let card, reviewVoice.file != nil,
              !reviewVoice.recording, reviewSceneActive, reviewVoiceHasReference else { return }
        reviewVoice.finish()
        cardSpeech.stop()
        let key = card.mutationKey
        let sides: [ReviewSpeechScope.Side] = revealed ? (card.options.replayQuestion ? [.question, .answer] : [.answer]) : [.question]
        playReviewSides(sides) { [weak self] in
            guard let self, self.card?.mutationKey == key, self.showingReviewVoice, self.reviewSceneActive else { return }
            self.reviewVoice.preview()
        }
    }
    func stopCardAudioForRecognition() { cancelSpeechPlayback(); cardSpeech.stop() }
    func showCardToast(_ text: String, short: Bool, help: URL? = nil) {
        toastTask?.cancel()
        cardToast = text
        cardToastHelp = help
        UIAccessibility.post(notification: .announcement, argument: text)
        toastTask = Task {
            // A link needs time to be reached.
            do { try await Task.sleep(nanoseconds: help != nil ? 12_000_000_000 : short ? 2_000_000_000 : 3_500_000_000) }
            catch { return }
            cardToast = nil
            cardToastHelp = nil
        }
    }
    func reloadAfterCardAPIMutation() async throws {
        audio.stop()
        try await loadNext()
        decks = try await engine.decks()
    }
    func setCurrentFlag(_ flag: Int) {
        guard let current = card else { return }
        run {
            try await self.engine.setFlag([current.id], flag: flag)
            if self.card?.id == current.id { self.card?.flag = flag }
        }
    }
    func toggleCurrentMark() {
        guard let current = card else { return }
        run {
            try await self.engine.tagNotes([current.noteID], tags: "marked", remove: current.marked)
            if self.card?.id == current.id { self.card?.marked = !current.marked }
        }
    }
    func modifyCurrent(_ operation: @escaping (StudyCard) async throws -> Void) {
        guard let card else { return }
        run {
            self.audio.stop()
            try await operation(card)
            try await self.loadNext()
            self.decks = try await self.engine.decks()
        }
    }
    /// As upstream's standard study screen, the question names the note first.
    func askToDeleteCurrentNote() {
        guard let card, !busy else { return }
        let text = (try? LegacySpeechText.parse(TypedAnswerMarkup.replace(in: card.question, with: ""), localized: false))?.map(\.text).joined(separator: " ") ?? ""
        noteDeletion = NoteDeletionRequest(cardKey: card.mutationKey, question: text.count > 200 ? String(text.prefix(200)) + "…" : text)
    }
    func deleteNote(_ request: NoteDeletionRequest) {
        noteDeletion = nil
        guard card?.mutationKey == request.cardKey else { return }
        modifyCurrent {
            try await self.engine.removeNotes([$0.noteID])
            self.showCardToast(AppText.localized("ノートを削除しました。取り消すと元に戻せます。"), short: false)
        }
    }
    func suspendCurrentNote() {
        modifyCurrent { _ = try await self.engine.call("SchedulerService.BuryOrSuspendCards", ["noteIds": [$0.noteID], "mode": "SUSPEND"]) }
    }
    func showPreviousCardInfo() {
        guard let previousCardID else { showCardToast(AppText.localized("表示できるカードがありません"), short: true); return }
        backendPage = BackendPageRequest(path: "card-info/" + previousCardID, title: AppText.localized("前のカードの情報"))
    }
    /// One target opens at once; several are offered as a choice.
    func openDeckOptionsForReview() {
        guard let card, let selected else { return }
        run { self.deckOptionsTargets = try await self.engine.deckOptionsTargets(cardID: card.id, selectedDeckID: selected.id) }
    }
    func createDeck(_ name: String) { run { try await self.engine.createDeck(name); self.decks = try await self.engine.decks() } }
    func renameDeck(_ deck: Deck, name: String) { run { try await self.engine.renameDeck(deck.id, name: name); self.decks = try await self.engine.decks() } }
    func deleteDeck(_ deck: Deck) {
        run {
            try await self.engine.backup(); try await self.engine.removeDeck(deck.id); self.decks = try await self.engine.decks()
            self.showCardToast(AppText.localized("デッキを削除しました。メニューから元に戻せます。"), short: false)
        }
    }
    func toggleAutoAdvance() {
        autoAdvance.toggle()
        showCardToast(autoAdvance ? AppText.localized("自動進行をオンにしました") : AppText.localized("自動進行をオフにしました"), short: true)
        scheduleAutoAdvance()
    }
    /// The engine reports an error when nothing can be undone; upstream only says so.
    private func requireUndo(_ available: String, message: String) -> Bool {
        if available.isEmpty { showCardToast(message, short: true) }
        return !available.isEmpty
    }
    func toggleDeckCollapsed(_ deck: Deck) {
        run {
            try await self.engine.setDeckCollapsed(deck.id, collapsed: !deck.collapsed)
            self.decks = try await self.engine.decks()
        }
    }
    func refresh() {
        run {
            self.decks = try await self.engine.decks()
            // The engine decides whether the configured interval has passed. A
            // failed backup must not hide the deck list behind an error.
            do { try await self.engine.backup(force: false) }
            catch { self.showCardToast(AppText.localized("自動バックアップを作成できませんでした。") + error.localizedDescription, short: false) }
            await self.checkBackupReminder()
        }
    }
    func select(_ deck: Deck) {
        run { try await self.startReview(deck) }
    }
    func startReview(_ deck: Deck) async throws {
        audio.stop()
        try await engine.select(deck.id)
        selected = deck
        previousCardID = nil
        autoAdvance = false // Each study session starts with automatic advance off.
        showingReviewVoice = reviewVoiceBarKey.map { UserDefaults.standard.bool(forKey: $0) } ?? false
        reviewButtonTiming = ReviewButtonTiming()
        clearTemporaryFullscreenReveal()
        congratsInfo = nil
        timebox.start(now: ProcessInfo.processInfo.systemUptime)
        timeboxReport = nil
        try await loadNext()
    }
    private func loadNext() async throws {
        cancelSpeechPlayback()
        speechContexts = [:]
        reviewVoice.finish()
        reviewVoice.discard()
        cardSpeech.stop()
        cardRecognition.cancel()
        cardScriptEvents.removeAll()
        // Clear the old card before fetching: a failed fetch must never allow a second answer.
        card = nil
        revealed = false
        typedAnswer = ""
        answerOverride = nil
        finished = false
        congratsInfo = nil
        clearTemporaryFullscreenReveal()
        card = try await engine.next()
        schedulerReady = card?.customScheduling.isEmpty ?? true
        started = Date()
        UIApplication.shared.isIdleTimerDisabled = card != nil && UserDefaults.standard.bool(forKey: "keepScreenOn")
        stoppedAt = nil
        pausedReviewSeconds = 0
        interactionPauseStarted = reviewingInteractionBlocked && card != nil ? Date() : nil
        pendingQuestionAudio = false
        finished = card == nil
        if card == nil {
            UIApplication.shared.isIdleTimerDisabled = false
            if let response = try? await engine.call("SchedulerService.CongratsInfo") {
                congratsInfo = StudyCongratsInfo(response: response)
            }
        }
        prepareVoiceSpeechContexts()
        if let card {
            if reviewingInteractionBlocked { pendingQuestionAudio = card.options.autoplay }
            else if card.options.autoplay { playReviewSides([.question]) }
            scheduleAutoAdvance()
        }
    }
    func reveal() {
        guard !revealed, !busy, !reviewingInteractionBlocked, schedulerReady, let card else { return }
        run {
            self.answerOverride = try await self.engine.compareTyped(card, provided: self.typedAnswer)
            self.revealed = true
            if card.options.stopTimerOnAnswer { self.stoppedAt = Date() }
            if card.options.interruptAudio { self.audio.stop() }
            if card.options.autoplay { self.playReviewSides([.answer], append: true) }
            self.scheduleAutoAdvance()
        }
    }
    func replay() {
        guard let card else { return }
        let sides: [ReviewSpeechScope.Side] = revealed ? (card.options.replayQuestion ? [.question, .answer] : [.answer]) : [.question]
        playReviewSides(sides)
    }
    func answer(_ rating: Int) {
        guard revealed, !reviewingInteractionBlocked, schedulerReady, let card else { return }
        run {
            self.audio.stop()
            let preferences = try await self.engine.preferences()
            let seconds = (preferences["reviewing"] as? [String: Any])?["timeLimitSecs"] as? Int ?? 0
            try await self.engine.answer(card, rating: rating, elapsed: self.elapsed())
            if UserDefaults.standard.object(forKey: "showAnswerFeedback") as? Bool ?? true {
                let labels = [AppText.localized("もう一度"), AppText.localized("難しい"), AppText.localized("普通"), AppText.localized("簡単")]
                if labels.indices.contains(rating) {
                    self.showAnswerFeedback(labels[rating])
                }
            }
            self.previousCardID = card.id
            self.timeboxReport = self.timebox.recordAnswer(limitSeconds: seconds, now: ProcessInfo.processInfo.systemUptime)
            try await self.loadNext()
            self.decks = try await self.engine.decks()
        }
    }
    private func showAnswerFeedback(_ text: String) {
        answerFeedbackTask?.cancel()
        answerFeedback = text
        answerFeedbackTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard !Task.isCancelled else { return }
            self?.answerFeedback = nil
        }
    }
    /// While the finished screen is open, learning cards come due and other
    /// changes happen; Anki's own page asks again every minute.
    func refreshCongrats() async {
        guard finished, selected != nil, !busy, !reviewingInteractionBlocked else { return }
        let engine = self.engine
        let response = try? await engine.call("SchedulerService.CongratsInfo")
        let cardIsReady = (try? await engine.next()) != nil
        guard finished, selected != nil, !busy, !reviewingInteractionBlocked, engine === self.engine else { return }
        if cardIsReady { run { try await self.loadNext() } }
        else if let response { congratsInfo = StudyCongratsInfo(response: response) }
    }
    func redo() {
        run {
            guard self.requireUndo(try await self.engine.browserUndoStatus().redo, message: AppText.localized("やり直せる操作はありません")) else { return }
            self.audio.stop()
            _ = try await self.engine.call("CollectionService.Redo")
            if self.selected != nil { try await self.loadNext() }
            self.decks = try await self.engine.decks()
        }
    }
    func undo() {
        run {
            guard self.requireUndo(try await self.engine.browserUndoStatus().undo, message: AppText.localized("取り消せる操作はありません")) else { return }
            self.audio.stop()
            try await self.engine.undo()
            if self.selected != nil { try await self.loadNext() }
            self.decks = try await self.engine.decks()
        }
    }
    /// Deletes the copy behind an import page, once that page is no longer shown.
    func releaseClosedImport() {
        guard let openImport, backendPage?.id != openImport.id else { return }
        self.openImport = nil
        openImport.release()
    }
    func importDownloadedDeck() {
        guard let url = downloadedDeck else { return }
        downloadedDeck = nil
        importFile(url, ownedFolder: url.deletingLastPathComponent())
    }
    func importFile(_ url: URL, retaining lease: IncomingImportFile? = nil, sharedReceipt: SharedInboxReceipt? = nil, ownedFolder: URL? = nil) {
        guard profilesReady else {
            deferredProfileImportReceipt?.deferUntilRequested()
            deferredProfileImport = url; deferredProfileImportLease = lease; deferredProfileImportReceipt = sharedReceipt
            return
        }
        guard !busy else { sharedReceipt?.deferUntilRequested(); return }
        run {
            var handedToWebPage = false
            defer {
                withExtendedLifetime(lease) {}
                if let ownedFolder { try? FileManager.default.removeItem(at: ownedFolder) }
                if !handedToWebPage { sharedReceipt?.deferUntilRequested() }
            }
            self.audio.stop()
            self.cardSpeech.stop()
            self.cardRecognition.cancel()
            self.cardScriptEvents.removeAll()
            self.autoTask?.cancel()
            self.pendingQuestionAudio = false
            self.showingReviewVoice = false
            self.reviewVoice.finish()
            self.reviewVoice.discard()
            self.selected = nil
            self.card = nil
            switch url.pathExtension.lowercased() {
            case "colpkg": try await self.engine.restoreCollection(url)
            default: // Text and deck packages choose their options on the bundled page.
                let local = try await self.engine.prepareImport(url)
                self.releaseClosedImport()
                let page = BackendPageRequest.importing(local, sharedReceipt: sharedReceipt)
                self.openImport = page
                self.backendPage = page
                handedToWebPage = true
            }
            if !handedToWebPage, let sharedReceipt, !(await sharedReceipt.accept()) {
                self.error = AppText.localized("取り込みは完了しましたが、共有の受信トレイに元のファイルが残っています。")
            }
            self.decks = try await self.engine.decks()
        }
    }
    func playTag(answer: Bool, index: Int) {
        guard let card else { return }
        let tags = answer ? card.answerAV : card.questionAV
        guard tags.indices.contains(index) else { return }
        cancelSpeechPlayback()
        audio.play([tags[index]], media: engine.media)
    }
    func schedulingRequest(_ method: String, input: String, key: String) async throws -> String {
        guard let current = card, current.mutationKey == key, !revealed else { throw EngineError(message: AppText.localized("学習対象のカードが変わりました。")) }
        if method == "getSchedulingStatesWithContext" {
            return try await engine.call("_encode/get_scheduling_states_with_context", ["states": current.states, "context": current.context])["data"] as? String ?? ""
        }
        guard method == "setSchedulingStates" else { throw EngineError(message: AppText.localized("未対応のスケジューラー操作です。")) }
        let request = try await engine.call("_decode/set_scheduling_states", ["data": input])
        guard request["key"] as? String == key, let states = request["states"] as? [String: Any] else { throw EngineError(message: AppText.localized("スケジューラーの応答が一致しません。")) }
        let labels = try await engine.call("SchedulerService.DescribeNextStates", states)
        guard var updated = card, updated.mutationKey == key, !revealed else { throw EngineError(message: AppText.localized("学習対象のカードが変わりました。")) }
        updated.states = states
        updated.intervals = labels["vals"] as? [String] ?? []
        card = updated
        schedulerReady = true
        scheduleAutoAdvance()
        return ""
    }
    func schedulingFailed(_ message: String, key: String) {
        guard card?.mutationKey == key, !revealed, !schedulerReady else { return }
        schedulerReady = true
        error = AppText.localized("カスタムスケジューラーを適用できませんでした。標準の学習状態を使います。\n") + message
    }
    func elapsed() -> TimeInterval { max(0, (stoppedAt ?? interactionPauseStarted ?? Date()).timeIntervalSince(started) - pausedReviewSeconds) }
    func scheduleAutoAdvance() {
        autoTask?.cancel()
        guard autoAdvance, schedulerReady, !reviewingInteractionBlocked, let card else { return }
        let isAnswer = revealed
        let delay = isAnswer ? card.options.answerSeconds : card.options.questionSeconds
        guard delay > 0 else { return }
        autoTask = Task {
            do {
                // The configured time starts after the audio, so there is always time to think.
                while card.options.waitForAudio && audio.isPlaying { try await Task.sleep(nanoseconds: 100_000_000) }
                try await Task.sleep(nanoseconds: UInt64(min(delay, 86400) * 1_000_000_000))
                try Task.checkCancellation()
                guard self.card?.mutationKey == card.mutationKey, revealed == isAnswer, !busy, !reviewingInteractionBlocked else { return }
                if !isAnswer {
                    if card.options.questionAction == "QUESTION_ACTION_SHOW_REMINDER" { timedReminder = true }
                    else { reveal() }
                } else {
                    switch card.options.answerAction {
                    case "ANSWER_ACTION_ANSWER_AGAIN": answer(0)
                    case "ANSWER_ACTION_ANSWER_GOOD": answer(2)
                    case "ANSWER_ACTION_ANSWER_HARD": answer(1)
                    case "ANSWER_ACTION_SHOW_REMINDER": timedReminder = true
                    default: modifyCurrent { try await self.engine.bury([$0.id]) }
                    }
                }
            } catch {}
        }
    }
    func replayStop() { scheduleConditionalReminderRefresh(); cancelSpeechPlayback(); reviewVoice.finish(); pauseReviewScene(); cardRecognition.cancel(); cardSpeech.stop(); audio.stop(); autoTask?.cancel(); UIApplication.shared.isIdleTimerDisabled = false }
    func leave() {
        reminderRefreshTask?.cancel()
        timebox.clear(); timeboxReport = nil
        cancelSpeechPlayback()
        speechContexts = [:]
        showingReviewVoice = false
        reviewVoice.finish()
        reviewVoice.discard()
        cardSpeech.stop()
        cardRecognition.cancel()
        cardScriptEvents.removeAll()
        audio.stop()
        selected = nil
        pendingQuestionAudio = false
        card = nil
        finished = false
        congratsInfo = nil
        clearTemporaryFullscreenReveal()
        autoTask?.cancel()
        UIApplication.shared.isIdleTimerDisabled = false
        run {
            self.decks = try await self.engine.decks()
            // The engine decides whether the configured interval has passed.
            try await self.engine.backup(force: false)
        }
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: [url], applicationActivities: nil) }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

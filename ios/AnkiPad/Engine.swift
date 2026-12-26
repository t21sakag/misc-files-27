import Foundation

struct EngineError: LocalizedError {
    let message: String
    var kind: Int? = nil
    var errorDescription: String? { message }
}
struct StudyCard {
    let id: String
    let noteID: String
    let deckID: String
    let ordinal: Int
    var flag: Int
    var marked: Bool
    let typing: TypedAnswerSpec?
    let options: ReviewOptions
    let question: String
    let answer: String
    let css: String
    var states: [String: Any]
    var intervals: [String]
    let context: [String: Any]
    let customScheduling: String
    let mutationKey: String
    let questionAV: [[String: Any]]
    let answerAV: [[String: Any]]
    let counts: String
}

actor Engine {
    private let preferredLanguages: [String]?
    private var transport: BackendTransport?
    private var opened = false
    private var syncAbortRequested = false
    private var activeSyncCall: UUID?
    var stickyFieldValues: [String: [String: String]] = [:]
    nonisolated let root: URL
    private let usable: Bool
    nonisolated var media: URL { root.appendingPathComponent("collection.media", isDirectory: true) }

    /// Without a root it only stands in until the profile is known. It must not open anything:
    /// a second connection keeps the real one out ("Anki already open").
    init(root profileRoot: URL? = nil, preferredLanguages: [String]? = nil) {
        self.preferredLanguages = preferredLanguages ?? AppText.backendLanguages
        usable = profileRoot != nil
        root = profileRoot ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AnkiPad", isDirectory: true)
    }
    func close() throws {
        if opened { _ = try raw("CollectionService.CloseCollection") }
        opened = false
        transport = nil
    }
    private func start() throws {
        guard !opened else { return }
        guard usable else { throw EngineError(message: AppText.localized("コレクションを準備しています。")) }
        try FileManager.default.createDirectory(at: media, withIntermediateDirectories: true)
        if transport == nil { transport = try BackendTransport(preferredLanguages: preferredLanguages) }
        _ = try raw("CollectionService.OpenCollection", [
            "collectionPath": root.appendingPathComponent("collection.anki2").path,
            "mediaFolderPath": media.path,
            "mediaDbPath": root.appendingPathComponent("collection.media.db2").path
        ])
        opened = true
        #if DEBUG
        traceBrowserUndo("collection.open")
        #endif
    }
    private func raw(_ method: String, _ args: [String: Any] = [:]) throws -> [String: Any] {
        guard let transport else { throw EngineError(message: AppText.localized("学習エンジンが閉じられています。")) }
        return try transport.call(method, args)
    }
    func longCall(_ method: String, _ args: [String: Any]) async throws -> [String: Any] {
        try start()
        // Asking for the server status is not part of a sync session, so an
        // earlier failed or cancelled sync must not block it.
        let isSyncCall = method.hasPrefix("SyncService.") && method != "SyncService.SyncStatus"
        if isSyncCall && syncAbortRequested { throw CancellationError() }
        let callID = UUID()
        if isSyncCall { activeSyncCall = callID }
        defer { if activeSyncCall == callID { activeSyncCall = nil } }
        let transport = self.transport!
        return try await Task.detached(priority: .userInitiated) { try transport.call(method, args) }.value
    }
    func call(_ method: String, _ args: [String: Any] = [:]) throws -> [String: Any] {
        try start()
        return try raw(method, args)
    }
    func decks() throws -> [Deck] {
        let tree = try call("DecksService.DeckTree", ["now": String(Int64(Date().timeIntervalSince1970))])
        let current = try call("DecksService.GetCurrentDeck")["id"] as? String
        return Deck.flatten(tree["children"] as? [[String: Any]] ?? []).map { deck in
            var deck = deck; deck.isSelected = deck.id == current; return deck
        }
    }
    func setDeckCollapsed(_ id: String, collapsed: Bool) throws {
        _ = try call("DecksService.SetDeckCollapsed", ["deckId": id, "collapsed": collapsed, "scope": "REVIEWER"])
    }

    func select(_ id: String) throws { _ = try call("DecksService.SetCurrentDeck", ["did": id]) }
    func next() throws -> StudyCard? {
        let queue = try call("SchedulerService.GetQueuedCards", ["fetchLimit": 1])
        guard let queued = (queue["cards"] as? [[String: Any]])?.first,
              let card = queued["card"] as? [String: Any], let id = card["id"] as? String,
              var states = queued["states"] as? [String: Any] else { return nil }
        if let customData = card["customData"] as? String {
            for key in ["current", "again", "hard", "good", "easy"] {
                var state = states[key] as? [String: Any] ?? [:]
                state["customData"] = customData
                states[key] = state
            }
        }
        let rendered = try call("CardRenderingService.RenderExistingCard", ["cardId": id, "partialRender": true])
        func text(_ key: String, front: String? = nil) throws -> String {
            try TemplateNodeText.render(rendered[key] as? [[String: Any]] ?? [], frontSide: front)
        }
        let note = try call("NotesService.GetNote", ["nid": card["noteId"] as? String ?? "0"])
        let type = try noteType(note["notetypeId"] as? String ?? "0")
        let latexSVG = (type["config"] as? [String: Any])?["latexSvg"] as? Bool ?? false
        let q = try templateAV(text("questionNodes"), questionSide: true, latexSVG: latexSVG)
        let a = try templateAV(text("answerNodes", front: q["text"] as? String ?? ""), questionSide: false, latexSVG: latexSVG)
        let descriptions = try call("SchedulerService.DescribeNextStates", states)
        let customScheduling = try call("ConfigService.GetConfigString", ["key": "CARD_STATE_CUSTOMIZER"])["val"] as? String ?? ""
        let options = try reviewOptions(card: card)
        let typing = try typingSpec(question: q["text"] as? String ?? "", noteID: card["noteId"] as? String ?? "0", ordinal: card["templateIdx"] as? Int ?? 0)
        return StudyCard(id: id, noteID: card["noteId"] as? String ?? "0", deckID: card["deckId"] as? String ?? "1", ordinal: card["templateIdx"] as? Int ?? 0, flag: (card["flags"] as? Int ?? 0) & 7, marked: (note["tags"] as? [String] ?? []).contains(where: { $0.lowercased() == "marked" }), typing: typing, options: options, question: q["text"] as? String ?? "", answer: a["text"] as? String ?? "",
            css: rendered["css"] as? String ?? "", states: states, intervals: descriptions["vals"] as? [String] ?? [],
            context: queued["context"] as? [String: Any] ?? [:], customScheduling: customScheduling, mutationKey: UUID().uuidString,
            questionAV: q["avTags"] as? [[String: Any]] ?? [], answerAV: a["avTags"] as? [[String: Any]] ?? [],
            counts: AppText.localized("新規 \(queue["newCount"] as? Int ?? 0) · 学習 \(queue["learningCount"] as? Int ?? 0) · 復習 \(queue["reviewCount"] as? Int ?? 0)"))
    }
    func answer(_ card: StudyCard, rating: Int, elapsed: TimeInterval) throws {
        let keys = ["again", "hard", "good", "easy"]
        guard keys.indices.contains(rating), let current = card.states["current"], let next = card.states[keys[rating]] else {
            throw EngineError(message: AppText.localized("学習状態を取得できません。"))
        }
        _ = try call("SchedulerService.AnswerCard", ["cardId": card.id, "currentState": current,
            "newState": next, "rating": rating, "answeredAtMillis": String(Int64(Date().timeIntervalSince1970 * 1000)),
            "millisecondsTaken": min(card.options.capMilliseconds, max(0, Int(elapsed * 1000)))])
    }
    func undo() throws {
        #if DEBUG
        traceBrowserUndo("undo.before")
        #endif
        _ = try call("CollectionService.Undo")
        #if DEBUG
        traceBrowserUndo("undo.after")
        #endif
    }
    #if DEBUG
    func traceBrowserUndo(_ phase: String) {
        guard UITestIsolation.namespace() != nil,
              ProcessInfo.processInfo.arguments.contains("--uitest-browser-undo-trace") else { return }
        let status = try? call("CollectionService.GetUndoStatus")
        NSLog("browser.undo.trace pid=%d phase=%@ status=%@", ProcessInfo.processInfo.processIdentifier,
              phase, String(describing: status))
    }
    #endif
    /// Runs detached so progress and abort requests remain available.
    /// An export never changes the collection.
    func export(_ configuration: ExportConfiguration, scope: ExportScope, label: String) async throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("export", isDirectory: true)
        // Earlier files were already handed to the share sheet.
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(configuration.fileName(label: label))
        let request = configuration.request(outputPath: url.path, scope: scope)
        if configuration.format == .collection { try exportCollection(request.arguments) }
        else { _ = try await longCall(request.method, request.arguments) }
        return url
    }
    #if DEBUG
    func importTestFixture(_ url: URL) throws {
        try start()
        let local = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".apkg")
        try FileManager.default.copyItem(at: url, to: local)
        defer { try? FileManager.default.removeItem(at: local) }
        var options = try call("ImportExportService.GetImportAnkiPackagePresets")
        options["withScheduling"] = true
        options["withDeckConfigs"] = true
        _ = try call("ImportExportService.ImportAnkiPackage", ["packagePath": local.path, "options": options])
    }
    /// Importing never replaces the options of the default deck, so tests set its seconds here.
    func setTestAutoAdvance(seconds: Int) throws {
        var preset = try call("DeckConfigService.GetDeckConfig", ["dcid": "1"])
        var config = preset["config"] as? [String: Any] ?? [:]
        config["secondsToShowQuestion"] = seconds
        config["secondsToShowAnswer"] = seconds
        config["answerAction"] = "ANSWER_ACTION_ANSWER_GOOD"
        config["waitForAudio"] = false
        preset["config"] = config
        _ = try call("DeckConfigService.UpdateDeckConfigs", ["targetDeckId": "1", "configs": [preset]])
    }
    #endif
    func applyCustomSyncCertificate(_ pem: String?) throws {
        let result = try call("SyncService.SetCustomCertificate", ["val": pem ?? ""])
        guard result["val"] as? Bool == true else {
            throw EngineError(message: AppText.localized("独自同期サーバーの証明書を適用できませんでした。"))
        }
    }
    func login(username: String, password: String, endpoint: String?,
               customCertificatePEM: String? = CustomSyncCertificateStore.pem()) async throws -> SyncCredentials {
        try applyCustomSyncCertificate((endpoint?.isEmpty == false) ? customCertificatePEM : nil)
        var request: [String: Any] = ["username": username, "password": password]
        if let endpoint, !endpoint.isEmpty { request["endpoint"] = endpoint }
        let auth = try await longCall("SyncService.SyncLogin", request)
        guard let key = auth["hkey"] as? String, !key.isEmpty else { throw EngineError(message: AppText.localized("ログイン情報を取得できませんでした。")) }
        return SyncCredentials(username: username, hkey: key, endpoint: auth["endpoint"] as? String)
    }
    func sync(_ credentials: SyncCredentials, syncMedia: Bool = true,
              customCertificatePEM: String? = CustomSyncCertificateStore.pem()) async throws -> SyncDecision {
        try applyCustomSyncCertificate((credentials.endpoint?.isEmpty == false) ? customCertificatePEM : nil)
        try backup(force: false)
        let result = try await longCall("SyncService.SyncCollection", ["auth": credentials.request, "syncMedia": syncMedia])
        var cardCount = 0
        var deckCount = 0
        if ["FULL_SYNC", "FULL_DOWNLOAD", "FULL_UPLOAD"].contains(result["required"] as? String ?? "") {
            // Protobuf omits an empty repeated field; a successful empty search
            // therefore has no `ids` key. Backend errors still propagate.
            let ids = try call("SearchService.SearchCards", ["search": ""])["ids"] as? [String] ?? []
            let entries = try call("DecksService.GetDeckNames", ["includeFiltered": true])["entries"] as? [[String: Any]] ?? []
            cardCount = ids.count
            deckCount = entries.count
        }
        return SyncDecision(response: result, localCardCount: cardCount, localDeckCount: deckCount)
    }
    /// Omitting `serverUsn` makes the engine skip media, as upstream does when media fetching is off.
    func fullSync(_ credentials: SyncCredentials, upload: Bool, serverUSN: Int, syncMedia: Bool = true,
                  customCertificatePEM: String? = CustomSyncCertificateStore.pem()) async throws {
        try applyCustomSyncCertificate((credentials.endpoint?.isEmpty == false) ? customCertificatePEM : nil)
        if upload {
            let ids = try call("SearchService.SearchCards", ["search": ""])["ids"] as? [String] ?? []
            guard !ids.isEmpty else { throw EngineError(message: AppText.localized("空のコレクションはAnkiWebにアップロードできません。ダウンロードで同期してください。")) }
        }
        try backup()
        var request: [String: Any] = ["auth": credentials.request, "upload": upload]
        if syncMedia { request["serverUsn"] = serverUSN }
        _ = try await longCall("SyncService.FullUploadOrDownload", request)
    }
    /// Upstream `modSchema(check = false)`: the next sync must replace one side completely.
    func forceOneWaySync() throws {
        _ = try call("_droid/force_one_way_sync")
    }
    func mediaSyncStatus() throws -> [String: Any] { try raw("SyncService.MediaSyncStatus") }
    func beginSyncSession() { syncAbortRequested = false }
    func localSyncState() throws -> LocalSyncState {
        let result = try call("_droid/local_sync_status")
        guard let neverSynced = result["neverSynced"] as? Bool, let hasChanges = result["hasChanges"] as? Bool, let modification = result["modification"] as? String else {
            throw EngineError(message: AppText.localized("ローカルの同期状態を確認できませんでした。"))
        }
        return LocalSyncState(neverSynced: neverSynced, hasChanges: hasChanges, modification: modification,
                              schemaChanged: result["schemaChanged"] as? Bool ?? false)
    }
    func abortSync() async throws {
        syncAbortRequested = true
        guard transport != nil else { return }
        while true {
            _ = try raw("SyncService.AbortSync")
            _ = try raw("SyncService.AbortMediaSync")
            let mediaActive: Bool
            do { mediaActive = try raw("SyncService.MediaSyncStatus")["active"] as? Bool == true }
            catch let failure as EngineError where failure.kind == 2 { mediaActive = false }
            if activeSyncCall == nil && !mediaActive { return }
            // A detached network call may not have registered its Rust abort
            // handle yet. Keep cancellation latched until it has unwound.
            try await Task.sleep(nanoseconds: 30_000_000)
        }
    }
    /// Returns false when the engine skipped an unnecessary backup.
    @discardableResult func backup(force: Bool = true) throws -> Bool {
        try start()
        let folder = root.appendingPathComponent("backups", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return try raw("CollectionService.CreateBackup", ["backupFolder": folder.path, "force": force, "waitForCompletion": true])["val"] as? Bool ?? false
    }

    /// The backend closes the collection while it writes a collection package.
    private func exportCollection(_ arguments: [String: Any]) throws {
        try start()
        do { _ = try raw("ImportExportService.ExportCollectionPackage", arguments) }
        catch { opened = false; try? start(); throw error }
        opened = false
        try start()
    }
    func restoreCollection(_ url: URL) throws {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let local = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".colpkg")
        try FileManager.default.copyItem(at: url, to: local)
        defer { try? FileManager.default.removeItem(at: local) }
        // A collection which does not open cannot be backed up either. It is kept as a file instead.
        guard openProblem() == nil else {
            try replaceBrokenCollection { try importCollection(local) }
            return
        }
        try backup()
        _ = try raw("CollectionService.CloseCollection")
        opened = false
        do {
            try importCollection(local)
            try start()
        } catch { try? start(); throw error }
    }
    private func importCollection(_ package: URL) throws {
        _ = try raw("ImportExportService.ImportCollectionPackage", ["colPath": root.appendingPathComponent("collection.anki2").path,
            "backupPath": package.path, "mediaFolder": media.path, "mediaDb": root.appendingPathComponent("collection.media.db2").path])
    }
    /// Why the collection cannot be opened. Nil when it is open or opens now.
    func openProblem() -> String? {
        do { try start(); return nil } catch { return error.localizedDescription }
    }
    /// Starts with an empty collection when the present one does not open.
    func replaceBrokenWithNewCollection() throws {
        guard openProblem() != nil else { return }
        try replaceBrokenCollection {}
    }
    private func replaceBrokenCollection(_ create: () throws -> Void) throws {
        let broken = try BrokenCollection.setAside(in: root)
        do { try create(); try start() }
        catch {
            if opened { _ = try? raw("CollectionService.CloseCollection"); opened = false }
            try broken.putBack()
            throw error
        }
    }

}

// Backend uses internal Rust mutexes. A strong reference retains the native handle
// throughout network work; only progress/abort calls run concurrently with it.
final class BackendTransport: @unchecked Sendable {
    private let handle: UnsafeMutableRawPointer
    init(preferredLanguages: [String]? = nil) throws {
        var error: UnsafeMutablePointer<CChar>?
        let opened: UnsafeMutableRawPointer?
        if let preferredLanguages {
            let data = try JSONEncoder().encode(preferredLanguages)
            opened = String(decoding: data, as: UTF8.self).withCString { ap_open_with_languages($0, &error) }
        } else { opened = ap_open(&error) }
        guard let handle = opened else {
            let message = error.map { String(cString: $0) } ?? AppText.localized("学習エンジンを起動できませんでした。")
            if let error { ap_string_free(error) }
            throw EngineError(message: message)
        }
        self.handle = handle
    }
    deinit { ap_close(handle) }
    func call(_ method: String, _ args: [String: Any] = [:]) throws -> [String: Any] {
        let data = try JSONSerialization.data(withJSONObject: args, options: [.sortedKeys])
        let request = String(decoding: data, as: UTF8.self)
        guard let result = method.withCString({ m in request.withCString { ap_call(handle, m, $0) } }) else {
            throw EngineError(message: AppText.localized("エンジンから応答がありません。"))
        }
        defer { ap_string_free(result) }
        let envelope = try JSONSerialization.jsonObject(with: Data(String(cString: result).utf8)) as? [String: Any]
        if let error = envelope?["error"] as? String { throw EngineError(message: error, kind: envelope?["errorKind"] as? Int) }
        guard let value = envelope?["ok"] as? [String: Any] else { throw EngineError(message: AppText.localized("エンジンの応答を読み取れません。")) }
        return value
    }
}

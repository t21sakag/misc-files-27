import SwiftUI
import WebKit

struct BackendPageRequest: Identifiable {
    let id = UUID()
    let path: String
    let title: String
    var noteIDs: [String] = []
    var sharedReceipt: SharedInboxReceipt?
    /// A private copy which this page owns, in a folder of its own.
    var importedFile: URL?
    /// The deck which was selected before this page needed another one.
    var previousDeck: String?
    static func importing(_ file: URL, sharedReceipt: SharedInboxReceipt? = nil) -> BackendPageRequest {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/")
        let isPackage = file.pathExtension.lowercased() == "apkg"
        return BackendPageRequest(path: (isPackage ? "import-anki-package/" : "import-csv/") + (file.path.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""),
            title: isPackage ? AppText.localized("デッキを取り込む") : AppText.localized("テキストを取り込む"), sharedReceipt: sharedReceipt, importedFile: file)
    }
    /// Called by the screen that opened the page, after its sheet has closed.
    /// The page itself cannot tell: SwiftUI also reports it as disappeared when
    /// it opens while the sheet before it is still closing.
    @MainActor func release() {
        sharedReceipt?.deferUntilRequested()
        if let importedFile { try? FileManager.default.removeItem(at: importedFile.deletingLastPathComponent()) }
    }
}
struct BackendPageView: View {
    @ObservedObject var model: StudyModel
    let request: BackendPageRequest
    var onClose: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var server: StaticAssetServer?
    @State private var url: URL?
    @State private var error: String?
    @State private var closeRequest: (() -> Void)?
    @State private var showDiscard = false
    @State private var saveRequest: (() -> Void)?
    @State private var pdfRequest: (() throws -> URL)?
    @State private var runScript: ((String) -> Void)?
    @State private var choosingDeck = false
    @State private var exportedPDF: URL?
    @State private var importing = false
    @State private var stopping = false
    @State private var themeInspection = 0
    @State private var themeReport = ""
    var body: some View {
        NavigationStack {
            Group {
                if let url { BackendWebView(url: url, model: model, noteIDs: request.noteIDs, close: finish, sharedReceipt: request.sharedReceipt, ready: { closeRequest = $0 }, saveReady: { saveRequest = $0 }, pdfReady: { pdfRequest = $0 }, scriptReady: { runScript = $0 }, importing: { importing = $0; if !$0 { stopping = false } }, inspection: themeInspection, themeObserved: { themeReport = $0 }) }
                else if let error { ContentUnavailableView(AppText.localized("画面を開けませんでした"), systemImage: "exclamationmark.triangle", description: Text(error)) }
                else { ProgressView() }
            }
            .studyThemeSurface().navigationTitle(request.title).navigationBarTitleDisplayMode(.inline)
            .overlay(alignment: .bottomLeading) {
                #if DEBUG
                if UITestIsolation.namespace() != nil && ProcessInfo.processInfo.arguments.contains("--uitest-backend-theme") {
                    VStack {
                        Button("Inspect backend theme") { themeInspection += 1 }.accessibilityIdentifier("backend-theme-inspect")
                        Text("Backend theme observation").accessibilityIdentifier("backend-theme-report").accessibilityValue(themeReport)
                    }.font(.caption2)
                }
                #endif
            }
            .sheet(isPresented: $choosingDeck) {
                DeckSelectionView(model: model, currentID: nil) { id in
                    if let name = model.decks.first(where: { $0.id == id })?.fullName { showStatistics(of: name) }
                }
            }
            .sheet(isPresented: Binding(get: { exportedPDF != nil }, set: { if !$0 { exportedPDF = nil } })) { if let exportedPDF { ShareSheet(url: exportedPDF) } }
            .toolbar {
                if request.path == "graphs" {
                    ToolbarItem(placement: .primaryAction) {
                        Button(AppText.localized("デッキを選ぶ"), systemImage: "rectangle.stack") { choosingDeck = true }
                            .disabled(runScript == nil).accessibilityIdentifier("statistics-deck")
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Button(AppText.localized("PDFで書き出す"), systemImage: "square.and.arrow.up") {
                            do { exportedPDF = try pdfRequest?() } catch { model.error = error.localizedDescription }
                        }.disabled(pdfRequest == nil).accessibilityIdentifier("statistics-export-pdf")
                    }
                }
                if request.path.hasPrefix("image-occlusion/") {
                    ToolbarItem(placement: .primaryAction) { Button(AppText.localized("保存")) { saveRequest?() }.disabled(saveRequest == nil).accessibilityIdentifier("occlusion-save") }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if importing {
                        // The page then shows why the import stopped; nothing was changed.
                        Button(AppText.localized("中止")) {
                            stopping = true
                            Task { do { try await model.engine.stopImport() } catch { model.error = error.localizedDescription } }
                        }.disabled(stopping).accessibilityIdentifier("backend-import-stop")
                    } else {
                        Button(AppText.localized("閉じる")) {
                            if request.path.hasPrefix("image-occlusion/") { showDiscard = true }
                            else if let closeRequest { closeRequest() } else { finish() }
                        }.accessibilityIdentifier("backend-close")
                    }
                } }
            .interactiveDismissDisabled(importing || request.path.hasPrefix("deck-options") || request.path.hasPrefix("image-occlusion/"))
            .alert(AppText.localized("マスクの変更を破棄しますか？"), isPresented: $showDiscard) {
                Button(AppText.localized("編集を続ける"), role: .cancel) {}.accessibilityIdentifier("occlusion-continue")
                Button(AppText.localized("破棄"), role: .destructive) { finish() }.accessibilityIdentifier("occlusion-discard")
            } message: { Text(AppText.localized("保存していない画像穴埋めの変更は失われます。")) }
            .task {
                do {
                    let server = StaticAssetServer(root: Bundle.main.resourceURL!.appendingPathComponent("backend"))
                    self.server = server
                    let base = try await server.start()
                    url = URL(string: "/" + request.path, relativeTo: base)?.absoluteURL
                } catch { self.error = error.localizedDescription }
            }
        }
    }
    /// Fills in the page's own search field, as upstream.
    private func showStatistics(of deck: String) {
        Task {
            do {
                let search = try await model.engine.call("SearchService.BuildSearchString", ["deck": deck])["val"] as? String ?? ""
                let argument = String(decoding: try JSONEncoder().encode(search), as: UTF8.self)
                runScript?("(()=>{const box=document.getElementById('statisticsSearchText');box.value=\(argument);box.dispatchEvent(new Event('input',{bubbles:true}));box.dispatchEvent(new Event('change'));})();")
            } catch { model.error = error.localizedDescription }
        }
    }
    private func finish() {
        if let onClose { onClose() } else { dismiss() }
        model.refreshAfterEditing(returningTo: request.previousDeck)
    }
}

struct BackendWebView: UIViewRepresentable {
    @AppStorage("dayTheme") private var dayTheme = "1"
    @AppStorage("nightTheme") private var nightTheme = "3"
    @Environment(\.colorScheme) private var colorScheme
    let url: URL
    let model: StudyModel
    let noteIDs: [String]
    let close: () -> Void
    var sharedReceipt: SharedInboxReceipt? = nil
    let ready: (@escaping () -> Void) -> Void
    let saveReady: (@escaping () -> Void) -> Void
    var pdfReady: (@escaping () throws -> URL) -> Void = { _ in }
    var scriptReady: (@escaping (String) -> Void) -> Void = { _ in }
    var importing: (Bool) -> Void = { _ in }
    var inspection = 0
    var themeObserved: ((String) -> Void)? = nil
    private var theme: StudyTheme { StudyTheme.resolve(dark: colorScheme == .dark, day: dayTheme, night: nightTheme) }
    func makeCoordinator() -> Coordinator { Coordinator(model: model, origin: url, noteIDs: noteIDs, close: close, sharedReceipt: sharedReceipt, importing: importing) }
    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.addScriptMessageHandler(context.coordinator, contentWorld: .page, name: "ankiBackend")
        configuration.userContentController.addUserScript(WKUserScript(source: Self.bridge, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        configuration.userContentController.addUserScript(WKUserScript(source: theme.backendScript, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        view.uiDelegate = context.coordinator
        applyNativeTheme(view)
        context.coordinator.theme = theme
        view.load(URLRequest(url: theme.backendURL(url)))
        DispatchQueue.main.async {
            saveReady { [weak view] in
                    let unavailable = String(decoding: (try? JSONEncoder().encode(AppText.localized("画像穴埋めの準備ができていません。"))) ?? Data("\"\"".utf8), as: UTF8.self)
                    view?.evaluateJavaScript("if (typeof globalThis.anki?.imageOcclusion?.save === 'function') { globalThis.anki.imageOcclusion.save(); } else { throw new Error(\(unavailable)); }") { _, error in
                    if let error { context.coordinator.model.error = error.localizedDescription }
                }
            }
            scriptReady { [weak view] script in view?.evaluateJavaScript(script, completionHandler: nil) }
            pdfReady { [weak view] in
                guard let view else { throw EngineError(message: AppText.localized("PDFを作成できませんでした。")) }
                let formatter = DateFormatter()
                formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.dateFormat = "yyyyMMddHHmmss"
                return try PagePDF.write(view, name: "AnkiPad-stats-" + formatter.string(from: Date()) + ".pdf")
            }
            ready { [weak view] in
                guard let view else { context.coordinator.close(); return }
                view.evaluateJavaScript("typeof globalThis.anki?.deckOptionsPendingChanges === 'function'") { value, _ in
                    if value as? Bool == true { view.evaluateJavaScript("globalThis.anki.deckOptionsPendingChanges()", completionHandler: nil) }
                    else { context.coordinator.close() }
                }
            }
        }
        return view
    }
    private func applyNativeTheme(_ view: WKWebView) {
        view.overrideUserInterfaceStyle = theme.backendIsDark ? .dark : .light
        view.isOpaque = false
        view.backgroundColor = theme.nativeBackground
        view.scrollView.backgroundColor = theme.nativeBackground
    }
    func updateUIView(_ view: WKWebView, context: Context) {
        applyNativeTheme(view)
        if context.coordinator.theme != theme {
            context.coordinator.theme = theme
            view.configuration.userContentController.removeAllUserScripts()
            view.configuration.userContentController.addUserScript(WKUserScript(source: Self.bridge, injectionTime: .atDocumentStart, forMainFrameOnly: true))
            view.configuration.userContentController.addUserScript(WKUserScript(source: theme.backendScript, injectionTime: .atDocumentStart, forMainFrameOnly: true))
            view.evaluateJavaScript(theme.backendScript, completionHandler: nil)
        }
        #if DEBUG
        if context.coordinator.inspection != inspection, UITestIsolation.namespace() != nil {
            context.coordinator.inspection = inspection
            view.evaluateJavaScript("JSON.stringify({night:document.documentElement.classList.contains('night-mode'),bootstrap:document.documentElement.dataset.bsTheme,theme:document.documentElement.dataset.studyBackendTheme,scheme:getComputedStyle(document.documentElement).colorScheme,body:getComputedStyle(document.body).backgroundColor,canvas:getComputedStyle(document.documentElement).getPropertyValue('--canvas').trim(),hash:location.hash})") { value, _ in
                themeObserved?(value as? String ?? "")
            }
        }
        #endif
    }
    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        view.stopLoading()
        view.configuration.userContentController.removeScriptMessageHandler(forName: "ankiBackend", contentWorld: .page)
    }
    private static let bridge = """
    (() => {
      const originalFetch = window.fetch.bind(window);
      window.fetch = async (input, options = {}) => {
        const url = new URL(typeof input === 'string' ? input : input.url, location.href);
        if (url.origin === location.origin && url.pathname.startsWith('/_anki/') && options.method === 'POST') {
          const bytes = new Uint8Array(options.body || []);
          let string = ''; for (let offset = 0; offset < bytes.length; offset += 8192) string += String.fromCharCode(...bytes.subarray(offset, offset + 8192));
          try {
            const result = await window.webkit.messageHandlers.ankiBackend.postMessage({method: url.pathname.slice(7).replace(/[A-Z]/g, letter => '_' + letter.toLowerCase()), data: btoa(string)});
            const binary = atob(result);
            return new Response(Uint8Array.from(binary, c => c.charCodeAt(0)), {status:200, headers:{'Content-Type':'application/binary'}});
          } catch(error) { return new Response(String(error), {status:500}); }
        }
        return originalFetch(input, options);
      };
      window.bridgeCommand = (command, callback) => window.webkit.messageHandlers.ankiBackend.postMessage({command}).then(value => callback?.(value));
    })();
    """
    @MainActor final class Coordinator: NSObject, WKScriptMessageHandlerWithReply, WKNavigationDelegate, WKUIDelegate {
        let model: StudyModel
        let origin: URL
        let noteIDs: [String]
        var theme: StudyTheme?
        var inspection = 0
        private let completeClose: () -> Void
        private let sharedReceipt: SharedInboxReceipt?
        private let importing: (Bool) -> Void
        private var closed = false
        func close() {
            guard !closed else { return }
            closed = true
            completeClose()
        }
        init(model: StudyModel, origin: URL, noteIDs: [String], close: @escaping () -> Void, sharedReceipt: SharedInboxReceipt?, importing: @escaping (Bool) -> Void) {
            self.importing = importing
            self.model = model; self.origin = origin; self.noteIDs = noteIDs; self.completeClose = close; self.sharedReceipt = sharedReceipt
        }
        private func acceptSharedContent() async {
            if let sharedReceipt, !(await sharedReceipt.accept()) {
                model.error = AppText.localized("取り込みは完了しましたが、共有の受信トレイに元のファイルが残っています。")
            }
        }
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage, replyHandler: @escaping (Any?, String?) -> Void) {
            guard message.frameInfo.isMainFrame,
                  message.frameInfo.request.url?.host == origin.host,
                  message.frameInfo.request.url?.port == origin.port,
                  let body = message.body as? [String: Any] else { replyHandler(nil, "Invalid application frame"); return }
            if let command = body["command"] as? String {
                if command.hasPrefix("browserSearch:") {
                    model.browserSearch = String(command.dropFirst("browserSearch:".count)).trimmingCharacters(in: .whitespaces)
                    close()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.model.showingBrowser = true }
                }
                replyHandler("", nil)
                return
            }
            guard let method = body["method"] as? String, let input = body["data"] as? String else { replyHandler(nil, "Invalid request"); return }
            Task { @MainActor in
                do {
                    if method == "deck_options_ready" { replyHandler("", nil); return }
                    // The bundled importer sends this before it renders its
                    // result log. Acknowledge committed shared input, but keep
                    // the result visible until an explicit close request.
                    if method == "import_done" { await acceptSharedContent(); replyHandler("", nil); return }
                    if ["deck_options_require_close", "import_dialog_require_close", "close_edit_current", "close_add_cards"].contains(method) { close(); replyHandler("", nil); return }
                    if method == "ask_user" || method == "show_message_box" {
                        let request = try await model.engine.call("_decode/" + method, ["data": input])
                        let response = await dialog(title: request["title"] as? String ?? "AnkiPad", text: request["text"] as? String ?? "", confirm: method == "ask_user")
                        let encoded = try await model.engine.call("_encode/" + method, method == "ask_user" ? ["val": response] : [:])
                        replyHandler(encoded["data"] as? String ?? "", nil)
                        return
                    }
                    if method == "get_change_notetype_info" && !noteIDs.isEmpty {
                        let request = try await model.engine.call("_decode/" + method, ["data": input])
                        var response = try await model.engine.call("NotetypesService.GetChangeNotetypeInfo", request)
                        var mapping = response["input"] as? [String: Any] ?? [:]
                        mapping["noteIds"] = noteIDs
                        response["input"] = mapping
                        let encoded = try await model.engine.call("_encode/" + method, response)
                        replyHandler(encoded["data"] as? String ?? "", nil)
                        return
                    }
                    if method == "change_notetype" {
                        let request = try await model.engine.call("_decode/" + method, ["data": input])
                        guard !noteIDs.isEmpty, Set(request["noteIds"] as? [String] ?? []) == Set(noteIDs) else { throw EngineError(message: AppText.localized("変更対象のノートが一致しません。")) }
                        try await model.engine.backup()
                        let response = try await model.engine.call("NotetypesService.ChangeNotetype", request)
                        let encoded = try await model.engine.call("_encode/" + method, response)
                        replyHandler(encoded["data"] as? String ?? "", nil)
                        close()
                        return
                    }
                    if method == "search_in_browser" {
                        let search = try await model.engine.call("_decode/" + method, ["data": input])
                        let built = try await model.engine.call("SearchService.BuildSearchString", search)
                        model.browserSearch = built["val"] as? String ?? ""
                        close()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.model.showingBrowser = true }
                        replyHandler("", nil)
                        return
                    }
                    if method == "open_link" {
                        let request = try await model.engine.call("_decode/" + method, ["data": input])
                        if let value = request["val"] as? String, let link = URL(string: value), ["http", "https"].contains(link.scheme ?? "") { _ = await UIApplication.shared.open(link) }
                        replyHandler("", nil)
                        return
                    }
                    if ["import_anki_package", "import_csv"].contains(method) {
                        importing(true)
                        defer { importing(false) }
                        replyHandler(try await model.engine.webImport(method, input: input), nil)
                        return
                    }
                    if ["update_deck_configs", "update_image_occlusion_note"].contains(method) { try await model.engine.backup() }
                    let output = try await model.engine.webProtobuf(method, input: input)
                    if method == "add_image_occlusion_note" { await acceptSharedContent() }
                    replyHandler(output, nil)
                    if ["update_deck_configs", "add_image_occlusion_note", "update_image_occlusion_note"].contains(method) { close() }
                } catch { replyHandler(nil, error.localizedDescription) }
            }
        }
        private func dialog(title: String, text: String, confirm: Bool) async -> Bool {
            await withCheckedContinuation { continuation in
                guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
                      var presenter = scene.windows.first(where: \.isKeyWindow)?.rootViewController else { continuation.resume(returning: false); return }
                while let presented = presenter.presentedViewController { presenter = presented }
                let alert = UIAlertController(title: title, message: text, preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in continuation.resume(returning: true) })
                if confirm { alert.addAction(UIAlertAction(title: AppText.localized("キャンセル"), style: .cancel) { _ in continuation.resume(returning: false) }) }
                StudyMotion.present(alert, from: presenter)
            }
        }
        func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
            Task { @MainActor in _ = await dialog(title: "AnkiPad", text: message, confirm: false); completionHandler() }
        }
        func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
            Task { @MainActor in completionHandler(await dialog(title: "AnkiPad", text: message, confirm: true)) }
        }
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = action.request.url else { decisionHandler(.cancel); return }
            if url.host == origin.host && url.port == origin.port { decisionHandler(.allow) }
            else {
                if action.navigationType == .linkActivated && ["https", "http"].contains(url.scheme ?? "") { UIApplication.shared.open(url) }
                decisionHandler(.cancel)
            }
        }
    }
}

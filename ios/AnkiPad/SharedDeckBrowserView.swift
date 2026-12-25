import SwiftUI
import WebKit

struct SharedDeckBrowserView: View {
    @ObservedObject var model: StudyModel
    @Environment(\.dismiss) private var dismiss
    @StateObject private var controls = SharedDeckBrowserState()
    @State private var pending: URL?
    @State private var confirmImport = false
    @State private var error: String?
    /// WebKit cannot clear its history. Home therefore starts a new page view;
    /// the website session lives in the data store and is kept.
    @State private var visit = 0
    private var site: URL {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--uitest-shared-decks") { return URL(string: "http://127.0.0.1:18892")! }
        #endif
        return URL(string: "https://ankiweb.net")!
    }
    private var pendingCollection: Bool { pending?.pathExtension.lowercased() == "colpkg" }
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if controls.loginRequired {
                    HStack {
                        Text(AppText.localized("さらにデッキをダウンロードするにはAnkiWebにログインしてください。")).accessibilityIdentifier("shared-login-required")
                        Spacer()
                        if model.account == nil {
                            Button(AppText.localized("アカウントを作成")) { controls.open(site.appendingPathComponent("account/signup")) }
                                .accessibilityIdentifier("shared-sign-up")
                        }
                        Button(AppText.localized("閉じる")) { controls.loginRequired = false }.accessibilityIdentifier("shared-login-dismiss")
                    }.font(.footnote).padding().background(.bar)
                }
                SharedDeckWebView(site: site, profileID: model.currentProfileID, state: controls,
                                  downloaded: { clearPending(); pending = $0; confirmImport = true }, failed: { error = $0 }).id(visit)
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("--uitest-shared-decks"), UITestIsolation.namespace() != nil {
                    Text("Transport state").font(.caption2).accessibilityIdentifier("shared-browser-state")
                        .accessibilityValue(controls.diagnostics.joined(separator: " | "))
                }
                #endif
                if controls.downloading {
                    VStack {
                        if let fraction = controls.fraction { ProgressView(AppText.localized("ダウンロードしています…"), value: fraction) }
                        else { ProgressView(AppText.localized("ダウンロードしています…")) }
                        Button(AppText.localized("中止")) { controls.cancel() }.accessibilityIdentifier("shared-download-cancel")
                    }.padding()
                } else if controls.failedDownload != nil {
                    HStack {
                        Text(AppText.localized("ダウンロードできませんでした")).accessibilityIdentifier("shared-download-failed")
                        Spacer()
                        Button(AppText.localized("もう一度試す")) { controls.retry() }.accessibilityIdentifier("shared-download-retry")
                        Button(AppText.localized("ブラウザで開く")) {
                            UIApplication.shared.open(SharedDeckPolicy.pageURL(download: controls.failedDownload?.url, site: site))
                            controls.failedDownload = nil
                        }.accessibilityIdentifier("shared-download-browser")
                    }.padding().background(.bar)
                } else if controls.loading {
                    ProgressView(AppText.localized("ページを読み込んでいます…")).padding()
                }
            }
            .studyThemeSurface().navigationTitle(AppText.localized("共有デッキ")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(AppText.localized("閉じる")) { controls.cancel(); clearPending(); dismiss() }.accessibilityIdentifier("shared-decks-close") }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button { controls.webView?.goBack() } label: { Image(systemName: "chevron.left") }.disabled(!controls.canGoBack || controls.downloading)
                        .accessibilityLabel(AppText.localized("戻る")).accessibilityIdentifier("shared-browser-back")
                    Button { controls.failedDownload = nil; controls.canGoBack = false; visit += 1 } label: { Image(systemName: "house") }.disabled(controls.downloading)
                        .accessibilityLabel(AppText.localized("共有デッキの先頭へ")).accessibilityIdentifier("shared-browser-home")
                    if pending != nil { Button(AppText.localized("取り込みを確認")) { confirmImport = true } }
                    Button { controls.webView?.reload() } label: { Image(systemName: "arrow.clockwise") }.disabled(controls.downloading)
                        .accessibilityLabel(AppText.localized("再読み込み")).accessibilityIdentifier("shared-browser-reload")
                }
            }
            .confirmationDialog(pendingCollection ? AppText.localized("コレクションを置き換えますか？") : AppText.localized("ダウンロードしたデッキを取り込みますか？"),
                                isPresented: $confirmImport, titleVisibility: .visible) {
                Button(pendingCollection ? AppText.localized("バックアップして置き換える") : AppText.localized("取り込む"), role: pendingCollection ? .destructive : nil) { importPending() }
                    .accessibilityIdentifier("shared-deck-import")
                Button(AppText.localized("キャンセル"), role: .cancel) { clearPending() }
            } message: {
                Text((pending?.lastPathComponent ?? "") + (pendingCollection ? "\n" + AppText.localized("現在のコレクションを読み込むファイルで置き換えます。現在のデータはバックアップに保存します。") : ""))
            }
            .alert(AppText.localized("共有デッキを開けませんでした"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button(AppText.localized("閉じる"), role: .cancel) { error = nil }
            } message: { Text(error ?? "") }
            .interactiveDismissDisabled(controls.downloading)
            .onDisappear { controls.cancel(); clearPending() }
        }
    }
    private func clearPending() {
        if let pending { try? FileManager.default.removeItem(at: pending.deletingLastPathComponent()) }
        pending = nil
    }
    /// The import itself belongs to the main screen: its options, progress and
    /// result page open after this sheet has closed.
    private func importPending() {
        guard let local = pending else { return }
        guard !model.busy else { error = AppText.localized("処理が終わってからデッキを取り込んでください。"); return }
        pending = nil
        model.downloadedDeck = local
        dismiss()
    }
}
@MainActor final class SharedDeckBrowserState: ObservableObject {
    @Published var canGoBack = false
    @Published var downloading = false
    @Published var fraction: Double?
    @Published var loading = false
    @Published var loginRequired = false
    @Published var failedDownload: URLRequest?
    #if DEBUG
    @Published var diagnostics: [String] = []
    #endif
    weak var webView: WKWebView?
    var loginRedirects = 0
    var cancel: () -> Void = {}
    var retry: () -> Void = {}
    func open(_ url: URL) { webView?.load(URLRequest(url: url)) }
}
struct SharedDeckWebView: UIViewRepresentable {
    @AppStorage("dayTheme") private var dayTheme = "1"
    @AppStorage("nightTheme") private var nightTheme = "3"
    @Environment(\.colorScheme) private var colorScheme
    private var theme: StudyTheme { StudyTheme.resolve(dark: colorScheme == .dark, day: dayTheme, night: nightTheme) }
    let site: URL
    let profileID: String
    let state: SharedDeckBrowserState
    let downloaded: (URL) -> Void
    let failed: (String) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(site: site, state: state, downloaded: downloaded, failed: failed) }
    /// AnkiWeb answers page requests with 429 when an anonymous visitor reaches
    /// its limit. WebKit only reports main navigations natively, so the page's
    /// own requests report their status code, and nothing else, to the app.
    private static let statusReporter = """
    (() => {
      const report = status => { if (status === 429) window.webkit.messageHandlers.sharedDeckStatus.postMessage(status); };
      const originalFetch = window.fetch;
      window.fetch = async function(...input) { const response = await originalFetch.apply(this, input); report(response.status); return response; };
      const originalSend = XMLHttpRequest.prototype.send;
      XMLHttpRequest.prototype.send = function(...input) { this.addEventListener('load', () => report(this.status)); return originalSend.apply(this, input); };
    })();
    """
    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        // Signing in must survive closing this screen, separately for each profile.
        configuration.websiteDataStore = WKWebsiteDataStore(forIdentifier: SharedDeckPolicy.websiteDataID(profileID: profileID))
        configuration.userContentController.add(context.coordinator, name: "sharedDeckStatus")
        configuration.userContentController.addUserScript(WKUserScript(source: Self.statusReporter, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        let view = WKWebView(frame: .zero, configuration: configuration)
        applyTheme(view)
        view.navigationDelegate = context.coordinator
        view.uiDelegate = context.coordinator
        context.coordinator.observeHistory(view)
        state.webView = view
        state.cancel = { [weak coordinator = context.coordinator] in coordinator?.cancel() }
        state.retry = { [weak coordinator = context.coordinator] in coordinator?.retry() }
        view.load(URLRequest(url: site.appendingPathComponent("shared/decks")))
        return view
    }
    private func applyTheme(_ view: WKWebView) {
        view.overrideUserInterfaceStyle = theme.backendIsDark ? .dark : .light
        view.backgroundColor = theme.nativeBackground
        view.scrollView.backgroundColor = theme.nativeBackground
    }
    func updateUIView(_ view: WKWebView, context: Context) { applyTheme(view) }
    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        coordinator.stopObserving()
        if coordinator.state.webView === view { coordinator.state.webView = nil }
        coordinator.cancel(); coordinator.dialogs.cancel(); view.stopLoading()
        view.configuration.userContentController.removeScriptMessageHandler(forName: "sharedDeckStatus")
    }
    @MainActor final class Coordinator: NSObject, WKNavigationDelegate, WKDownloadDelegate, WKUIDelegate, WKScriptMessageHandler {
        let site: URL
        let state: SharedDeckBrowserState
        let downloaded: (URL) -> Void
        let failed: (String) -> Void
        let dialogs = CardScriptDialogs()
        private var active: WKDownload?
        private var request: URLRequest?
        private var progress: NSKeyValueObservation?
        private func record(_ event: String) {
            #if DEBUG
            guard ProcessInfo.processInfo.arguments.contains("--uitest-shared-decks"), UITestIsolation.namespace() != nil else { return }
            state.diagnostics.append(event)
            if state.diagnostics.count > 16 { state.diagnostics.removeFirst() }
            #endif
        }
        private var historyObservation: NSKeyValueObservation?
        func observeHistory(_ view: WKWebView) {
            historyObservation = view.observe(\.canGoBack, options: [.initial, .new]) { [weak state = self.state] observed, _ in
                DispatchQueue.main.async {
                    guard let state, state.webView === observed else { return }
                    state.canGoBack = observed.canGoBack
                }
            }
        }
        func stopObserving() {
            historyObservation?.invalidate()
            historyObservation = nil
        }
        private var destination: URL?
        // WebKit reports a frame-policy interruption when navigation becomes a
        // download. Keep this scoped to a policy we actually selected; genuine
        // navigation and WKDownload failures must still reach the user.
        private var downloadNavigationURL: URL?
        private func expectedDownloadInterruption(_ error: Error) -> Bool {
            let error = error as NSError
            guard error.domain == "WebKitErrorDomain", error.code == 102,
                  let expected = downloadNavigationURL else { return false }
            let failing = (error.userInfo[NSURLErrorFailingURLErrorKey] as? URL)
                ?? (error.userInfo[NSURLErrorFailingURLStringErrorKey] as? String).flatMap(URL.init(string:))
            return failing == nil || failing == expected
        }
        init(site: URL, state: SharedDeckBrowserState, downloaded: @escaping (URL) -> Void, failed: @escaping (String) -> Void) { self.site = site; self.state = state; self.downloaded = downloaded; self.failed = failed }
        func cancel() {
            let download = active
            active = nil; progress = nil; state.downloading = false; state.fraction = nil; state.loading = false
            if let destination { try? FileManager.default.removeItem(at: destination.deletingLastPathComponent()) }
            destination = nil
            download?.cancel { _ in }
        }
        private func attach(_ download: WKDownload) {
            guard active == nil else { download.cancel { _ in }; return }
            record("download attached")
            active = download; state.downloading = true; state.loading = false; download.delegate = self
            request = download.originalRequest; state.failedDownload = nil; state.fraction = nil
            progress = download.progress.observe(\.fractionCompleted) { [weak self, weak download] progress, _ in
                let value = progress.isIndeterminate ? nil : progress.fractionCompleted
                DispatchQueue.main.async {
                    guard let self, let download, self.active === download else { return }
                    self.state.fraction = value
                }
            }
        }
        /// Offers a retry and the deck's public page, as the upstream download screen does.
        private func downloadFailed() {
            let failedRequest = request
            cancel()
            state.failedDownload = failedRequest
        }
        func retry() {
            guard active == nil, let request = state.failedDownload, let view = state.webView else { return }
            state.failedDownload = nil
            view.startDownload(using: request) { [weak self] download in self?.attach(download) }
        }
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == "sharedDeckStatus", message.frameInfo.isMainFrame, trusted(message.frameInfo.request.url),
                  let status = message.body as? Int else { return }
            Task { await self.checkLimit(status) }
        }
        private func trusted(_ url: URL?) -> Bool {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--uitest-shared-decks"), url?.host == "127.0.0.1", url?.port == 18892 { return true }
            #endif
            return SharedDeckPolicy.allows(url)
        }
        private func signedIn() async -> Bool {
            let cookies = await state.webView?.configuration.websiteDataStore.httpCookieStore.allCookies() ?? []
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--uitest-shared-decks") { return cookies.contains { $0.name == "has_auth" && $0.value == "1" && $0.domain == "127.0.0.1" } }
            #endif
            return SharedDeckPolicy.signedIn(cookies: cookies.map { ($0.name, $0.value, $0.domain) })
        }
        /// Returns true when the visitor was sent to the sign-in page.
        @discardableResult private func checkLimit(_ status: Int) async -> Bool {
            guard status == SharedDeckPolicy.tooManyRequests else { return false }
            guard SharedDeckPolicy.loginRequired(status: status, signedIn: await signedIn()) else { return false }
            record("login required")
            state.loginRequired = true
            // A page which keeps answering 429 must not redirect forever.
            if state.loginRedirects < SharedDeckPolicy.maximumLoginRedirects {
                state.loginRedirects += 1
                state.open(site.appendingPathComponent("account/login"))
            }
            return true
        }
        func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { attach(download) }
        func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) { attach(download) }
        func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
            record("destination " + suggestedFilename)
            guard active === download else { completionHandler(nil); return }
            let name = (suggestedFilename as NSString).lastPathComponent
            if let status = (response as? HTTPURLResponse)?.statusCode, status >= 400 {
                completionHandler(nil)
                let failedRequest = request
                cancel()
                Task { if !(await self.checkLimit(status)) { self.state.failedDownload = failedRequest } }
                return
            }
            guard SharedDeckPolicy.importable(name) else { completionHandler(nil); cancel(); failed(AppText.localized("共有デッキ（.apkgまたは.colpkg）を選んでください。")); return }
            do {
                let folder = FileManager.default.temporaryDirectory.appendingPathComponent("shared-deck-" + UUID().uuidString, isDirectory: true)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let local = folder.appendingPathComponent(name)
                destination = local
                completionHandler(local)
            } catch { completionHandler(nil); cancel(); failed(error.localizedDescription) }
        }
        func downloadDidFinish(_ download: WKDownload) {
            guard active === download, let local = destination else { return }
            record("download finished")
            active = nil; progress = nil; destination = nil; state.downloading = false; state.fraction = nil; state.loading = false
            state.loginRequired = false
            downloaded(local)
        }
        func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
            guard active === download else { return }
            record("download failed: " + error.localizedDescription)
            downloadFailed()
        }
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let target = action.request.url else { decisionHandler(.cancel); return }
            let scheme = target.scheme?.lowercased() ?? ""
            var allowed = trusted(target)
            if scheme == "blob", action.shouldPerformDownload, action.sourceFrame.isMainFrame { allowed = trusted(action.sourceFrame.request.url) }
            record("action " + target.path + " download=" + String(action.shouldPerformDownload))
            if allowed {
                if action.shouldPerformDownload { downloadNavigationURL = target }
                decisionHandler(action.shouldPerformDownload ? .download : .allow)
            }
            else { if action.navigationType == .linkActivated && ["http", "https"].contains(scheme) { UIApplication.shared.open(target) }; decisionHandler(.cancel) }
        }
        func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
            if response.isForMainFrame, (response.response as? HTTPURLResponse)?.statusCode == SharedDeckPolicy.tooManyRequests {
                Task { decisionHandler(await self.checkLimit(SharedDeckPolicy.tooManyRequests) ? .cancel : .allow) }
                return
            }
            let disposition = (response.response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition")?
                .split(separator: ";", maxSplits: 1).first?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let shouldDownload = disposition == "attachment" || !response.canShowMIMEType
            record("response " + (response.response.url?.path ?? "") + " show=" + String(response.canShowMIMEType) + " disposition=" + (disposition ?? "none"))
            if shouldDownload { downloadNavigationURL = response.response.url }
            decisionHandler(shouldDownload ? .download : .allow)
        }
        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            if webView.url != downloadNavigationURL { downloadNavigationURL = nil }
            state.loading = true
        }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            state.loading = false
            if state.webView === webView { state.canGoBack = webView.canGoBack }
        }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            state.loading = false
            record("navigation error " + (error as NSError).domain + ":" + String((error as NSError).code))
            if !expectedDownloadInterruption(error), !((error as NSError).domain == NSURLErrorDomain && (error as NSError).code == NSURLErrorCancelled) { failed(error.localizedDescription) }
        }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            state.loading = false
            record("navigation error " + (error as NSError).domain + ":" + String((error as NSError).code))
            if !expectedDownloadInterruption(error), !((error as NSError).domain == NSURLErrorDomain && (error as NSError).code == NSURLErrorCancelled) { failed(error.localizedDescription) }
        }
        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? { if action.targetFrame == nil { webView.load(action.request) }; return nil }
        func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) { dialogs.webView(webView, runJavaScriptAlertPanelWithMessage: message, initiatedByFrame: frame, completionHandler: completionHandler) }
        func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) { dialogs.webView(webView, runJavaScriptConfirmPanelWithMessage: message, initiatedByFrame: frame, completionHandler: completionHandler) }
        func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (String?) -> Void) { dialogs.webView(webView, runJavaScriptTextInputPanelWithPrompt: prompt, defaultText: defaultText, initiatedByFrame: frame, completionHandler: completionHandler) }
    }
}

import SwiftUI
import UIKit
import UniformTypeIdentifiers

enum SyncServerStatus: String {
    case noChanges = "NO_CHANGES"
    case normalSync = "NORMAL_SYNC"
    case fullSync = "FULL_SYNC"
    case unknown
    var title: String {
        switch self {
        case .noChanges: AppText.localized("サーバーと一致しています")
        case .normalSync: AppText.localized("通常の同期が必要です")
        case .fullSync: AppText.localized("一方向同期の確認が必要です")
        case .unknown: AppText.localized("同期状態を確認できませんでした")
        }
    }
}

extension StudyModel {
    private static let lastCustomEndpointKey = "lastCustomSyncEndpoint"
    func lastCustomSyncEndpoint() -> String {
        UserDefaults.standard.string(forKey: profilePreferenceKey(Self.lastCustomEndpointKey)) ?? ""
    }
    func rememberCustomSyncEndpoint(_ endpoint: String?) {
        let trimmed = endpoint?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmed.isEmpty else { return }
        UserDefaults.standard.set(trimmed, forKey: profilePreferenceKey(Self.lastCustomEndpointKey))
    }
    func checkSyncServerStatus() async throws -> SyncServerStatus {
        guard let account else { return .unknown }
        let pem = (account.endpoint?.isEmpty == false) ? CustomSyncCertificateStore.pem() : nil
        try await engine.applyCustomSyncCertificate(pem)
        let response = try await engine.longCall("SyncService.SyncStatus", account.request)
        if let newEndpoint = response["newEndpoint"] as? String, !newEndpoint.isEmpty, newEndpoint != account.endpoint {
            var updated = account
            updated.endpoint = newEndpoint
            try? AccountStore.save(updated, profileID: currentProfileID)
            self.account = updated
            rememberCustomSyncEndpoint(newEndpoint)
        }
        return SyncServerStatus(rawValue: response["required"] as? String ?? "") ?? .unknown
    }
}

struct AccountView: View {
    @ObservedObject var model: StudyModel
    @Environment(\.dismiss) private var dismiss
    @State private var username = ""
    @State private var password = ""
    @State private var customServer = false
    @State private var endpoint = ""
    @State private var importingCertificate = false
    @State private var certificateSummary = CustomSyncCertificateStore.summary()
    @State private var certificateError: String?
    @State private var serverStatus: SyncServerStatus?
    @State private var serverStatusError: String?
    @State private var checkingServerStatus = false
    @State private var loadedEndpoint = false
    private var valid: Bool {
        !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !password.isEmpty &&
        (!customServer || (["https", "http"].contains(URL(string: endpoint)?.scheme ?? "") && URL(string: endpoint)?.host != nil))
    }
    private func hasCustomEndpoint(_ account: SyncCredentials) -> Bool {
        !(account.endpoint?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
    }
    @ViewBuilder private var certificateControls: some View {
        if let certificateSummary {
            LabeledContent(AppText.localized("登録した証明書"), value: certificateSummary)
                .accessibilityIdentifier("custom-server-certificate-summary")
            Button(AppText.localized("証明書を削除"), role: .destructive) {
                CustomSyncCertificateStore.clear()
                self.certificateSummary = nil
            }.accessibilityIdentifier("custom-server-certificate-remove")
        }
        Button(AppText.localized("自己署名・独自CA証明書を選択"), systemImage: "lock.doc") {
            importingCertificate = true
        }.accessibilityIdentifier("custom-server-certificate")
        if let certificateError {
            Text(certificateError).font(.caption).foregroundStyle(.red)
                .accessibilityIdentifier("custom-server-certificate-error")
        }
    }
    var body: some View {
        NavigationStack {
            Form {
                if let account = model.account {
                    Section(AppText.localized("AnkiWebアカウント")) {
                        Text(account.username)
                        LabeledContent(AppText.localized("接続先サーバー"), value: account.endpoint?.isEmpty == false ? account.endpoint! : "AnkiWeb")
                            .accessibilityIdentifier("account-sync-endpoint")
                        Text(AppText.localized("接続先サーバーを変更する場合は、一度ログアウトして再度ログインしてください。"))
                            .font(.caption).foregroundStyle(.secondary)
                        if let date = model.lastSync { LabeledContent(AppText.localized("最終同期"), value: date.formatted()) }
                        if let serverStatus {
                            LabeledContent(AppText.localized("サーバーの同期状態"), value: serverStatus.title)
                                .accessibilityIdentifier("account-sync-server-status")
                        }
                        if let serverStatusError {
                            Text(serverStatusError).font(.caption).foregroundStyle(.secondary)
                                .accessibilityIdentifier("account-sync-server-status-error")
                        }
                        Button {
                            checkingServerStatus = true
                            serverStatusError = nil
                            Task {
                                defer { checkingServerStatus = false }
                                do { serverStatus = try await model.checkSyncServerStatus() }
                                catch { serverStatusError = error.localizedDescription }
                            }
                        } label: {
                            HStack {
                                Text(AppText.localized("サーバーの状態を確認"))
                                if checkingServerStatus { Spacer(); ProgressView() }
                            }
                        }
                        .disabled(model.busy || checkingServerStatus)
                        .accessibilityIdentifier("account-check-server-status")
                        Button(AppText.localized("今すぐ同期")) { dismiss(); model.synchronize() }.disabled(model.busy)
                        Button(AppText.localized("ログアウト"), role: .destructive) {
                            model.rememberCustomSyncEndpoint(account.endpoint)
                            endpoint = account.endpoint ?? model.lastCustomSyncEndpoint()
                            serverStatus = nil
                            serverStatusError = nil
                            model.logout()
                        }.accessibilityIdentifier("logout").disabled(model.busy)
                    }
                    if hasCustomEndpoint(account) {
                        Section(AppText.localized("独自同期サーバーの証明書")) {
                            certificateControls
                        }
                    }
                } else {
                    Section(AppText.localized("AnkiWebにログイン")) {
                        TextField(AppText.localized("メールアドレス"), text: $username)
                            .textContentType(.username).keyboardType(.emailAddress).textInputAutocapitalization(.never)
                            .autocorrectionDisabled().accessibilityIdentifier("login-username")
                        SecureField(AppText.localized("パスワード"), text: $password)
                            .textContentType(.password).accessibilityIdentifier("login-password")
                        Button(AppText.localized("ログインして同期")) {
                            let submittedPassword = password
                            password = ""
                            let targetEndpoint = customServer ? endpoint : nil
                            if let targetEndpoint { model.rememberCustomSyncEndpoint(targetEndpoint) }
                            model.login(username: username.trimmingCharacters(in: .whitespacesAndNewlines),
                                password: submittedPassword, endpoint: targetEndpoint)
                        }.disabled(!valid || model.busy).accessibilityIdentifier("login-submit")
                        if model.isSyncing { ProgressView(model.syncStatus) }
                        Link(AppText.localized("AnkiWebのアカウントを作成"), destination: URL(string: "https://ankiweb.net/account/register")!)
                        Link(AppText.localized("パスワードを再設定"), destination: URL(string: "https://ankiweb.net/account/resetpw")!)
                    }
                    Section {
                        Toggle(AppText.localized("独自の同期サーバーを使う"), isOn: Binding(get: { customServer }, set: { value in
                            traceAccountInput("server.binding", proposed: value)
                            customServer = value
                        })).accessibilityIdentifier("custom-server-toggle")
                        if customServer {
                            TextField("https://server.example/", text: $endpoint)
                                .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled().accessibilityIdentifier("custom-server-endpoint")
                            certificateControls
                        }
                    }
                    Section {
                        Text(AppText.localized("AnkiDroidと同じAnkiWebアカウントを使えます。パスワードは保存せず、ログイン後の認証情報をiPadのキーチェーンに保存します。"))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            .accessibilityIdentifier("account-form")
            .scrollDismissesKeyboard(.interactively)
            .disabled(model.busy)
            .studyThemeSurface().navigationTitle("AnkiWeb")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(model.busy ? AppText.localized("中止") : AppText.localized("閉じる")) { password = ""; if model.busy { model.cancelSync() } else { dismiss() } } } }
            .interactiveDismissDisabled(model.busy)
            .onAppear {
                if !loadedEndpoint {
                    loadedEndpoint = true
                    if endpoint.isEmpty { endpoint = model.lastCustomSyncEndpoint() }
                    if let currentEndpoint = model.account?.endpoint, !currentEndpoint.isEmpty {
                        model.rememberCustomSyncEndpoint(currentEndpoint)
                    }
                }
            }
            .onChange(of: customServer) { _, _ in traceAccountInput("server.changed") }
            .onChange(of: model.busy) { _, _ in traceAccountInput("busy.changed") }
            .overlay(alignment: .bottom) {
                #if DEBUG
                if UITestIsolation.namespace() != nil, ProcessInfo.processInfo.arguments.contains("--uitest-presentation-trace") {
                    AccountInputDiagnosticsView(readValue: { accountNativeInputState })
                        .fixedSize().allowsHitTesting(false)
                }
                #endif
            }
            .alert(AppText.localized("ログインできませんでした"), isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
                Button(AppText.localized("閉じる"), role: .cancel) { model.error = nil }
            } message: { Text(model.error ?? "") }
            .fileImporter(isPresented: $importingCertificate, allowedContentTypes: [.x509Certificate, .data]) { result in
                switch result {
                case .failure(let error):
                    certificateError = error.localizedDescription
                case .success(let url):
                    let accessed = url.startAccessingSecurityScopedResource()
                    defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                    do {
                        let data = try Data(contentsOf: url)
                        _ = try CustomSyncCertificateStore.save(data)
                        certificateSummary = CustomSyncCertificateStore.summary()
                        certificateError = nil
                    } catch {
                        certificateError = error.localizedDescription
                    }
                }
            }
        }
    }
    private var accountNativeInputState: String {
        #if DEBUG
        func responder(in view: UIView) -> UIView? {
            if view.isFirstResponder { return view }
            for child in view.subviews { if let found = responder(in: child) { return found } }
            return nil
        }
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        let native = windows.filter(\.isKeyWindow).compactMap { responder(in: $0) }.first
        let field = native as? UITextField
        return "server=\(customServer);busy=\(model.busy);responder=\(native.map { String(describing: type(of: $0)) } ?? "none");secure=\(field?.isSecureTextEntry == true)"
        #else
        return ""
        #endif
    }
    private func traceAccountInput(_ phase: String, proposed: Bool? = nil) {
        #if DEBUG
        guard UITestIsolation.namespace() != nil,
              ProcessInfo.processInfo.arguments.contains("--uitest-presentation-trace") else { return }
        NSLog("ui.publication.trace account=%@ proposed=%@ state=%@", phase, String(describing: proposed), accountNativeInputState)
        #endif
    }
}

#if DEBUG
/// Evaluate native responder state only when accessibility reads it. A
/// diagnostic must not schedule periodic SwiftUI updates during an input tap.
private struct AccountInputDiagnosticsView: UIViewRepresentable {
    let readValue: () -> String
    func makeUIView(context: Context) -> AccountInputDiagnosticsLabel {
        let label = AccountInputDiagnosticsLabel()
        label.text = "Native account input state"
        label.font = .preferredFont(forTextStyle: .caption2)
        label.textAlignment = .center
        label.isUserInteractionEnabled = false
        label.isAccessibilityElement = true
        label.accessibilityTraits = .staticText
        label.accessibilityIdentifier = "account-native-input-state"
        label.readValue = readValue
        return label
    }
    func updateUIView(_ label: AccountInputDiagnosticsLabel, context: Context) {
        label.readValue = readValue
    }
    static func dismantleUIView(_ label: AccountInputDiagnosticsLabel, coordinator: ()) {
        label.readValue = nil
    }
}

private final class AccountInputDiagnosticsLabel: UILabel {
    var readValue: (() -> String)?
    override var accessibilityValue: String? {
        get { readValue?() }
        set { /* Read-only synthetic diagnostic. */ }
    }
}
#endif

import Foundation
#if canImport(SwiftUI) && canImport(UIKit)
import SwiftUI
import UniformTypeIdentifiers
#endif
#if canImport(Security)
import Security
#endif

enum ReviewerFrameStyle: String, CaseIterable, Identifiable {
    case card, box
    var id: String { rawValue }
    var title: String {
        switch self {
        case .card: AppText.localized("カード枠")
        case .box: AppText.localized("ボックス（枠・余白なし）")
        }
    }
    /// Migrate legacy `"none"` (borderless) to `.box`; default fresh installs to upstream `.card`.
    static func resolve(_ rawValue: String?) -> Self {
        switch rawValue {
        case "box", "none": .box
        case "card": .card
        default: .card
        }
    }
}

enum ReviewerToolbarPosition: String, CaseIterable, Identifiable {
    case top, bottom, none
    var id: String { rawValue }
    var title: String {
        switch self {
        case .top: AppText.localized("上部")
        case .bottom: AppText.localized("下部")
        case .none: AppText.localized("非表示")
        }
    }
}

#if canImport(SwiftUI) && canImport(UIKit)
struct AppLanguageSearchView: View {
    @Binding var selection: AppLanguageChoice
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    private var filtered: [AppLanguageChoice] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return AppLanguageChoice.allCases }
        return AppLanguageChoice.allCases.filter {
            $0.title.localizedCaseInsensitiveContains(trimmed) || $0.rawValue.localizedCaseInsensitiveContains(trimmed)
        }
    }
    var body: some View {
        List {
            ForEach(filtered) { choice in
                Button {
                    selection = choice
                    dismiss()
                } label: {
                    HStack {
                        Text(choice.title).foregroundStyle(.primary)
                        Spacer()
                        if choice == selection { Image(systemName: "checkmark") }
                    }.frame(maxWidth: .infinity).contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("language-choice-" + choice.rawValue)
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: AppText.localized("言語を検索"))
        .studyThemeSurface()
        .navigationTitle(AppText.localized("アプリの言語"))
    }
}

struct AppHelpView: View {
    var body: some View {
        List {
            Section(AppText.localized("基本的な使い方")) {
                Text(AppText.localized("デッキをタップして学習を開始し、問題を確認したら「解答を表示」をタップして評価ボタン（もう一度・難しい・普通・簡単）を選びます。"))
                Text(AppText.localized("右上の「＋」から新しいノートを追加できます。画像穴埋めやフィルターデッキは隣の「…」メニューから作成できます。"))
            }
            Section(AppText.localized("検索とブラウザー")) {
                Text(AppText.localized("カードブラウザーでは deck:、tag:、note:、flag:、is:due、is:new、is:review、prop:ivl>=10 などの検索式を使えます。"))
            }
            Section(AppText.localized("同期とバックアップ")) {
                Text(AppText.localized("AnkiWebアカウントまたは独自の同期サーバーでコレクションとメディアを同期できます。変更前にはローカルバックアップが自動作成されます。"))
            }
            Section(AppText.localized("オンラインマニュアルとFAQ")) {
                Link(AppText.localized("AnkiDroid マニュアル"), destination: URL(string: AppText.language == "ja" ? "https://docs.ankidroid.org/manual-ja.html" : "https://docs.ankidroid.org/manual.html")!)
                    .accessibilityIdentifier("help-ankidroid-manual")
                Link(AppText.localized("Anki マニュアル"), destination: URL(string: "https://docs.ankiweb.net/")!)
                    .accessibilityIdentifier("help-anki-manual")
                Link(AppText.localized("よくある質問（FAQ）"), destination: URL(string: "https://github.com/ankidroid/Anki-Android/wiki/FAQ")!)
                    .accessibilityIdentifier("help-anki-faq")
            }
            Section(AppText.localized("コミュニティと報告")) {
                Link(AppText.localized("フォーラム"), destination: URL(string: "https://forums.ankiweb.net/")!)
                    .accessibilityIdentifier("help-forum")
                Link("Reddit", destination: URL(string: "https://www.reddit.com/r/Anki/")!).accessibilityIdentifier("help-reddit")
                Link(AppText.localized("メーリングリスト"), destination: URL(string: "https://groups.google.com/group/anki-android")!).accessibilityIdentifier("help-mailing-list")
                Link("Discord", destination: URL(string: "https://discord.gg/qjzcRTx")!).accessibilityIdentifier("help-discord")
                Link("Facebook", destination: URL(string: "https://www.facebook.com/AnkiDroid/")!).accessibilityIdentifier("help-facebook")
                Link("X", destination: URL(string: "https://twitter.com/ankidroid")!).accessibilityIdentifier("help-x")
                // AnkiPad problems must not be sent to AnkiDroid's tracker.
                NavigationLink(AppText.localized("このアプリの不具合を報告（ソースの公開先）")) { OpenSourceLicensesView() }
                    .accessibilityIdentifier("help-issue-report")
            }
            Section(AppText.localized("プライバシーと規約")) {
                Link(AppText.localized("プライバシーポリシー"), destination: URL(string: "https://github.com/ankidroid/Anki-Android/wiki/Privacy-Policy")!)
                    .accessibilityIdentifier("help-privacy-policy")
                Link(AppText.localized("AnkiWeb プライバシーポリシー"), destination: URL(string: "https://ankiweb.net/account/privacy")!)
                    .accessibilityIdentifier("help-ankiweb-privacy")
                Link(AppText.localized("AnkiWeb 利用規約"), destination: URL(string: "https://ankiweb.net/account/terms")!)
                    .accessibilityIdentifier("help-ankiweb-terms")
            }
        }
        .studyThemeSurface()
        .navigationTitle(AppText.localized("ヘルプと使い方"))
    }
}

struct AppSupportView: View {
    var body: some View {
        List {
            Section(AppText.localized("AnkiDroid プロジェクト")) {
                Text(AppText.localized("このアプリはオープンソースの AnkiDroid（GPL-3.0-or-later）および Anki バックエンドを基に構築されています。"))
                Link(AppText.localized("AnkiDroid 公式サイト"), destination: URL(string: "https://ankidroid.org/")!)
                    .accessibilityIdentifier("support-ankidroid-site")
                Link(AppText.localized("OpenCollective で AnkiDroid を寄付支援"), destination: URL(string: "https://opencollective.com/ankidroid")!)
                    .accessibilityIdentifier("support-ankidroid-donate")
            }
            Section(AppText.localized("AnkiDroidの開発に参加")) {
                Link(AppText.localized("翻訳に協力"), destination: URL(string: "https://crowdin.net/project/ankidroid")!)
                    .accessibilityIdentifier("support-ankidroid-translate")
                Link(AppText.localized("開発に参加"), destination: URL(string: "https://github.com/ankidroid/Anki-Android")!)
                    .accessibilityIdentifier("support-ankidroid-development")
                Link(AppText.localized("その他の貢献方法"), destination: URL(string: "https://github.com/ankidroid/Anki-Android/wiki/Contributing")!)
                    .accessibilityIdentifier("support-ankidroid-contributing")
                Link(AppText.localized("AnkiDroidの貢献者"), destination: URL(string: "https://github.com/ankidroid/Anki-Android#credits")!)
                    .accessibilityIdentifier("support-ankidroid-contributors")
            }
            Section(AppText.localized("ご意見・ご要望")) {
                NavigationLink(AppText.localized("このアプリの不具合を報告（ソースの公開先）")) { OpenSourceLicensesView() }
                    .accessibilityIdentifier("support-feedback")
            }
        }
        .studyThemeSurface()
        .navigationTitle(AppText.localized("AnkiDroidを支援"))
    }
}

struct AppAboutView: View {
    @State private var copiedDebugInfo = false
    private let backendVersion = "26.09.3"
    private let fsrsVersion = "6.6.2"
    private var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.2.0"
    }
    private var build: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
    }
    private var commit: String {
        Bundle.main.infoDictionary?["AnkiPadSourceCommit"] as? String ?? "development"
    }
    /// Only a distributed build carries its date.
    private var buildDate: String? {
        (Bundle.main.infoDictionary?["AnkiPadBuildDate"] as? String).flatMap { $0.isEmpty ? nil : $0 }
    }
    private var osVersion: String {
        UIDevice.current.systemName + " " + UIDevice.current.systemVersion
    }
    private var debugInfoText: String {
        [
            "AnkiPad: \(version) (\(build))",
            "Source commit: \(commit)",
            "Built: \(buildDate ?? "-")",
            "Baseline: AnkiDroid v2.26.0alpha7",
            "Anki backend: \(backendVersion)",
            "FSRS: \(fsrsVersion)",
            "OS: \(osVersion)",
            "Language: \(AppText.language)"
        ].joined(separator: "\n")
    }
    var body: some View {
        List {
            Section(AppText.localized("バージョン情報")) {
                LabeledContent(AppText.localized("バージョン"), value: "\(version) (\(build))")
                    .accessibilityIdentifier("about-version")
                if let buildDate {
                    LabeledContent(AppText.localized("ビルド日"), value: buildDate).accessibilityIdentifier("about-build-date")
                }
                LabeledContent(AppText.localized("ソースコミット"), value: commit)
                    .accessibilityIdentifier("about-commit")
                LabeledContent(AppText.localized("対応ベースライン"), value: "AnkiDroid v2.26.0alpha7")
                    .accessibilityIdentifier("about-baseline")
                LabeledContent(AppText.localized("Ankiバックエンド"), value: backendVersion)
                    .accessibilityIdentifier("about-backend-version")
                LabeledContent(AppText.localized("FSRS"), value: fsrsVersion)
                    .accessibilityIdentifier("about-fsrs-version")
                LabeledContent(AppText.localized("OSバージョン"), value: osVersion)
                    .accessibilityIdentifier("about-os-version")
                Button {
                    UIPasteboard.general.string = debugInfoText
                    copiedDebugInfo = true
                } label: {
                    Label(copiedDebugInfo ? AppText.localized("デバッグ情報をコピーしました") : AppText.localized("デバッグ情報をコピー"), systemImage: copiedDebugInfo ? "checkmark" : "doc.on.doc")
                }
                .accessibilityIdentifier("about-copy-debug-info")
            }
            Section {
                NavigationLink(AppText.localized("ヘルプと使い方")) { AppHelpView() }
                    .accessibilityIdentifier("about-help")
                NavigationLink(AppText.localized("AnkiDroidを支援")) { AppSupportView() }
                    .accessibilityIdentifier("about-support")
                Link(AppText.localized("AnkiDroidの変更履歴"), destination: URL(string: "https://docs.ankidroid.org/changelog.html")!)
                    .accessibilityIdentifier("about-ankidroid-changelog")
                NavigationLink(AppText.localized("ライセンスとソース")) { OpenSourceLicensesView() }
                    .accessibilityIdentifier("about-licenses")
            }
        }
        .studyThemeSurface()
        .navigationTitle(AppText.localized("このアプリについて"))
    }
}
#endif

/// The keys of the profile in use, for code which has no model at hand.
enum ProfileScope {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var selected = "default"
    static var profileID: String {
        get { lock.withLock { selected } }
        set { lock.withLock { selected = newValue } }
    }
    static func key(_ key: String, profileID: String? = nil) -> String {
        let id = profileID ?? self.profileID
        return id == "default" ? key : "profile." + id + "." + key
    }
    /// What one profile allows or trusts is not for the others, as upstream.
    static let formerlyShared = ["allowCardExternalLaunch", "allowTemplateAudioRecording", "enableAnkiDroidAPI", "customSyncCertificateDER"]
    /// Earlier versions kept these for all profiles. The existing profiles continue with that value, new ones start without it.
    static func separate(profileIDs: [String], defaults: UserDefaults = .standard) {
        let done = "profileSettingsSeparated"
        guard !defaults.bool(forKey: done) else { return }
        for name in formerlyShared {
            guard let value = defaults.object(forKey: name) else { continue }
            for id in profileIDs where defaults.object(forKey: key(name, profileID: id)) == nil { defaults.set(value, forKey: key(name, profileID: id)) }
        }
        defaults.set(true, forKey: done)
    }
}

enum ExternalAPIPreferences {
    private static var key: String { ProfileScope.key("enableAnkiDroidAPI") }
    static func isEnabled(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: key) as? Bool ?? true
    }
    static func setEnabled(_ enabled: Bool, defaults: UserDefaults = .standard) {
        defaults.set(enabled, forKey: key)
    }
}

enum CustomSyncCertificateStore {
    private static var key: String { ProfileScope.key("customSyncCertificateDER") }
    private static func isValidDER(_ data: Data) -> Bool {
        #if canImport(Security)
        return SecCertificateCreateWithData(nil, data as CFData) != nil
        #else
        return data.count >= 4 && data[data.startIndex] == 0x30
        #endif
    }
    static func summary(_ defaults: UserDefaults = .standard) -> String? {
        guard let data = defaults.data(forKey: key) else { return nil }
        #if canImport(Security)
        guard let cert = SecCertificateCreateWithData(nil, data as CFData) else { return nil }
        let subject = (SecCertificateCopySubjectSummary(cert) as String?) ?? "Certificate"
        return subject + " (\(data.count) bytes)"
        #else
        guard isValidDER(data) else { return nil }
        return "Certificate (\(data.count) bytes)"
        #endif
    }
    static func pem(_ defaults: UserDefaults = .standard) -> String? {
        guard let data = defaults.data(forKey: key), isValidDER(data) else { return nil }
        return "-----BEGIN CERTIFICATE-----\n"
            + data.base64EncodedString(options: [.lineLength64Characters, .endLineWithLineFeed])
            + "\n-----END CERTIFICATE-----\n"
    }
    static func save(_ rawData: Data, defaults: UserDefaults = .standard) throws -> String {
        let der: Data
        let beginMarker = "-----BEGIN CERTIFICATE-----"
        let endMarker = "-----END CERTIFICATE-----"
        if let text = String(data: rawData, encoding: .utf8),
           text.contains(beginMarker) || text.contains(endMarker) {
            guard let begin = text.range(of: beginMarker),
                  let end = text.range(of: endMarker, range: begin.upperBound..<text.endIndex),
                  text.range(of: beginMarker, range: begin.upperBound..<text.endIndex) == nil,
                  text.range(of: endMarker, range: end.upperBound..<text.endIndex) == nil else {
                throw EngineError(message: AppText.localized("証明書ファイルを読み込めませんでした。"))
            }
            let body = text[begin.upperBound..<end.lowerBound]
                .components(separatedBy: .whitespacesAndNewlines).joined()
            guard !body.isEmpty, let decoded = Data(base64Encoded: body) else {
                throw EngineError(message: AppText.localized("証明書ファイルを読み込めませんでした。"))
            }
            der = decoded
        } else {
            der = rawData
        }
        #if canImport(Security)
        guard let cert = SecCertificateCreateWithData(nil, der as CFData) else {
            throw EngineError(message: AppText.localized("有効なX.509証明書ではありません。"))
        }
        defaults.set(der, forKey: key)
        return (SecCertificateCopySubjectSummary(cert) as String?) ?? "Certificate"
        #else
        guard isValidDER(der) else {
            throw EngineError(message: AppText.localized("有効なX.509証明書ではありません。"))
        }
        defaults.set(der, forKey: key)
        return "Certificate"
        #endif
    }
    static func clear(_ defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: key)
    }
}

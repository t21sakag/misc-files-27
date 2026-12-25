import Foundation

struct SyncDecision {
    let required: String
    let endpoint: String?
    let message: String
    let serverUSN: Int
    let localCardCount: Int
    let localDeckCount: Int
    init(response: [String: Any], localCardCount: Int, localDeckCount: Int) {
        required = response["required"] as? String ?? "NO_CHANGES"
        endpoint = response["newEndpoint"] as? String
        message = response["serverMessage"] as? String ?? ""
        serverUSN = response["serverMediaUsn"] as? Int ?? 0
        self.localCardCount = localCardCount
        self.localDeckCount = localDeckCount
    }
    var needsFull: Bool { ["FULL_SYNC", "FULL_DOWNLOAD", "FULL_UPLOAD"].contains(required) }
    var canUpload: Bool { localCardCount > 0 && ["FULL_SYNC", "FULL_UPLOAD"].contains(required) }
    var canDownload: Bool { ["FULL_SYNC", "FULL_DOWNLOAD"].contains(required) }
    var automaticallyDownload: Bool { needsFull && localCardCount == 0 && canDownload }
    var localSummary: String { AppText.localized("このiPad: デッキ \(localDeckCount)個・カード \(localCardCount)枚") }
}

enum SyncServerStatus: String {
    case noChanges = "NO_CHANGES"
    case normalSync = "NORMAL_SYNC"
    case fullSync = "FULL_SYNC"
    case unknown
    init(response: [String: Any]) {
        let required = SyncDecision(response: response, localCardCount: 0, localDeckCount: 0).required
        self = Self(rawValue: required) ?? .unknown
    }
    var title: String {
        switch self {
        // The engine reuses an answer for up to five minutes.
        case .noChanges: AppText.localized("サーバーと一致しています（5分以内の確認結果）")
        case .normalSync: AppText.localized("通常の同期が必要です")
        case .fullSync: AppText.localized("一方向同期の確認が必要です")
        case .unknown: AppText.localized("同期状態を確認できませんでした")
        }
    }
}

enum SyncServerAddress {
    static func valid(_ address: String) -> Bool {
        let url = URL(string: address.trimmingCharacters(in: .whitespacesAndNewlines))
        return ["https", "http"].contains(url?.scheme?.lowercased() ?? "") && url?.host?.isEmpty == false
    }
    /// The self-hosted server an account uses, or nil for AnkiWeb. AnkiWeb also
    /// returns an address after login, because it redirects to its own hosts.
    static func custom(_ endpoint: String?) -> String? {
        guard let address = endpoint?.trimmingCharacters(in: .whitespacesAndNewlines), !address.isEmpty else { return nil }
        let host = URL(string: address)?.host?.lowercased() ?? ""
        return host == "ankiweb.net" || host.hasSuffix(".ankiweb.net") ? nil : address
    }
}

import Foundation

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
    func logout() {
        guard !busy else { return }
        do {
            rememberCustomSyncEndpoint(account?.endpoint)
            try AccountStore.delete(profileID: currentProfileID)
            account = nil
            lastSync = nil
            syncStatus = ""
            // A prepared replacement belongs to the account that supplied it.
            // Never offer its directions/server USN after changing accounts.
            syncDecision = nil
            chooseFullSync = false
            confirmDirection = nil
            meteredSyncPrompt = false
            UserDefaults.standard.removeObject(forKey: profilePreferenceKey("lastSync"))
        } catch { self.error = error.localizedDescription }
    }
}

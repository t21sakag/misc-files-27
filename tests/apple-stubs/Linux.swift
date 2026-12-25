import Foundation

// Only on Apple systems: access to files outside the app's own folder.
extension URL {
    func startAccessingSecurityScopedResource() -> Bool { false }
    func stopAccessingSecurityScopedResource() {}
}
// Accounts and certificates need the system keychain.
struct SyncCredentials: Codable { let username: String, hkey: String; var endpoint: String?; var request: [String: Any] { ["hkey": hkey] } }
enum CustomSyncCertificateStore { static func pem() -> String? { nil } }
extension Engine { func noteType(_ id: String) throws -> [String: Any] { try call("NotetypesService.GetNotetype", ["ntid": id]) } }

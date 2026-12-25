import Foundation

@main struct SyncDecisionSmoke {
    static func main() {
        for required in ["FULL_SYNC", "FULL_DOWNLOAD", "FULL_UPLOAD"] {
            let empty = SyncDecision(response: ["required": required], localCardCount: 0, localDeckCount: 1)
            precondition(!empty.canUpload, "Empty collections must never upload")
            precondition(empty.automaticallyDownload == (required != "FULL_UPLOAD"))
            let populated = SyncDecision(response: ["required": required], localCardCount: 42, localDeckCount: 3)
            precondition(!populated.automaticallyDownload)
            precondition(populated.canUpload == (required != "FULL_DOWNLOAD"))
            precondition(populated.canDownload == (required != "FULL_UPLOAD"))
            precondition(populated.localSummary.contains("42") && populated.localSummary.contains("3"))
        }
        let unknown = SyncDecision(response: ["required": "UNKNOWN"], localCardCount: 42, localDeckCount: 3)
        precondition(!unknown.canUpload && !unknown.canDownload)
        // The engine omits a field that holds its default, so an empty answer means "no changes".
        precondition(SyncServerStatus(response: [:]) == .noChanges)
        precondition(SyncServerStatus(response: ["required": "NORMAL_SYNC"]) == .normalSync)
        precondition(SyncServerStatus(response: ["required": "FULL_SYNC"]) == .fullSync)
        precondition(SyncServerStatus(response: ["required": "SOMETHING_NEW"]) == .unknown)
        // AnkiWeb redirects accounts to its own hosts; those are not custom servers.
        for ankiWeb in [nil, "", "  ", "https://sync.ankiweb.net/", "https://sync15.ankiweb.net", "https://ankiweb.net/"] {
            precondition(SyncServerAddress.custom(ankiWeb) == nil, String(describing: ankiWeb))
        }
        for custom in ["https://sync.example.test/", "http://192.168.1.10:8080/", "https://ankiweb.net.example.test/", "https://myankiweb.net/"] {
            precondition(SyncServerAddress.custom(" " + custom + "\n") == custom, custom)
        }
        for address in ["https://sync.example.test/", " http://192.168.1.10:8080/\n", "HTTPS://server.test"] { precondition(SyncServerAddress.valid(address), address) }
        for address in ["", "server.test", "ftp://server.test/", "https://", "http:///path"] { precondition(!SyncServerAddress.valid(address), address) }
        print("PASS: full sync directions, empty upload denial, local summary, server status and custom server addresses")
    }
}

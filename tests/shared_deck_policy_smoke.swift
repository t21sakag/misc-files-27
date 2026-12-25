import Foundation

@main struct SharedDeckPolicySmoke {
    static func main() {
        let site = URL(string: "https://ankiweb.net")!
        for host in ["ankiweb.net", "ANKIWEB.net", "sync.ankiweb.net", "ankiuser.net", "ankisrs.net"] { precondition(SharedDeckPolicy.allows(host: host), host) }
        for host in ["example.com", "ankiweb.net.example.com", "fakeankiweb.net", ""] { precondition(!SharedDeckPolicy.allows(host: host), host) }
        precondition(!SharedDeckPolicy.allows(host: nil) && !SharedDeckPolicy.allows(URL(string: "http://ankiweb.net")))
        precondition(SharedDeckPolicy.pageURL(download: URL(string: "https://ankiweb.net/svc/shared/download-deck/123?t=x"), site: site).path == "/shared/info/123")
        precondition(SharedDeckPolicy.pageURL(download: URL(string: "https://ankiweb.net/svc/shared/download-deck/../x"), site: site).path == "/shared/decks")
        precondition(SharedDeckPolicy.importable("a.APKG") && SharedDeckPolicy.importable("a.colpkg") && !SharedDeckPolicy.importable("a.apkg.exe"))
        precondition(SharedDeckPolicy.loginRequired(status: 429, signedIn: false) && !SharedDeckPolicy.loginRequired(status: 429, signedIn: true) && !SharedDeckPolicy.loginRequired(status: 500, signedIn: false))
        precondition(SharedDeckPolicy.signedIn(cookies: [("has_auth", "1", ".ankiweb.net")]) && !SharedDeckPolicy.signedIn(cookies: [("has_auth", "1", "example.com")]))
        let id = UUID()
        precondition(SharedDeckPolicy.websiteDataID(profileID: id.uuidString) == id && SharedDeckPolicy.websiteDataID(profileID: "default") == SharedDeckPolicy.websiteDataID(profileID: ""))
        print("PASS: shared deck hosts, download pages, file types, sign-in rule and per-profile sessions")
    }
}

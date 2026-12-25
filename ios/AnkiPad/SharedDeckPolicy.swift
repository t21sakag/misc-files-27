import Foundation

/// Navigation and download rules of upstream SharedDecksActivity and
/// SharedDecksDownloadFragment, kept free of WebKit so they can be checked locally.
enum SharedDeckPolicy {
    static let tooManyRequests = 429
    static let maximumLoginRedirects = 3

    /// Other hosts open outside the app, so this is not a general web browser.
    static func allows(host: String?) -> Bool {
        guard let host = host?.lowercased() else { return false }
        return host == "ankiweb.net" || host.hasSuffix(".ankiweb.net") || host == "ankiuser.net" || host == "ankisrs.net"
    }
    static func allows(_ url: URL?) -> Bool { url?.scheme?.lowercased() == "https" && allows(host: url?.host) }

    /// The public page of the deck whose download failed, or the deck list.
    static func pageURL(download: URL?, site: URL) -> URL {
        let parts = download?.pathComponents ?? []
        guard let marker = parts.lastIndex(of: "download-deck"), parts.indices.contains(marker + 1),
              !parts[marker + 1].isEmpty, parts[marker + 1].allSatisfy(\.isNumber) else { return site.appendingPathComponent("shared/decks") }
        return site.appendingPathComponent("shared/info/" + parts[marker + 1])
    }
    static func importable(_ fileName: String) -> Bool { ["apkg", "colpkg"].contains((fileName as NSString).pathExtension.lowercased()) }

    /// AnkiWeb limits anonymous searches and downloads. A signed-in user who
    /// reaches the daily limit cannot fix it by signing in again.
    static func loginRequired(status: Int, signedIn: Bool) -> Bool { status == tooManyRequests && !signedIn }
    static func signedIn(cookies: [(name: String, value: String, domain: String)]) -> Bool {
        cookies.contains { $0.name == "has_auth" && $0.value == "1" && allows(host: $0.domain.hasPrefix(".") ? String($0.domain.dropFirst()) : $0.domain) }
    }
    /// A website session belongs to one profile and is removed with it.
    static func websiteDataID(profileID: String) -> UUID {
        UUID(uuidString: profileID) ?? UUID(uuidString: "5B0B2A58-7C0E-4E5B-9E0F-2D6E0A1C7F31")!
    }
}

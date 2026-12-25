import Foundation

/// What an export covers. Matches upstream ExportDialogFragment: a deck choice
/// from the collection, or the browser's selected notes or cards.
enum ExportScope: Equatable {
    case decks
    case notes([String])
    case cards([String])
    var isSelection: Bool { self != .decks }
}
enum ExportFormat: String, CaseIterable, Identifiable {
    case collection, package, notes, cards
    var id: String { rawValue }
    var fileExtension: String {
        switch self { case .collection: "colpkg"; case .package: "apkg"; case .notes, .cards: "txt" }
    }
}
struct ExportConfiguration: Equatable {
    static let allDecks = "0"
    var format: ExportFormat
    var deckID: String
    var collectionMedia = true
    var collectionLegacy = false
    var scheduling = true
    var deckConfigs = false
    var packageMedia = true
    var packageLegacy = false
    var notesHTML = true
    var notesTags = true
    var notesDeck = false
    var notesType = false
    var notesGUID = false
    var cardsHTML = true

    /// The whole collection is preselected only when neither a deck nor a selection was given.
    init(scope: ExportScope = .decks, deckID: String? = nil) {
        self.deckID = deckID ?? Self.allDecks
        format = deckID == nil && !scope.isSelection ? .collection : .package
    }
    func limit(_ scope: ExportScope) -> [String: Any] {
        switch scope {
        case .notes(let ids): ["noteIds": ["noteIds": ids]]
        case .cards(let ids): ["cardIds": ["cids": ids]]
        case .decks: deckID == Self.allDecks ? ["wholeCollection": [String: Any]()] : ["deckId": deckID]
        }
    }
    func request(outputPath: String, scope: ExportScope) -> (method: String, arguments: [String: Any]) {
        switch format {
        case .collection:
            ("ImportExportService.ExportCollectionPackage", ["outPath": outputPath, "includeMedia": collectionMedia, "legacy": collectionLegacy])
        case .package:
            ("ImportExportService.ExportAnkiPackage", ["outPath": outputPath,
                "options": ["withScheduling": scheduling, "withDeckConfigs": deckConfigs, "withMedia": packageMedia, "legacy": packageLegacy],
                "limit": limit(scope)])
        case .notes:
            ("ImportExportService.ExportNoteCsv", ["outPath": outputPath, "withHtml": notesHTML, "withTags": notesTags,
                "withDeck": notesDeck, "withNotetype": notesType, "withGuid": notesGUID, "limit": limit(scope)])
        case .cards:
            ("ImportExportService.ExportCardCsv", ["outPath": outputPath, "withHtml": cardsHTML, "limit": limit(scope)])
        }
    }
    /// `<deck name or selection label>-yyyyMMddHHmmss.<extension>`
    func fileName(label: String, date: Date = Date(), timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyyMMddHHmmss"
        let suffix = "-" + formatter.string(from: date) + "." + format.fileExtension
        // APFS allows 255 UTF-8 bytes in one name.
        return Self.sanitized(label, maximumBytes: 200) + suffix
    }
    static func sanitized(_ name: String, maximumBytes: Int) -> String {
        let forbidden = CharacterSet(charactersIn: "/\\?%*:|\"<>").union(.controlCharacters).union(.newlines)
        var value = String(name.unicodeScalars.map { forbidden.contains($0) ? "_" : Character($0) })
            .trimmingCharacters(in: .whitespaces)
        while value.hasPrefix(".") { value.removeFirst() }
        while value.utf8.count > maximumBytes { value.removeLast() }
        return value.isEmpty ? "export" : value
    }
}

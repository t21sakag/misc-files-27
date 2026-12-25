import Foundation

@main struct ExportConfigurationSmoke {
    static func main() {
        precondition(ExportConfiguration().format == .collection && ExportConfiguration(deckID: "5").format == .package)
        precondition(ExportConfiguration(scope: .notes(["1"])).format == .package)
        var value = ExportConfiguration(deckID: "5")
        var limit = value.request(outputPath: "/x", scope: .decks).arguments["limit"] as! [String: Any]
        precondition(limit["deckId"] as? String == "5")
        value.deckID = ExportConfiguration.allDecks
        limit = value.request(outputPath: "/x", scope: .decks).arguments["limit"] as! [String: Any]
        precondition(limit["wholeCollection"] != nil && limit.count == 1)
        value.format = .notes; value.notesHTML = false
        let request = value.request(outputPath: "/x", scope: .cards(["7"]))
        precondition(request.method == "ImportExportService.ExportNoteCsv" && request.arguments["withHtml"] as? Bool == false)
        precondition(((request.arguments["limit"] as! [String: Any])["cardIds"] as! [String: Any])["cids"] as? [String] == ["7"])
        let utc = TimeZone(identifier: "UTC")!, date = Date(timeIntervalSince1970: 0)
        value.format = .package
        precondition(value.fileName(label: "英語::単語/1", date: date, timeZone: utc) == "英語__単語_1-19700101000000.apkg")
        precondition(value.fileName(label: "..", date: date, timeZone: utc).hasPrefix("export-"))
        precondition(value.fileName(label: String(repeating: "漢", count: 200), date: date, timeZone: utc).utf8.count <= 255)
        print("PASS: export formats, limits and file names")
    }
}

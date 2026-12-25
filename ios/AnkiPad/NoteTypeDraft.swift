import Foundation

/// Rules for editing a note type before anything is written to the collection.
enum NoteTypeDraft {
    static func elements(_ schema: [String: Any], _ key: String) -> [[String: Any]] { schema[key] as? [[String: Any]] ?? [] }
    /// Position in the stored note type. Nil means that the element is new.
    static func storedOrdinal(_ element: [String: Any]) -> Int? {
        guard let ord = element["ord"] as? [String: Any] else { return nil }
        return ord["val"] as? Int ?? 0
    }
    private static func order(_ schema: [String: Any], _ key: String) -> [Int?] { elements(schema, key).map(storedOrdinal) }
    /// Adding, removing or reordering fields or cards makes the next sync one-way.
    static func changesStructure(from original: [String: Any], to draft: [String: Any]) -> Bool {
        order(original, "fields") != order(draft, "fields") || order(original, "templates") != order(draft, "templates")
            || sortField(original) != sortField(draft)
    }
    private static func sortField(_ schema: [String: Any]) -> Int { (schema["config"] as? [String: Any])?["sortFieldIdx"] as? Int ?? 0 }
    static func changesFields(from original: [String: Any], to draft: [String: Any]) -> Bool {
        order(original, "fields") != order(draft, "fields")
            || elements(original, "fields").map { $0["name"] as? String } != elements(draft, "fields").map { $0["name"] as? String }
    }
    static func normalized(_ name: String) -> String { name.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping.lowercased() }
    enum Problem: Equatable { case emptyTypeName, usedTypeName, emptyFieldName, usedFieldName(String), emptyCardName, usedCardName(String) }
    /// The engine silently renames duplicates by adding "+"; report them instead.
    static func problem(in schema: [String: Any], otherTypeNames: [String]) -> Problem? {
        let name = normalized(schema["name"] as? String ?? "")
        if name.isEmpty { return .emptyTypeName }
        if otherTypeNames.contains(where: { normalized($0) == name }) { return .usedTypeName }
        for (key, empty, used) in [("fields", Problem.emptyFieldName, Problem.usedFieldName), ("templates", .emptyCardName, Problem.usedCardName)] {
            var seen: Set<String> = []
            for element in elements(schema, key) {
                let original = element["name"] as? String ?? ""
                let name = normalized(original)
                if name.isEmpty { return empty }
                if !seen.insert(name).inserted { return used(original) }
            }
        }
        return nil
    }
    /// Same as AnkiDroid: copy the shown card, and swap its sides if it was the only one.
    static func newTemplate(copying index: Int, of templates: [[String: Any]], name: (Int) -> String) -> [String: Any] {
        var template = templates.indices.contains(index) ? templates[index] : [:]
        template.removeValue(forKey: "ord")
        template.removeValue(forKey: "mtimeSecs")
        template.removeValue(forKey: "usn")
        var config = template["config"] as? [String: Any] ?? [:]
        config.removeValue(forKey: "id")
        if templates.count == 1 {
            let question = config["qFormat"] as? String ?? "", answer = config["aFormat"] as? String ?? ""
            let separator = "<hr id=answer>"
            if let range = answer.range(of: separator, options: .backwards), range.lowerBound > answer.startIndex, range.upperBound < answer.endIndex {
                config["qFormat"] = answer[range.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
            } else { config["qFormat"] = answer.replacingOccurrences(of: "{{FrontSide}}", with: "") }
            config["aFormat"] = "{{FrontSide}}\n\n" + separator + "\n\n" + question
        }
        template["config"] = config
        let used = Set(templates.map { normalized($0["name"] as? String ?? "") })
        var number = templates.count + 1
        while used.contains(normalized(name(number))) { number += 1 }
        template["name"] = name(number)
        return template
    }
    static let specialFields = ["Tags", "Type", "Deck", "Subdeck", "Card", "CardFlag", "CardID"]
}

struct CardTemplateUse {
    let cards: Int
    /// Notes which would lose every card.
    let orphanedNotes: Int
}
extension Engine {
    /// Cards which would disappear if the stored card types at `ordinals` were removed.
    func cardTemplateUse(typeID: String, removing ordinals: [Int]) throws -> CardTemplateUse {
        guard !ordinals.isEmpty else { return CardTemplateUse(cards: 0, orphanedNotes: 0) }
        func ids(_ method: String, _ search: String) throws -> Set<String> {
            Set(try call("SearchService." + method, ["search": "mid:" + typeID + " " + search])["ids"] as? [String] ?? [])
        }
        let removed = "(" + ordinals.map { "card:" + String($0 + 1) }.joined(separator: " or ") + ")"
        let cards = try ids("SearchCards", removed)
        let orphaned = try ids("SearchNotes", removed).subtracting(ids("SearchNotes", "-" + removed))
        return CardTemplateUse(cards: cards.count, orphanedNotes: orphaned.count)
    }
    /// What each special field would show for the first existing card of this type.
    func specialFieldSamples(typeID: String, ordinal: Int, typeName: String, templateName: String) throws -> [String: String] {
        var samples = ["Type": typeName, "Card": templateName]
        let found = try call("SearchService.SearchCards", ["search": "mid:" + typeID + " card:" + String(ordinal + 1)])["ids"] as? [String] ?? []
        guard let cardID = found.first else { return samples }
        let card = try call("CardsService.GetCard", ["cid": cardID])
        samples["CardID"] = cardID
        samples["CardFlag"] = "flag" + String((card["flags"] as? Int ?? 0) & 7)
        let home = card["originalDeckId"] as? String ?? "0"
        let deck = try call("DecksService.GetDeck", ["did": home == "0" ? card["deckId"] as? String ?? "1" : home])["name"] as? String ?? ""
        samples["Deck"] = deck
        samples["Subdeck"] = deck.components(separatedBy: "::").last ?? deck
        let tags = try call("NotesService.GetNote", ["nid": card["noteId"] as? String ?? "0"])["tags"] as? [String] ?? []
        samples["Tags"] = String(tags.joined(separator: " ").prefix(75))
        return samples
    }
    /// Cards which existing notes would gain from a new card type. As upstream, a
    /// template error counts as none, and a long count falls back to every note.
    func cardsCreated(typeID: String, template: [String: Any]) throws -> Int {
        let ids = try call("SearchService.SearchNotes", ["search": "mid:" + typeID])["ids"] as? [String] ?? []
        let front = (template["config"] as? [String: Any])?["qFormat"] as? String ?? ""
        let ordinal = (0...).first { !front.contains("c" + String($0 + 1)) } ?? 0
        let started = Date()
        var count = 0
        for id in ids {
            if Date().timeIntervalSince(started) > 1 { return ids.count }
            let note = try call("NotesService.GetNote", ["nid": id])
            guard let rendered = try? call("CardRenderingService.RenderUncommittedCard", ["note": note, "cardOrd": ordinal, "template": template, "fillEmpty": false]) else { return 0 }
            if rendered["isEmpty"] as? Bool != true { count += 1 }
        }
        return count
    }
    func noteCount(typeID: String) throws -> Int { (try call("SearchService.SearchNotes", ["search": "mid:" + typeID])["ids"] as? [String] ?? []).count }
    /// False when the collection was never synced or already needs a one-way sync.
    func schemaChangeForcesOneWaySync() throws -> Bool {
        let status = try call("_droid/local_sync_status")
        return status["neverSynced"] as? Bool == false && status["schemaChanged"] as? Bool != true
    }
}

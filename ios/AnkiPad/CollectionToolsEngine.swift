import Foundation

struct EmptyCardsReport {
    struct Note {
        let cardIDs: [String]
        let willDeleteNote: Bool
    }
    let report: String
    let notes: [Note]
    var isEmpty: Bool { notes.allSatisfy { $0.cardIDs.isEmpty } }
    /// Upstream keeps the first card of a note which would otherwise disappear.
    func cardIDs(preservingNotes: Bool) -> [String] {
        notes.flatMap { note in preservingNotes && note.willDeleteNote ? Array(note.cardIDs.dropFirst()) : note.cardIDs }
    }
    init(response: [String: Any]) {
        report = response["report"] as? String ?? ""
        notes = (response["notes"] as? [[String: Any]] ?? []).map {
            Note(cardIDs: $0["cardIds"] as? [String] ?? [], willDeleteNote: $0["willDeleteNote"] as? Bool ?? false)
        }
    }
    /// The backend report is HTML with `[anki:nid:123]` markers.
    /// Returns plain lines, keeping note IDs separate so they can open a search.
    var lines: [(text: String, noteID: String?)] {
        report.replacingOccurrences(of: "</li>|</div>|<br ?/?>", with: "\n", options: .regularExpression)
            .components(separatedBy: "\n").compactMap { raw in
            var value = raw.replacingOccurrences(of: "<li[^>]*>", with: "• ", options: .regularExpression)
                .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            var noteID: String?
            if let marker = value.range(of: #"\[anki:nid:[0-9]+\]"#, options: .regularExpression) {
                noteID = String(value[marker].dropFirst("[anki:nid:".count).dropLast())
                value.replaceSubrange(marker, with: noteID!)
            }
            for (entity, character) in [("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&#x27;", "'"), ("&nbsp;", " "), ("&amp;", "&")] {
                value = value.replacingOccurrences(of: entity, with: character)
            }
            value = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return value.isEmpty ? nil : (value, noteID)
        }
    }
}

struct DeckOptionsTarget: Identifiable {
    let id: String
    let name: String
    let filtered: Bool
}

struct RepositionRequest: Identifiable {
    let id = UUID()
    let cardIDs: [String]
    /// Selected cards which are not new; the engine leaves them alone.
    let skipped: Int
    /// Positions in use by new cards outside filtered decks.
    let first: Int?
    let last: Int?
    let random: Bool
    let shift: Bool
}
extension Engine {
    /// nil when no selected card is new. Cards are numbered in the given order.
    func repositionRequest(_ ids: [String]) throws -> RepositionRequest? {
        var skipped = 0
        for id in ids {
            let card = try call("CardsService.GetCard", ["cid": id])
            if card["ctype"] as? Int ?? 0 != 0 && card["queue"] as? Int ?? 0 != 0 { skipped += 1 }
        }
        guard skipped < ids.count else { return nil }
        let queued = try call("SearchService.SearchCards", ["search": "is:new -deck:filtered",
            "order": ["builtin": ["column": "cardDue", "reverse": false]]])["ids"] as? [String] ?? []
        func position(_ id: String?) throws -> Int? { try id.map { max(0, try call("CardsService.GetCard", ["cid": $0])["due"] as? Int ?? 0) } }
        let defaults = try call("SchedulerService.RepositionDefaults")
        return RepositionRequest(cardIDs: ids, skipped: skipped, first: try position(queued.first), last: try position(queued.last),
                                 random: defaults["random"] as? Bool ?? false, shift: defaults["shift"] as? Bool ?? false)
    }
    /// Returns how many cards changed.
    func reposition(_ ids: [String], start: Int, step: Int, random: Bool, shift: Bool) throws -> Int {
        try call("SchedulerService.SortCards", ["cardIds": ids, "startingFrom": start, "stepSize": step, "randomize": random, "shiftExisting": shift])["count"] as? Int ?? 0
    }
    func emptyCards() async throws -> EmptyCardsReport {
        EmptyCardsReport(response: try await longCall("CardRenderingService.GetEmptyCards", [:]))
    }
    /// Returns the number of removed cards. A backup precedes the deletion.
    func removeEmptyCards(_ report: EmptyCardsReport, preservingNotes: Bool) throws -> Int {
        let ids = report.cardIDs(preservingNotes: preservingNotes)
        guard !ids.isEmpty else { return 0 }
        try backup()
        return try call("CardsService.RemoveCards", ["cardIds": ids])["count"] as? Int ?? 0
    }
    func gradeNow(_ ids: [String], rating: Int) throws {
        let ratings = ["AGAIN", "HARD", "GOOD", "EASY"]
        guard ratings.indices.contains(rating) else { throw EngineError(message: AppText.localized("評価を選んでください。")) }
        guard !ids.isEmpty else { return }
        _ = try call("SchedulerService.GradeNow", ["cardIds": ids, "rating": ratings[rating]])
    }
    /// Decks which contain a buried card, directly or in a child deck.
    func decksWithBuriedCards(_ decks: [Deck]) throws -> Set<String> {
        let cards = try call("SearchService.SearchCards", ["search": "is:buried"])["ids"] as? [String] ?? []
        var direct: Set<String> = []
        if cards.count <= decks.count {
            for id in cards {
                if let deck = try call("CardsService.GetCard", ["cid": id])["deckId"] as? String { direct.insert(deck) }
            }
        } else {
            for deck in decks where (try call("SearchService.SearchCards", ["search": "did:" + deck.id + " is:buried"])["ids"] as? [String])?.isEmpty == false { direct.insert(deck.id) }
        }
        guard !direct.isEmpty else { return [] }
        let names = decks.filter { direct.contains($0.id) }.map(\.fullName)
        return Set(decks.filter { deck in names.contains { $0 == deck.fullName || $0.hasPrefix(deck.fullName + "::") } }.map(\.id))
    }
    func unburyDeck(_ id: String, mode: String = "ALL") throws { _ = try call("SchedulerService.UnburyDeck", ["deckId": id, "mode": mode]) }
    private func cardQueues(_ ids: [String]) throws -> [Int] {
        try ids.map { try call("CardsService.GetCard", ["cid": $0])["queue"] as? Int ?? 0 }
    }
    /// Mixed selections are suspended; only a fully suspended selection is restored.
    func toggleSuspended(_ ids: [String]) throws {
        guard !ids.isEmpty else { return }
        if try cardQueues(ids).allSatisfy({ $0 == -1 }) { try restoreCards(ids) } else { try suspend(ids) }
    }
    /// Mixed selections are buried; only a fully buried selection is restored.
    func toggleBuried(_ ids: [String]) throws {
        guard !ids.isEmpty else { return }
        if try cardQueues(ids).allSatisfy({ $0 == -2 || $0 == -3 }) { try restoreCards(ids) } else { try bury(ids) }
    }
    /// Mixed selections become marked; only a fully marked selection is unmarked.
    func toggleMarked(_ noteIDs: [String]) throws {
        guard !noteIDs.isEmpty else { return }
        let marked = try noteIDs.allSatisfy { id in
            (try call("NotesService.GetNote", ["nid": id])["tags"] as? [String] ?? []).contains { $0.lowercased() == "marked" }
        }
        try tagNotes(noteIDs, tags: "marked", remove: marked)
    }
    /// Selected deck first, then the card's home and filtered decks; filtered decks sort last.
    func deckOptionsTargets(cardID: String, selectedDeckID: String) throws -> [DeckOptionsTarget] {
        let card = try call("CardsService.GetCard", ["cid": cardID])
        var ids = [selectedDeckID]
        for id in [card["originalDeckId"] as? String, card["deckId"] as? String].compactMap({ $0 }) where id != "0" && !ids.contains(id) { ids.append(id) }
        let targets: [DeckOptionsTarget] = ids.compactMap { id in
            guard let deck = try? call("DecksService.GetDeck", ["did": id]), let name = deck["name"] as? String else { return nil }
            return DeckOptionsTarget(id: id, name: name, filtered: deck["filtered"] != nil)
        }
        return targets.filter { !$0.filtered } + targets.filter(\.filtered)
    }
    func restoreNoteTypeToStock(_ id: String, kind: String? = nil) throws {
        var request: [String: Any] = ["notetypeId": ["ntid": id]]
        if let kind { request["forceKind"] = kind }
        try backup()
        _ = try call("NotetypesService.RestoreNotetypeToStock", request)
    }
    /// Tags every note reported by the media check. Returns the number of changed notes.
    func tagMissingMedia(_ noteIDs: [String], tag: String) throws -> Int {
        guard !noteIDs.isEmpty else { return 0 }
        return try call("TagsService.AddNoteTags", ["noteIds": noteIDs, "tags": tag])["count"] as? Int ?? 0
    }
}

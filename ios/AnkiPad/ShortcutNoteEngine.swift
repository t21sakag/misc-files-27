import Foundation

struct ShortcutNote: Equatable {
    let id: String
    let fields: [String]
    let tags: [String]
}
struct ShortcutCard: Equatable {
    let id: String
    let noteID: String
    let question: String
    let answer: String
}
enum ShortcutCardChoice: String, CaseIterable { case again, hard, good, easy, bury, suspend }
extension Engine {
    /// Adds without touching the editor's pinned field values.
    func addShortcutNote(typeID: String?, deckID: String?, fields: [String], tags: [String]) throws -> String {
        let defaults = try call("NotesService.DefaultsForAdding", ["homeDeckOfCurrentReviewCard": "0"])
        guard let type = typeID ?? defaults["notetypeId"] as? String else { throw EngineError(message: AppText.localized("ノートタイプがありません。")) }
        var note = try call("NotesService.NewNote", ["ntid": type])
        let slots = (note["fields"] as? [String] ?? []).count
        guard fields.count <= slots else {
            throw EngineError(message: AppText.localized("フィールドの数が多すぎます。このノートタイプのフィールドは\(String(slots))個です。"))
        }
        note["fields"] = fields + Array(repeating: "", count: slots - fields.count)
        note["tags"] = tags
        let deck = deckID ?? defaults["deckId"] as? String ?? "1"
        // The engine would silently use another deck for these.
        guard try call("DecksService.GetDeck", ["did": deck])["filtered"] == nil else {
            throw EngineError(message: AppText.localized("フィルターデッキにはノートを追加できません。"))
        }
        guard try call("NotesService.NoteFieldsCheck", note)["state"] as? String != "EMPTY" else {
            throw EngineError(message: AppText.localized("最初のフィールドが空です。"))
        }
        guard let id = try call("NotesService.AddNote", ["note": note, "deckId": deck])["noteId"] as? String else {
            throw EngineError(message: AppText.localized("ノートを追加できませんでした。"))
        }
        return id
    }
    /// Newest first, so a limit keeps what was added last.
    func shortcutNotes(search: String, limit: Int) throws -> [ShortcutNote] {
        let ids = try call("SearchService.SearchNotes", ["search": search])["ids"] as? [String] ?? []
        return try shortcutNotes(ids: Array(ids.sorted { (Int64($0) ?? 0) > (Int64($1) ?? 0) }.prefix(max(0, limit))))
    }
    func shortcutNotes(ids: [String]) throws -> [ShortcutNote] {
        try ids.map { id in
            let note = try call("NotesService.GetNote", ["nid": id])
            return ShortcutNote(id: id, fields: note["fields"] as? [String] ?? [], tags: note["tags"] as? [String] ?? [])
        }
    }
    /// Selects a deck for a while. Returns the deck to go back to, if that is another one.
    func selectTemporarily(_ id: String) throws -> String? {
        let current = try call("DecksService.GetCurrentDeck")["id"] as? String
        guard current != id else { return nil }
        // The engine would silently use the default deck instead of a missing one.
        _ = try call("DecksService.GetDeck", ["did": id])
        _ = try call("DecksService.SetCurrentDeck", ["did": id])
        return current
    }
    /// Fields are replaced in order; the ones after them and unnamed tags stay.
    func updateShortcutNote(_ id: String, fields: [String]?, tags: [String]?) throws -> ShortcutNote {
        var note = try call("NotesService.GetNote", ["nid": id])
        var contents = note["fields"] as? [String] ?? []
        if let fields {
            guard fields.count <= contents.count else {
                throw EngineError(message: AppText.localized("フィールドの数が多すぎます。このノートタイプのフィールドは\(String(contents.count))個です。"))
            }
            contents.replaceSubrange(0..<fields.count, with: fields)
        }
        note["fields"] = contents
        if let tags { note["tags"] = tags }
        guard try call("NotesService.NoteFieldsCheck", note)["state"] as? String != "EMPTY" else {
            throw EngineError(message: AppText.localized("最初のフィールドが空です。"))
        }
        _ = try call("NotesService.UpdateNotes", ["notes": [note]])
        return ShortcutNote(id: id, fields: contents, tags: note["tags"] as? [String] ?? [])
    }
    /// The card studying this deck would show next. The selected deck stays as it was.
    func nextShortcutCard(deckID: String?) throws -> ShortcutCard? {
        let previous = try deckID.flatMap { try selectTemporarily($0) }
        defer { if let previous { _ = try? call("DecksService.SetCurrentDeck", ["did": previous]) } }
        let queue = try call("SchedulerService.GetQueuedCards", ["fetchLimit": 1])
        guard let id = ((queue["cards"] as? [[String: Any]])?.first?["card"] as? [String: Any])?["id"] as? String else { return nil }
        return try shortcutCard(id)
    }
    /// Both sides as plain text, the answer without the repeated question.
    func shortcutCard(_ id: String) throws -> ShortcutCard {
        let card = try call("CardsService.GetCard", ["cid": id])
        let rendered = try call("CardRenderingService.RenderExistingCard", ["cardId": id])
        func plain(_ key: String) throws -> String {
            var html = (rendered[key] as? [[String: Any]] ?? []).map {
                $0["text"] as? String ?? ($0["replacement"] as? [String: Any])?["currentText"] as? String ?? ""
            }.joined()
            if let line = html.range(of: #"<hr[^>]*\bid=["']?answer["']?[^>]*>"#, options: [.regularExpression, .caseInsensitive]) { html = String(html[line.upperBound...]) }
            html = try call("CardRenderingService.StripAvTags", ["val": html])["val"] as? String ?? ""
            return try call("CardRenderingService.HtmlToTextLine", ["text": html, "preserveMediaFilenames": false])["val"] as? String ?? ""
        }
        return ShortcutCard(id: id, noteID: card["noteId"] as? String ?? "0", question: try plain("questionNodes"), answer: try plain("answerNodes"))
    }
    func answerShortcutCard(_ id: String, _ choice: ShortcutCardChoice, seconds: Int) throws {
        if choice == .bury || choice == .suspend {
            _ = try call("SchedulerService.BuryOrSuspendCards", ["cardIds": [id], "mode": choice == .suspend ? "SUSPEND" : "BURY_USER"])
            return
        }
        let states = try call("SchedulerService.GetSchedulingStates", ["cid": id])
        guard let current = states["current"], let next = states[choice.rawValue], let rating = ShortcutCardChoice.allCases.firstIndex(of: choice) else {
            throw EngineError(message: AppText.localized("学習状態を取得できません。"))
        }
        _ = try call("SchedulerService.AnswerCard", ["cardId": id, "currentState": current, "newState": next, "rating": rating,
            "answeredAtMillis": String(Int64(Date().timeIntervalSince1970 * 1000)), "millisecondsTaken": max(0, seconds) * 1000])
    }
    /// Every pair of templates makes one card for a note. Without templates the first field asks for the second.
    func createShortcutNoteType(name rawName: String, fields rawFields: [String], fronts: [String], backs: [String], css: String?) throws -> NamedID {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        let fields = rawFields.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard !name.isEmpty else { throw EngineError(message: AppText.localized("ノートタイプの名前を入力してください。")) }
        guard !fields.isEmpty, !fields.contains("") else { throw EngineError(message: AppText.localized("フィールドの名前を入力してください。")) }
        var known = Set<String>()
        for field in fields where !known.insert(field.lowercased()).inserted {
            throw EngineError(message: AppText.localized("フィールド「\(String(field))」が重複しています。"))
        }
        guard fronts.count == backs.count else { throw EngineError(message: AppText.localized("表面と裏面のテンプレートは同じ数だけ指定してください。")) }
        // The engine would silently rename the new type.
        let used = try call("NotetypesService.GetNotetypeNames")["entries"] as? [[String: Any]] ?? []
        guard !used.contains(where: { ($0["name"] as? String)?.lowercased() == name.lowercased() }) else {
            throw EngineError(message: AppText.localized("同じ名前のノートタイプがあります。別の名前を入力してください。"))
        }
        guard let encoded = try call("NotetypesService.GetStockNotetypeLegacy", ["kind": "KIND_BASIC"])["json"] as? String, let data = Data(base64Encoded: encoded),
              var type = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let field = (type["flds"] as? [[String: Any]])?.first, let card = (type["tmpls"] as? [[String: Any]])?.first else {
            throw EngineError(message: AppText.localized("ノートタイプを作成できませんでした。"))
        }
        func copy(_ original: [String: Any], _ position: Int, _ changes: [String: Any]) -> [String: Any] {
            var value = original.merging(changes) { $1 }
            value["ord"] = position
            // The identifier belongs to one field or template only.
            value["id"] = nil
            return value
        }
        let sides = fronts.isEmpty
            ? [("{{" + fields[0] + "}}", "{{FrontSide}}\n\n<hr id=answer>\n\n{{" + (fields.count > 1 ? fields[1] : fields[0]) + "}}")]
            : Array(zip(fronts, backs))
        type["id"] = 0; type["name"] = name
        type["flds"] = fields.enumerated().map { copy(field, $0.offset, ["name": $0.element]) }
        type["tmpls"] = sides.enumerated().map { side in
            let number = side.offset + 1
            return copy(card, side.offset, ["name": AppText.localized("カード \(number)"), "qfmt": side.element.0, "afmt": side.element.1])
        }
        if let css { type["css"] = css }
        let json = try JSONSerialization.data(withJSONObject: type).base64EncodedString()
        guard let id = try call("NotetypesService.AddNotetypeLegacy", ["json": json])["id"] as? String else {
            throw EngineError(message: AppText.localized("ノートタイプを作成できませんでした。"))
        }
        return NamedID(id: id, name: name)
    }
    /// Returns the name under which fields can refer to the file.
    func addShortcutMedia(name: String, data: Data) throws -> String {
        guard !data.isEmpty else { throw EngineError(message: AppText.localized("ファイルが空です。")) }
        guard let stored = try call("MediaService.AddMediaFile", ["desiredName": name, "data": data.base64EncodedString()])["val"] as? String else {
            throw EngineError(message: AppText.localized("メディアを追加できませんでした。"))
        }
        return stored
    }
}

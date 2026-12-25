import Foundation

struct ShortcutNote: Equatable {
    let id: String
    let fields: [String]
    let tags: [String]
}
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
}

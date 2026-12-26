import Foundation

struct EngineError: Error { let message: String; var kind: Int? = nil }
struct NamedID { let id: String; let name: String }
enum AppText { static func localized(_ text: String) -> String { text } }
func emit(_ value: [String: Any]) throws {
    FileHandle.standardOutput.write(try JSONSerialization.data(withJSONObject: value))
    FileHandle.standardOutput.write(Data([10]))
}
actor Engine {
    func call(_ method: String, _ args: [String: Any] = [:]) throws -> [String: Any] {
        try emit(["method": method, "args": args])
        guard let line = readLine(), let value = try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else {
            throw EngineError(message: "protocol")
        }
        if let ok = value["ok"] as? [String: Any] { return ok }
        throw EngineError(message: value["error"] as? String ?? "backend", kind: value["kind"] as? Int)
    }
}
@main struct ShortcutNoteDriver {
    static func main() async throws {
        while let line = readLine() {
            let input = try JSONSerialization.jsonObject(with: Data(line.utf8)) as! [String: Any]
            do {
                if let search = input["search"] as? String {
                    let notes = try await Engine().shortcutNotes(search: search, limit: input["limit"] as? Int ?? 20)
                    try emit(["done": true, "notes": notes.map { ["id": $0.id, "fields": $0.fields, "tags": $0.tags] as [String: Any] }])
                } else if let id = input["update"] as? String {
                    let note = try await Engine().updateShortcutNote(id, fields: input["fields"] as? [String], tags: input["tags"] as? [String])
                    try emit(["done": true, "fields": note.fields, "tags": note.tags])
                } else if input["next"] != nil {
                    let card = try await Engine().nextShortcutCard(deckID: input["deck"] as? String)
                    try emit(["done": true, "card": card.map { ["id": $0.id, "note": $0.noteID, "question": $0.question, "answer": $0.answer] } ?? NSNull()])
                } else if let id = input["answer"] as? String {
                    try await Engine().answerShortcutCard(id, ShortcutCardChoice(rawValue: input["choice"] as! String)!, seconds: input["seconds"] as? Int ?? 0)
                    try emit(["done": true])
                } else if let name = input["newDeck"] as? String {
                    try emit(["done": true, "id": try await Engine().createDeckForSelection(name)])
                } else if let name = input["newType"] as? String {
                    let type = try await Engine().createShortcutNoteType(name: name, fields: input["fields"] as? [String] ?? [], fronts: input["fronts"] as? [String] ?? [],
                                                                         backs: input["backs"] as? [String] ?? [], css: input["css"] as? String)
                    try emit(["done": true, "id": type.id, "name": type.name])
                } else if let id = input["changeType"] as? String {
                    let type = try await Engine().updateShortcutNoteType(id, name: input["name"] as? String, css: input["css"] as? String, card: input["card"] as? Int,
                                                                         front: input["front"] as? String, back: input["back"] as? String)
                    try emit(["done": true, "id": type.id, "name": type.name])
                } else if let id = input["addField"] as? String {
                    try emit(["done": true, "id": try await Engine().addShortcutField(id, name: input["name"] as? String ?? "").id])
                } else if let id = input["addCard"] as? String {
                    try emit(["done": true, "id": try await Engine().addShortcutTemplate(id, name: input["name"] as? String ?? "", front: input["front"] as? String ?? "", back: input["back"] as? String ?? "").id])
                } else if let id = input["parts"] as? String {
                    let parts = try await Engine().shortcutNoteTypeParts(id)
                    try emit(["done": true, "fields": parts.fields, "cards": parts.cards])
                } else if let id = input["emptyCards"] as? String {
                    try emit(["done": true, "count": try await Engine().removeShortcutEmptyCards(typeID: id)])
                } else if let id = input["removeNote"] as? String {
                    try await Engine().removeShortcutNote(id); try emit(["done": true])
                } else if let id = input["moveCard"] as? String {
                    try await Engine().moveShortcutCard(id, deckID: input["deck"] as? String ?? ""); try emit(["done": true])
                } else if let name = input["media"] as? String {
                    try emit(["done": true, "name": try await Engine().addShortcutMedia(name: name, data: Data((input["content"] as! String).utf8))])
                } else {
                    let id = try await Engine().addShortcutNote(typeID: input["type"] as? String, deckID: input["deck"] as? String,
                                                                fields: input["fields"] as? [String] ?? [], tags: input["tags"] as? [String] ?? [])
                    try emit(["done": true, "id": id])
                }
            } catch let error as EngineError { try emit(["done": false, "error": error.message]) }
        }
    }
}

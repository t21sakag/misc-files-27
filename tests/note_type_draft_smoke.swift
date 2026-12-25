import Foundation

actor Engine { func call(_ method: String, _ arguments: [String: Any] = [:]) throws -> [String: Any] { [:] } }
@main struct NoteTypeDraftSmoke {
    static func main() {
        func element(_ name: String, _ ord: Int?) -> [String: Any] {
            guard let ord else { return ["name": name] }
            return ["name": name, "ord": ord == 0 ? [:] : ["val": ord]] // Zero is omitted by the JSON mapping.
        }
        let original: [String: Any] = ["name": "Type", "fields": [element("Front", 0), element("Back", 1)], "templates": [element("Card 1", 0)], "config": ["sortFieldIdx": 0]]
        func draft(_ key: String, _ value: Any) -> [String: Any] { var copy = original; copy[key] = value; return copy }
        precondition(!NoteTypeDraft.changesStructure(from: original, to: original))
        precondition(!NoteTypeDraft.changesStructure(from: original, to: draft("fields", [element("Renamed", 0), element("Back", 1)])))
        precondition(NoteTypeDraft.changesFields(from: original, to: draft("fields", [element("Renamed", 0), element("Back", 1)])))
        precondition(NoteTypeDraft.changesStructure(from: original, to: draft("fields", [element("Back", 1), element("Front", 0)])))
        precondition(NoteTypeDraft.changesStructure(from: original, to: draft("templates", [element("Card 1", 0), element("Card 2", nil)])))
        precondition(NoteTypeDraft.changesStructure(from: original, to: draft("config", ["sortFieldIdx": 1])))

        precondition(NoteTypeDraft.problem(in: original, otherTypeNames: ["Other"]) == nil)
        precondition(NoteTypeDraft.problem(in: draft("name", "  "), otherTypeNames: []) == .emptyTypeName)
        precondition(NoteTypeDraft.problem(in: original, otherTypeNames: [" type "]) == .usedTypeName)
        precondition(NoteTypeDraft.problem(in: draft("fields", [element("Front", 0), element("front", nil)]), otherTypeNames: []) == .usedFieldName("front"))
        precondition(NoteTypeDraft.problem(in: draft("templates", [element("", 0)]), otherTypeNames: []) == .emptyCardName)

        let stored: [String: Any] = ["name": "Card 1", "ord": [String: Any](), "usn": 4, "config": ["id": "9", "qFormat": "{{Front}}", "aFormat": "{{FrontSide}}\n\n<hr id=answer>\n\n{{Back}}"]]
        let added = NoteTypeDraft.newTemplate(copying: 0, of: [stored]) { "Card \($0)" }
        let config = added["config"] as! [String: Any]
        precondition(added["name"] as? String == "Card 2" && added["ord"] == nil && added["usn"] == nil && config["id"] == nil)
        precondition(config["qFormat"] as? String == "{{Back}}" && config["aFormat"] as? String == "{{FrontSide}}\n\n<hr id=answer>\n\n{{Front}}")
        let third = NoteTypeDraft.newTemplate(copying: 1, of: [element("Card 3", 0), stored]) { "Card \($0)" }
        precondition(third["name"] as? String == "Card 4" && (third["config"] as! [String: Any])["qFormat"] as? String == "{{Front}}")
        print("PASS: note type structure changes, name checks and new card templates")
    }
}

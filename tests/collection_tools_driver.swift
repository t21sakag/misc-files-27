import Foundation

struct EngineError: Error { let message: String }
enum AppText { static func localized(_ value: String) -> String { value } }
enum DriverFailure: Error { case backend, protocolFailure }
func send(_ value: [String: Any]) throws {
    FileHandle.standardOutput.write(try JSONSerialization.data(withJSONObject: value)); FileHandle.standardOutput.write(Data([10]))
}
actor Engine {
    func call(_ method: String, _ arguments: [String: Any] = [:]) throws -> [String: Any] {
        try send(["method": method, "args": arguments])
        guard let line = readLine(), let reply = try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { throw DriverFailure.protocolFailure }
        guard let result = reply["ok"] as? [String: Any] else { throw DriverFailure.backend }
        return result
    }
    func longCall(_ method: String, _ arguments: [String: Any]) async throws -> [String: Any] { try call(method, arguments) }
    func backup() throws { _ = try call("_backup") }
    // Same requests as CollectionEngine.swift, which cannot compile without UIKit.
    func suspend(_ ids: [String]) throws { _ = try call("SchedulerService.BuryOrSuspendCards", ["cardIds": ids, "mode": "SUSPEND"]) }
    func bury(_ ids: [String]) throws { _ = try call("SchedulerService.BuryOrSuspendCards", ["cardIds": ids, "mode": "BURY_USER"]) }
    func restoreCards(_ ids: [String]) throws { _ = try call("SchedulerService.RestoreBuriedAndSuspendedCards", ["cids": ids]) }
    func tagNotes(_ ids: [String], tags: String, remove: Bool) throws {
        _ = try call(remove ? "TagsService.RemoveNoteTags" : "TagsService.AddNoteTags", ["noteIds": ids, "tags": tags])
    }
}
@main struct CollectionToolsDriver {
    static func main() async throws {
        let engine = Engine()
        while let line = readLine() {
            let input = try JSONSerialization.jsonObject(with: Data(line.utf8)) as! [String: Any]
            let ids = input["ids"] as? [String] ?? []
            do {
                var result: [String: Any] = [:]
                switch input["op"] as! String {
                case "empty", "removeEmpty":
                    let report = try await engine.emptyCards()
                    result = ["empty": report.isEmpty, "all": report.cardIDs(preservingNotes: false), "kept": report.cardIDs(preservingNotes: true),
                              "lines": report.lines.map { ["text": $0.text, "nid": $0.noteID ?? ""] }]
                    if input["op"] as? String == "removeEmpty" {
                        result["count"] = try await engine.removeEmptyCards(report, preservingNotes: input["preserve"] as! Bool)
                    }
                case "grade": try await engine.gradeNow(ids, rating: input["rating"] as! Int)
                case "unbury": try await engine.unburyDeck(ids[0])
                case "suspend": try await engine.toggleSuspended(ids)
                case "bury": try await engine.toggleBuried(ids)
                case "mark": try await engine.toggleMarked(ids)
                case "targets":
                    result["targets"] = try await engine.deckOptionsTargets(cardID: ids[0], selectedDeckID: ids[1]).map { ["id": $0.id, "name": $0.name, "filtered": $0.filtered] }
                case "restore": try await engine.restoreNoteTypeToStock(ids[0], kind: input["kind"] as? String)
                case "missing": result["count"] = try await engine.tagMissingMedia(ids, tag: "missing-media")
                case "repositionRequest":
                    if let request = try await engine.repositionRequest(ids) {
                        result = ["none": false, "skipped": request.skipped, "first": request.first ?? -1, "last": request.last ?? -1, "random": request.random, "shift": request.shift]
                    } else { result["none"] = true }
                case "reposition":
                    result["count"] = try await engine.reposition(ids, start: input["start"] as! Int, step: input["step"] as! Int, random: input["random"] as! Bool, shift: input["shift"] as! Bool)
                case "templateUse":
                    let use = try await engine.cardTemplateUse(typeID: ids[0], removing: input["ordinals"] as! [Int])
                    result = ["cards": use.cards, "orphaned": use.orphanedNotes, "notes": try await engine.noteCount(typeID: ids[0])]
                case "export":
                    var value = ExportConfiguration(scope: .cards(ids)); value.format = ExportFormat(rawValue: input["format"] as! String)!
                    let request = value.request(outputPath: input["path"] as! String, scope: .cards(ids))
                    result["count"] = try await engine.call(request.method, request.arguments)["val"] as? Int ?? 0
                default: throw DriverFailure.protocolFailure
                }
                try send(["done": true, "result": result])
            } catch { try send(["done": false, "error": String(describing: error)]) }
        }
    }
}

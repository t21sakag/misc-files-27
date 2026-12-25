import Foundation

private func check(_ value: Bool, line: Int = #line) { if !value { fatalError("Failed check in line \(line)") } }

/// Runs the app's engine code against the real backend with damaged collection files.
@main struct CollectionRecoveryEngineSmoke {
    static func main() async throws {
        let manager = FileManager.default
        let root = manager.temporaryDirectory.appendingPathComponent("Recovery-" + UUID().uuidString, isDirectory: true)
        defer { try? manager.removeItem(at: root) }
        let collection = root.appendingPathComponent("collection.anki2"), journal = root.appendingPathComponent("collection.anki2-wal")
        // SQLite may have removed the journal itself. If not, it moves with its collection and comes back with it.
        try manager.createDirectory(at: root, withIntermediateDirectories: true)
        try Data("damaged".utf8).write(to: collection)
        try Data("stale journal".utf8).write(to: journal)
        let moved = try BrokenCollection.setAside(in: root)
        check(!manager.fileExists(atPath: collection.path) && !manager.fileExists(atPath: journal.path))
        check(try! manager.contentsOfDirectory(atPath: BrokenCollection.folder(in: root).path).count == 2)
        try Data("half-written".utf8).write(to: collection)
        try moved.putBack()
        try check(Data(contentsOf: collection) == Data("damaged".utf8) && Data(contentsOf: journal) == Data("stale journal".utf8))
        check(try! manager.contentsOfDirectory(atPath: BrokenCollection.folder(in: root).path).isEmpty)
        try manager.removeItem(at: collection); try manager.removeItem(at: journal)
        func brokenFiles() -> [String] { ((try? manager.contentsOfDirectory(atPath: BrokenCollection.folder(in: root).path)) ?? []).sorted() }
        func kept() -> Int { brokenFiles().filter { $0.hasSuffix(".anki2") }.count }
        func damage() throws { try Data(repeating: 0x41, count: 8192).write(to: collection) }
        func deckNames(_ engine: Engine) async throws -> [String] {
            (try await engine.call("DecksService.GetDeckNames", ["skipEmptyDefault": false, "includeFiltered": true])["entries"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }
        }
        var engine = Engine(root: root, preferredLanguages: ["en"])
        await check(engine.openProblem() == nil)
        var deck = try await engine.call("DecksService.NewDeck")
        deck["name"] = "Kept deck"
        _ = try await engine.call("DecksService.AddDeck", deck)
        try await check(engine.backup())
        let backup = try await engine.backups()[0].url
        try await engine.close()

        // Before this change a restore began with a backup of the damaged collection and stopped there.
        try damage()
        engine = Engine(root: root, preferredLanguages: ["en"])
        await check(engine.openProblem() != nil)
        try await engine.restoreCollection(backup)
        try await check(deckNames(engine).contains("Kept deck"))
        check(kept() == 1)
        try await engine.close()

        // An unusable package leaves the damaged files where they were.
        try damage()
        engine = Engine(root: root, preferredLanguages: ["en"])
        let unusable = root.appendingPathComponent("unusable.colpkg")
        try Data("not a package".utf8).write(to: unusable)
        do { try await engine.restoreCollection(unusable); preconditionFailure("An unusable package was accepted") } catch {}
        try check(Data(contentsOf: collection) == Data(repeating: 0x41, count: 8192))
        check(kept() == 1)
        await check(engine.openProblem() != nil)

        try await engine.replaceBrokenWithNewCollection()
        await check(engine.openProblem() == nil)
        try await check(deckNames(engine) == ["Default"])
        check(kept() == 2)
        // A collection which opens is never replaced.
        _ = try await engine.call("DecksService.AddDeck", deck)
        try await engine.replaceBrokenWithNewCollection()
        try await check(deckNames(engine).contains("Kept deck"))
        try await engine.restoreCollection(backup)
        check(kept() == 2)
        try await engine.close()
        print("PASS: damaged collection restored from a backup or replaced, original files kept, failed restore undone")
    }
}

import Foundation

@main struct ProfileRegistrySmoke {
    static func main() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ankipad-profiles-test-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ProfileRegistryStore(support: folder)
        var registry = try store.load()
        let legacy = try store.root(for: "default")
        try FileManager.default.createDirectory(at: legacy, withIntermediateDirectories: true)
        let original = legacy.appendingPathComponent("collection.anki2")
        try Data("legacy-preserved".utf8).write(to: original)
        registry = try store.adding("Second", to: registry)
        let secondID = registry.profiles.last!.id
        let second = try store.root(for: secondID)
        precondition(!second.path.hasPrefix(legacy.path + "/"))
        try FileManager.default.createDirectory(at: second, withIntermediateDirectories: true)
        try Data("second-preserved".utf8).write(to: second.appendingPathComponent("collection.anki2"))
        registry = try store.renaming(secondID, to: "Renamed", in: registry)
        let renamedRoot = try store.root(for: secondID)
        precondition(renamedRoot == second)
        let legacyBytes = try Data(contentsOf: original)
        precondition(legacyBytes == Data("legacy-preserved".utf8))
        registry = try store.selecting(secondID, in: registry)
        let reloaded = try store.load()
        precondition(reloaded.selectedID == secondID)
        do { _ = try store.deletingInactive(secondID, in: registry); preconditionFailure("Deleted active profile") } catch is ProfileRegistryError {}
        registry = try store.deletingInactive("default", in: registry)
        precondition(!FileManager.default.fileExists(atPath: legacy.path))
        let preserved = try Data(contentsOf: second.appendingPathComponent("collection.anki2"))
        precondition(preserved == Data("second-preserved".utf8))
        do { _ = try store.root(for: "../../private"); preconditionFailure("Accepted path traversal") } catch is ProfileRegistryError {}
        do { _ = try store.adding("renamed", to: registry); preconditionFailure("Accepted duplicate name") } catch is ProfileRegistryError {}
        registry = try store.adding("Rollback", to: registry)
        let rollbackID = registry.profiles.last!.id
        let rollback = try store.root(for: rollbackID)
        try FileManager.default.createDirectory(at: rollback, withIntermediateDirectories: true)
        let sentinel = rollback.appendingPathComponent("sentinel")
        try Data("rollback-preserved".utf8).write(to: sentinel)
        let manifest = try Data(contentsOf: store.file)
        try FileManager.default.removeItem(at: store.file)
        try FileManager.default.createDirectory(at: store.file, withIntermediateDirectories: true)
        do { _ = try store.deletingInactive(rollbackID, in: registry); preconditionFailure("Unexpected save success") } catch {}
        let restored = try Data(contentsOf: sentinel)
        precondition(restored == Data("rollback-preserved".utf8))
        try FileManager.default.removeItem(at: store.file)
        try manifest.write(to: store.file)
        let before = try Data(contentsOf: second.appendingPathComponent("collection.anki2"))
        try Data("broken-json".utf8).write(to: store.file)
        do { _ = try store.load(); preconditionFailure("Silently replaced corrupt registry") } catch is ProfileRegistryError {}
        let after = try Data(contentsOf: second.appendingPathComponent("collection.anki2"))
        precondition(after == before)
        try FileManager.default.removeItem(at: store.file)
        do { _ = try store.load(); preconditionFailure("Replaced missing profile registry") } catch is ProfileRegistryError {}
        try checkSettings()
        print("PASS: actual profile registry + legacy root preservation + persistence + rename + safe deletion + active guard + traversal/duplicate/corruption rejection")
    }
    static func checkSettings() throws {
        let suite = "ankipad-profile-settings-" + UUID().uuidString, defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        func zoom() -> Double? { defaults.object(forKey: "reviewZoom") as? Double }
        defaults.set(1.5, forKey: "reviewZoom"); defaults.set("2", forKey: "appearance"); defaults.set("en", forKey: "appLanguage")
        // The profiles of an earlier version go on with what they shared.
        precondition(!ProfileSettings.adopt("default", existing: ["default", "old"], defaults: defaults) && zoom() == 1.5)
        precondition(ProfileSettings.adopt("old", existing: ["default", "old"], defaults: defaults) && zoom() == 1.5)
        defaults.set(2.0, forKey: "reviewZoom"); defaults.removeObject(forKey: "appearance")
        precondition(!ProfileSettings.adopt("old", existing: ["default", "old"], defaults: defaults) && zoom() == 2.0, "Renaming and adding change nothing")
        // A later profile starts with the default settings, and the language stays.
        precondition(ProfileSettings.adopt("new", existing: ["default", "old", "new"], defaults: defaults) && zoom() == nil && defaults.object(forKey: "appearance") == nil)
        precondition(defaults.string(forKey: "appLanguage") == "en")
        defaults.set(0.5, forKey: "reviewZoom")
        precondition(ProfileSettings.adopt("default", existing: ["default", "old", "new"], defaults: defaults) && zoom() == 1.5 && defaults.string(forKey: "appearance") == "2")
        precondition(ProfileSettings.adopt("old", existing: ["default", "old", "new"], defaults: defaults) && zoom() == 2.0 && defaults.object(forKey: "appearance") == nil)
        ProfileSettings.remove(profileID: "new", defaults: defaults)
        precondition(ProfileSettings.adopt("new", existing: ["default", "old", "new"], defaults: defaults) && zoom() == nil, "Nothing of a deleted profile is left")

        // Every plain name in the application belongs to the profile, or is named here with its reason.
        let shared: Set = ["profileSettingsSeparated"]
        let fields: Set = ["id", "ord", "other", "usn", "mtimeSecs"] // Of decoded data, not settings.
        let expression = try NSRegularExpression(pattern: #"(?:@AppStorage\(|forKey: )"([A-Za-z_][A-Za-z0-9_]*)""#)
        var unknown: Set<String> = []
        let sources = URL(fileURLWithPath: "ios/AnkiPad")
        for file in try FileManager.default.contentsOfDirectory(at: sources, includingPropertiesForKeys: nil) where file.pathExtension == "swift" {
            let text = try String(contentsOf: file, encoding: .utf8)
            for match in expression.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                let name = String(text[Range(match.range(at: 1), in: text)!])
                if !ProfileSettings.names.contains(name), !shared.contains(name), !fields.contains(name) { unknown.insert(name) }
            }
        }
        precondition(unknown.isEmpty, "Settings without a decision about profiles: \(unknown.sorted())")
        precondition(Set(ProfileSettings.names).count == ProfileSettings.names.count)
    }
}

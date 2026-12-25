import Foundation

struct CollectionBackup: Identifiable {
    let url: URL
    let date: Date
    let size: Int64
    var fileName: String { url.lastPathComponent }
    var id: String { fileName }
}
extension Engine {
    func preferences() throws -> [String: Any] { try call("ConfigService.GetPreferences") }
    func savePreferences(_ values: [String: Any]) throws { _ = try call("ConfigService.SetPreferences", values) }
    func backups() throws -> [CollectionBackup] {
        let folder = root.appendingPathComponent("backups", isDirectory: true)
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey])) ?? []
        return urls.filter { $0.pathExtension == "colpkg" }.map { url in
            let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
            return CollectionBackup(url: url, date: values?.contentModificationDate ?? .distantPast, size: Int64(values?.fileSize ?? 0))
        }.sorted { $0.date > $1.date }
    }
    func exportBackup(_ backup: CollectionBackup) throws -> BackupExport {
        try BackupExport.prepare(backup.url, backupFolder: root.appendingPathComponent("backups", isDirectory: true))
    }
    func checkDatabase() async throws -> [String] {
        try backup()
        return try await longCall("CollectionService.CheckDatabase", [:])["problems"] as? [String] ?? []
    }
    func checkMedia() async throws -> [String: Any] { try await longCall("MediaService.CheckMedia", [:]) }
    func trashMedia(_ names: [String]) throws { _ = try call("MediaService.TrashMediaFiles", ["fnames": names]) }
    func restoreMediaTrash() throws { _ = try call("MediaService.RestoreTrash") }
    func emptyMediaTrash() throws { _ = try call("MediaService.EmptyTrash") }
    /// Copies which an open page reads. Nothing here is needed after the page closed.
    nonisolated var stagedImports: URL { root.appendingPathComponent("imports", isDirectory: true) }
    /// At launch no page is open yet, so what is left belongs to an earlier run that was stopped.
    nonisolated func discardStagedImports() { try? FileManager.default.removeItem(at: stagedImports) }
    /// Backs up, then copies the source so the import page owns it until it closes.
    /// The original file name stays visible in the page header.
    func prepareImport(_ url: URL) throws -> URL {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        try backup()
        let folder = stagedImports.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = ExportConfiguration.sanitized(url.deletingPathExtension().lastPathComponent, maximumBytes: 200)
        let local = folder.appendingPathComponent(name + "." + url.pathExtension)
        do { try FileManager.default.copyItem(at: url, to: local) }
        catch { try? FileManager.default.removeItem(at: folder); throw error }
        return local
    }
    /// Imports run detached so the page can show progress and stop them.
    func webImport(_ method: String, input: String) async throws -> String {
        try await longCall("_anki/" + method, ["data": input])["data"] as? String ?? ""
    }
    func stopImport() throws { _ = try call("CollectionService.SetWantsAbort") }
}

import Foundation

/// Moves a collection which cannot be opened out of the way, as upstream does. Nothing is deleted.
struct BrokenCollection {
    private let moves: [(from: URL, to: URL)]
    static func folder(in root: URL) -> URL { root.appendingPathComponent("broken", isDirectory: true) }
    /// The journals belong to the broken file: left behind, they would be applied to the one which replaces it.
    /// Images and sounds stay where they are.
    static func setAside(in root: URL, date: Date = Date()) throws -> BrokenCollection {
        let manager = FileManager.default
        let folder = folder(in: root)
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd-HHmmss"
        let base = "collection-corrupt-" + format.string(from: date)
        var name = base, number = 1
        while manager.fileExists(atPath: folder.appendingPathComponent(name + ".anki2").path) { name = base + "-\(number)"; number += 1 }
        var moved = BrokenCollection(moves: [])
        for suffix in ["", "-wal", "-shm", "-journal"] {
            let source = root.appendingPathComponent("collection.anki2" + suffix)
            guard manager.fileExists(atPath: source.path) else { continue }
            let target = folder.appendingPathComponent(name + ".anki2" + suffix)
            do { try manager.moveItem(at: source, to: target) }
            catch { try? moved.putBack(); throw error }
            moved = BrokenCollection(moves: moved.moves + [(source, target)])
        }
        return moved
    }
    /// After a failed replacement. A half-written new file must not hide the original.
    func putBack() throws {
        let manager = FileManager.default
        guard let main = moves.first else { return }
        for suffix in ["", "-wal", "-shm", "-journal"] { try? manager.removeItem(atPath: main.from.path + suffix) }
        for move in moves { try manager.moveItem(at: move.to, to: move.from) }
    }
}

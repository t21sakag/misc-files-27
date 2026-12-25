import Foundation

/// Retain nonempty fields that do not fit a newly selected note type. They
/// continue to block saving until the editor restores or explicitly clears them.
enum NewNoteFields {
    static func retaining(_ previous: [String], in buffer: [String]) -> [String] {
        var result = buffer
        for index in previous.indices {
            if result.indices.contains(index) { result[index] = previous[index] }
            else { result.append(previous[index]) }
        }
        return result
    }
    static func applying(_ buffer: [String], to defaults: [String]) -> [String] {
        defaults.enumerated().map { index, value in buffer.indices.contains(index) ? buffer[index] : value }
    }
    /// Keeps entered values with their fields after the note type was edited. A field
    /// in the same position with a new name was renamed; other new fields are empty.
    static func following(_ values: [String], from old: [String], to new: [String]) -> [String] {
        new.indices.map { index in
            if let previous = old.firstIndex(of: new[index]) { return values.indices.contains(previous) ? values[previous] : "" }
            return old.indices.contains(index) && !new.contains(old[index]) && values.indices.contains(index) ? values[index] : ""
        }
    }
    static func unmapped(_ buffer: [String], fieldCount: Int) -> [Int] {
        buffer.indices.filter { $0 >= fieldCount && !buffer[$0].isEmpty }
    }
}

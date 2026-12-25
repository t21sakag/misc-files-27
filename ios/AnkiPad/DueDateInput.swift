import Foundation

/// Days accepted by Anki's due date change: "3", "3-7", and "!" to change the interval too.
enum DueDateInput {
    static func normalized(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        return trimmed.range(of: "^[0-9]{1,5}(-[0-9]{1,5})?!?$", options: .regularExpression) == nil ? nil : trimmed
    }
}

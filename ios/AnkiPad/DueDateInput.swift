import Foundation

/// Days accepted by Anki's due date change: "3", "3-7", and "!" to change the interval too.
enum DueDateInput {
    static func normalized(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        guard trimmed.range(of: "^[0-9]{1,5}(-[0-9]{1,5})?!?$", options: .regularExpression) != nil else { return nil }
        let days = trimmed.split(whereSeparator: { "-!".contains($0) }).compactMap { Int($0) }
        return days.count == 2 && days[0] > days[1] ? nil : trimmed
    }
}

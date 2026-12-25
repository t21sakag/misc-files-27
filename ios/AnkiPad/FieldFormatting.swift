import Foundation

/// Text inserted around the selection of a note field, as in AnkiDroid's editor toolbar.
struct FieldWrapper: Codable, Equatable, Identifiable {
    var id = UUID()
    var label: String
    var prefix: String
    var suffix: String
    static func == (left: Self, right: Self) -> Bool { left.label == right.label && left.prefix == right.prefix && left.suffix == right.suffix }
}

enum FieldFormatting {
    static let headings = ["h1", "h2", "h3", "h4", "h5"]
    static let fontSizes = ["xx-small", "x-small", "small", "medium", "large", "x-large", "xx-large"]
    static let math: [FieldWrapper] = [
        FieldWrapper(label: "MathJax", prefix: "\\(", suffix: "\\)"),
        FieldWrapper(label: "MathJax block", prefix: "\\[", suffix: "\\]"),
        FieldWrapper(label: "MathJax chemistry", prefix: "\\( \\ce{", suffix: "} \\)"),
        FieldWrapper(label: "LaTeX", prefix: "[latex]", suffix: "[/latex]"),
        FieldWrapper(label: "LaTeX equation", prefix: "[$]", suffix: "[/$]"),
        FieldWrapper(label: "LaTeX math env.", prefix: "[$$]", suffix: "[/$$]")
    ]
    static func heading(_ tag: String) -> FieldWrapper { FieldWrapper(label: tag, prefix: "<" + tag + ">", suffix: "</" + tag + ">") }
    static func fontSize(_ size: String) -> FieldWrapper { FieldWrapper(label: size, prefix: "<span style=\"font-size:" + size + "\">", suffix: "</span>") }
    static func cloze(_ number: Int) -> FieldWrapper { FieldWrapper(label: "c\(number)", prefix: "{{c\(number)::", suffix: "}}") }

    /// Returns the new text and the range which should stay selected: the wrapped
    /// text, or the position between prefix and suffix.
    static func apply(_ wrapper: FieldWrapper, to text: String, selection: NSRange) -> (text: String, selection: NSRange) {
        let source = text as NSString
        let location = min(max(0, selection.location), source.length)
        let range = NSRange(location: location, length: min(max(0, selection.length), source.length - location))
        let inner = source.substring(with: range)
        return (source.replacingCharacters(in: range, with: wrapper.prefix + inner + wrapper.suffix),
                NSRange(location: location + (wrapper.prefix as NSString).length, length: range.length))
    }
    /// Media takes the place of the selection, and typing continues after it.
    static func replace(_ content: String, in text: String, selection: NSRange) -> (text: String, selection: NSRange) {
        let source = text as NSString
        let location = min(max(0, selection.location), source.length)
        let range = NSRange(location: location, length: min(max(0, selection.length), source.length - location))
        return (source.replacingCharacters(in: range, with: content), NSRange(location: location + (content as NSString).length, length: 0))
    }
    static func highestCloze(in fields: [String]) -> Int {
        guard let pattern = try? NSRegularExpression(pattern: "\\{\\{c(\\d+)::") else { return 0 }
        return fields.flatMap { field -> [Int] in
            pattern.matches(in: field, range: NSRange(location: 0, length: (field as NSString).length)).compactMap { Int((field as NSString).substring(with: $0.range(at: 1))) }
        }.max() ?? 0
    }
    static let customKey = "noteEditorCustomButtons"
    static func customButtons(_ data: Data) -> [FieldWrapper] { (try? JSONDecoder().decode([FieldWrapper].self, from: data)) ?? [] }
    /// Adds a button, or changes one in place. A button which inserts nothing is not kept.
    static func storing(label: String, prefix: String, suffix: String, replacing id: UUID?, in items: [FieldWrapper]) -> [FieldWrapper] {
        guard !prefix.isEmpty || !suffix.isEmpty else { return items }
        var result = items
        if let index = items.firstIndex(where: { $0.id == id }) {
            result[index].label = label.isEmpty ? String(index + 1) : label
            result[index].prefix = prefix; result[index].suffix = suffix
        } else { result.append(FieldWrapper(label: label.isEmpty ? String(items.count + 1) : label, prefix: prefix, suffix: suffix)) }
        return result
    }
    static func encoded(_ buttons: [FieldWrapper]) -> Data { (try? JSONEncoder().encode(buttons)) ?? Data() }
}

/// The keyboard language chosen for a field. AnkiDroid stores it in the same place.
enum FieldLanguageHint {
    private static let key = "ad-hint-locale"
    private static func extra(_ config: [String: Any]) -> [String: Any] {
        guard let encoded = config["other"] as? String, let data = Data(base64Encoded: encoded) else { return [:] }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }
    static func language(_ config: [String: Any]) -> String? { extra(config)[key] as? String }
    static func setting(_ language: String?, in config: [String: Any]) -> [String: Any] {
        var values = extra(config), result = config
        values[key] = language
        if values.isEmpty { result.removeValue(forKey: "other") }
        else if let data = try? JSONSerialization.data(withJSONObject: values, options: .sortedKeys) { result["other"] = data.base64EncodedString() }
        return result
    }
    /// Exact match first, then the same language in another region.
    static func match(_ hint: String, in available: [String]) -> String? {
        func language(_ value: String) -> Substring { value.replacingOccurrences(of: "_", with: "-").lowercased().split(separator: "-").first ?? "" }
        return available.first { $0.caseInsensitiveCompare(hint) == .orderedSame } ?? available.first { language($0) == language(hint) }
    }
}

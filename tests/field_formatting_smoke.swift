import Foundation

@main struct FieldFormattingSmoke {
    static func main() {
        let bold = FieldWrapper(label: "b", prefix: "<b>", suffix: "</b>")
        var result = FieldFormatting.apply(bold, to: "漢字😀と文字", selection: NSRange(location: 2, length: 2)) // The emoji is two UTF-16 units.
        precondition(result.text == "漢字<b>😀</b>と文字" && result.selection == NSRange(location: 5, length: 2))
        result = FieldFormatting.apply(bold, to: "abc", selection: NSRange(location: 3, length: 0))
        precondition(result.text == "abc<b></b>" && result.selection == NSRange(location: 6, length: 0), "The cursor goes between the tags")
        result = FieldFormatting.apply(bold, to: "abc", selection: NSRange(location: 90, length: 5))
        precondition(result.text == "abc<b></b>", "A stale selection must not crash")

        precondition(FieldFormatting.highestCloze(in: ["{{c2::a}} {{c11::b::hint}}", "{{c3::c}}"]) == 11)
        precondition(FieldFormatting.highestCloze(in: ["{{c::a}} c4::", ""]) == 0)
        precondition(FieldFormatting.apply(FieldFormatting.cloze(2), to: "word", selection: NSRange(location: 0, length: 4)).text == "{{c2::word}}")
        precondition(FieldFormatting.math[0].prefix == "\\(" && FieldFormatting.math[0].suffix == "\\)")
        precondition(FieldFormatting.fontSize("x-large").prefix == "<span style=\"font-size:x-large\">")

        let buttons = [FieldWrapper(label: "1", prefix: "<kbd>", suffix: "</kbd>")]
        precondition(FieldFormatting.customButtons(FieldFormatting.encoded(buttons)) == buttons && FieldFormatting.customButtons(Data("x".utf8)).isEmpty)

        // A changed button keeps its place; one which inserts nothing is refused.
        let two = FieldFormatting.storing(label: "", prefix: "<s>", suffix: "</s>", replacing: nil, in: buttons)
        precondition(two.count == 2 && two[1].label == "2")
        let changed = FieldFormatting.storing(label: "key", prefix: "<b>", suffix: "</b>", replacing: two[0].id, in: two)
        precondition(changed.count == 2 && changed[0].id == two[0].id && changed[0].label == "key" && changed[0].prefix == "<b>" && changed[1] == two[1])
        precondition(FieldFormatting.storing(label: "x", prefix: "", suffix: "", replacing: two[0].id, in: two) == two)

        // The language hint keeps unknown data which other Anki versions stored in the field.
        let other = Data("{\"zeta\":1}".utf8).base64EncodedString()
        var config = FieldLanguageHint.setting("ja-JP", in: ["other": other, "fontName": "Arial"])
        precondition(FieldLanguageHint.language(config) == "ja-JP" && config["fontName"] as? String == "Arial")
        config = FieldLanguageHint.setting(nil, in: config)
        precondition(FieldLanguageHint.language(config) == nil && config["other"] as? String == other)
        precondition(FieldLanguageHint.setting(nil, in: FieldLanguageHint.setting("fr", in: [:]))["other"] == nil)
        precondition(FieldLanguageHint.match("ja", in: ["en-US", "ja-JP"]) == "ja-JP" && FieldLanguageHint.match("en-GB", in: ["en-US", "en-GB"]) == "en-GB")
        precondition(FieldLanguageHint.match("de", in: ["en-US"]) == nil)
        let replaced = FieldFormatting.replace("<img src=\"a.png\">", in: "犬🐕と猫", selection: NSRange(location: 1, length: 2))
        precondition(replaced.text == "犬<img src=\"a.png\">と猫" && replaced.selection == NSRange(location: 18, length: 0))
        precondition(FieldFormatting.replace("x", in: "ab", selection: NSRange(location: 9, length: 4)).text == "abx")
        print("PASS: field wrapping, UTF-16 selection, cloze numbers, custom buttons and language hints")
    }
}

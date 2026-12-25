import SwiftUI

struct RepositionView: View {
    let request: RepositionRequest
    let apply: (_ start: Int, _ step: Int, _ random: Bool, _ shift: Bool) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var start: Int?
    @State private var step: Int? = 1
    @State private var random: Bool
    @State private var shift: Bool
    init(request: RepositionRequest, apply: @escaping (_ start: Int, _ step: Int, _ random: Bool, _ shift: Bool) -> Void) {
        self.request = request; self.apply = apply
        _start = State(initialValue: request.first ?? 0)
        _random = State(initialValue: request.random); _shift = State(initialValue: request.shift)
    }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent(AppText.localized("開始位置")) {
                        TextField(AppText.localized("開始位置"), value: $start, format: .number.grouping(.never)).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                            .accessibilityIdentifier("reposition-start")
                    }
                    LabeledContent(AppText.localized("増分")) {
                        TextField(AppText.localized("増分"), value: $step, format: .number.grouping(.never)).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                            .accessibilityIdentifier("reposition-step")
                    }
                } footer: {
                    if let first = request.first, let last = request.last {
                        Text(AppText.localized("新規カードの先頭の位置: \(first)、末尾の位置: \(last)")).accessibilityIdentifier("reposition-range")
                    }
                }
                Section {
                    Toggle(AppText.localized("無作為に並べる"), isOn: $random).accessibilityIdentifier("reposition-random")
                    Toggle(AppText.localized("既存カードを後ろにずらす"), isOn: $shift).accessibilityIdentifier("reposition-shift")
                } footer: {
                    VStack(alignment: .leading) {
                        Text(AppText.localized("選んだ順に番号を付けます。"))
                        if request.skipped > 0 { Text(AppText.localized("新規ではない\(request.skipped)枚は変更しません。")).accessibilityIdentifier("reposition-skipped") }
                    }
                }
            }
            .studyThemeSurface().navigationTitle(AppText.localized("新規カードの順番"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(AppText.localized("キャンセル")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(AppText.localized("適用")) { if let start, let step { dismiss(); apply(start, step, random, shift) } }
                        .disabled(!(0...Int(Int32.max)).contains(start ?? -1) || !(1...1_000_000).contains(step ?? 0)).accessibilityIdentifier("reposition-apply")
                }
            }
        }
    }
}

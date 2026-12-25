import Foundation
#if os(iOS) || ANKIPAD_PARSE_UI
import SwiftUI
#endif

struct ReviewTouchConfiguration: Codable {
    var enabled = false
    var question: [String: ReviewGestureAction] = [:]
    var answer: [String: ReviewGestureAction] = [:]
    /// Upstream's four areas: the diagonals of the card separate them. The
    /// actions are those of the middle zones 1, 3, 5 and 7.
    var diagonal = false
    init() {}
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try values.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        question = try values.decodeIfPresent([String: ReviewGestureAction].self, forKey: .question) ?? [:]
        answer = try values.decodeIfPresent([String: ReviewGestureAction].self, forKey: .answer) ?? [:]
        diagonal = try values.decodeIfPresent(Bool.self, forKey: .diagonal) ?? false
    }
    func action(x: Double, y: Double, revealed: Bool) -> ReviewGestureAction {
        guard enabled, x.isFinite, y.isFinite, (0...1).contains(x), (0...1).contains(y) else { return .none }
        let zone = diagonal ? (x > y ? (y > 1 - x ? 5 : 1) : (y > 1 - x ? 7 : 3)) : min(2, Int(y * 3)) * 3 + min(2, Int(x * 3))
        return (revealed ? answer : question)[String(zone)] ?? .none
    }
    /// Apply a 4-zone layout (top/bottom/left/right) onto the 3×3 touch grid,
    /// leaving the center zone (4) untouched.
    mutating func applyFourZones(top: ReviewGestureAction, bottom: ReviewGestureAction,
                               left: ReviewGestureAction, right: ReviewGestureAction,
                               revealed: Bool) {
        var map = revealed ? answer : question
        for zone in [0, 1, 2] { map[String(zone)] = top }
        for zone in [6, 7, 8] { map[String(zone)] = bottom }
        map["3"] = left
        map["5"] = right
        if revealed { answer = map } else { question = map }
    }
    static func load(_ data: Data? = UserDefaults.standard.data(forKey: "reviewTouchConfiguration")) -> Self {
        guard let data, let value = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return value
    }
}
#if os(iOS) || ANKIPAD_PARSE_UI
struct ReviewTouchSettingsView: View {
    @Binding var configuration: ReviewTouchConfiguration
    @State private var answer = false
    @State private var fourTop: ReviewGestureAction = .none
    @State private var fourBottom: ReviewGestureAction = .none
    @State private var fourLeft: ReviewGestureAction = .none
    @State private var fourRight: ReviewGestureAction = .none
    var body: some View {
        Form {
            Toggle(AppText.localized("タッチ領域を使う"), isOn: $configuration.enabled).accessibilityIdentifier("touch-enabled")
            Picker(AppText.localized("カードの面"), selection: $answer) { Text(AppText.localized("表面")).tag(false); Text(AppText.localized("裏面")).tag(true) }.pickerStyle(.segmented)
            Picker(AppText.localized("領域の分け方"), selection: $configuration.diagonal) {
                Text(AppText.localized("3×3")).tag(false); Text(AppText.localized("対角線で4つ")).tag(true)
            }.accessibilityIdentifier("touch-layout")
            if configuration.diagonal {
                Section(AppText.localized("カードを対角線で4つに分けた領域")) {
                    zonePicker(AppText.localized("上"), zone: 1); zonePicker(AppText.localized("左"), zone: 3)
                    zonePicker(AppText.localized("右"), zone: 5); zonePicker(AppText.localized("下"), zone: 7)
                }
            } else {
            // Start from the zones in use, so changing one side keeps the others.
            Section {
                actionPicker(AppText.localized("上"), selection: $fourTop, id: "touch-4zone-top")
                actionPicker(AppText.localized("下"), selection: $fourBottom, id: "touch-4zone-bottom")
                actionPicker(AppText.localized("左"), selection: $fourLeft, id: "touch-4zone-left")
                actionPicker(AppText.localized("右"), selection: $fourRight, id: "touch-4zone-right")
                Button(AppText.localized("4領域を3×3にまとめて適用")) {
                    configuration.applyFourZones(top: fourTop, bottom: fourBottom, left: fourLeft, right: fourRight, revealed: answer)
                }.accessibilityIdentifier("touch-4zone-apply")
            } header: {
                Text(AppText.localized("4領域のまとめて割り当て"))
            } footer: {
                Text(AppText.localized("上段（0〜2）・下段（6〜8）・左（3）・右（5）へ一括設定します。中央（4）は変更しません。"))
            }
            Section(AppText.localized("カードを3×3に分けた領域")) {
                ForEach(0..<9, id: \.self) { zone in
                    actionPicker([AppText.localized("上・左"), AppText.localized("上・中央"), AppText.localized("上・右"), AppText.localized("中央・左"), AppText.localized("中央"), AppText.localized("中央・右"), AppText.localized("下・左"), AppText.localized("下・中央"), AppText.localized("下・右")][zone], selection: zoneAction(zone), id: "touch-zone-\(zone)")
                }
            }
            }
            Section {
                Text(AppText.localized("リンクや入力欄、ボタンのタップ、文字選択、手書き中は領域操作を行いません。3回タップと区別するため少し待ってから実行します。"))
                Button(AppText.localized("初期設定に戻す")) { configuration = ReviewTouchConfiguration(); loadFourZones() }
            }
        }
        .onAppear { loadFourZones() }
        .onChange(of: answer) { _, _ in loadFourZones() }
        .accessibilityIdentifier("touch-settings-form").studyThemeSurface().navigationTitle(AppText.localized("タッチ領域の割り当て"))
    }
    private func loadFourZones() {
        let zones = answer ? configuration.answer : configuration.question
        fourTop = zones["1"] ?? .none; fourBottom = zones["7"] ?? .none
        fourLeft = zones["3"] ?? .none; fourRight = zones["5"] ?? .none
    }
    private func zoneAction(_ zone: Int) -> Binding<ReviewGestureAction> {
        Binding(get: { (answer ? configuration.answer : configuration.question)[String(zone)] ?? .none },
                set: { if answer { configuration.answer[String(zone)] = $0 } else { configuration.question[String(zone)] = $0 } })
    }
    private func zonePicker(_ title: String, zone: Int) -> some View { actionPicker(title, selection: zoneAction(zone), id: "touch-diagonal-\(zone)") }
    private func actionPicker(_ title: String, selection: Binding<ReviewGestureAction>, id: String) -> some View {
        Picker(title, selection: selection) {
            ForEach(ReviewGestureAction.allCases) { action in Text(action.title).tag(action) }
        }.accessibilityIdentifier(id)
    }
}

#endif

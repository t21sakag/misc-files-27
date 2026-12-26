import Foundation
#if os(iOS) || ANKIPAD_PARSE_UI
import SwiftUI
#endif

enum ReviewGestureAction: String, Codable, CaseIterable, Identifiable {
    case none, flipOrGood, flipOrAgain, showAnswer, again, hard, good, easy
    case replay, recordVoice, replayVoice, saveVoice, selectTTS, undo, redo, mark, edit, add, tags, setDue, resetProgress, cardInfo, previousCardInfo, deckOptions, browse, statistics, deleteNote, bury, buryNote, suspend, suspendNote
    case whiteboard, whiteboardVisibility, eraser, whiteboardStylusOnly, undoWhiteboard, redoWhiteboard, clearWhiteboard, saveWhiteboard, penColor, autoAdvance, pageUp, pageDown, exitStudy, hint, allHints
    case flag0, flag1, flag2, flag3, flag4, flag5, flag6, flag7
    case user1, user2, user3, user4, user5, user6, user7, user8, user9
    var id: String { rawValue }
    var title: String {
        if rawValue.hasPrefix("user") { return AppText.localized("ユーザー操作 ") + String(rawValue.dropFirst(4)) }
        if rawValue.hasPrefix("flag") { return rawValue == "flag0" ? AppText.localized("フラグを外す") : AppText.localized("フラグ ") + String(rawValue.dropFirst(4)) }
        return ["none": AppText.localized("何もしない"), "flipOrGood": AppText.localized("解答表示 / 普通"), "flipOrAgain": AppText.localized("解答表示 / もう一度"),
            "showAnswer": AppText.localized("解答を表示"), "again": AppText.localized("もう一度"), "hard": AppText.localized("難しい"), "good": AppText.localized("普通"), "easy": AppText.localized("簡単"),
            "replay": AppText.localized("音声を再生"), "recordVoice": AppText.localized("自分の声を録音"), "replayVoice": AppText.localized("自分の声を再生・一時停止"), "saveVoice": AppText.localized("録音を停止して保持"), "selectTTS": AppText.localized("読み上げ音声を選択"), "undo": AppText.localized("取り消す"), "redo": AppText.localized("やり直す"), "mark": AppText.localized("マークを切り替え"),
            "edit": AppText.localized("ノートを編集"), "add": AppText.localized("ノートを追加"), "tags": AppText.localized("タグを編集"), "setDue": AppText.localized("期日を変更"), "resetProgress": AppText.localized("新規カードに戻す"), "cardInfo": AppText.localized("カード情報"), "previousCardInfo": AppText.localized("前のカードの情報"), "deckOptions": AppText.localized("デッキオプション"), "browse": AppText.localized("カードブラウザー"), "statistics": AppText.localized("統計"), "deleteNote": AppText.localized("ノートを削除"), "bury": AppText.localized("今日は表示しない"), "buryNote": AppText.localized("関連カードを今日は表示しない"), "suspend": AppText.localized("保留"), "suspendNote": AppText.localized("関連カードを保留"),
            "whiteboard": AppText.localized("手書きを切り替え"), "whiteboardVisibility": AppText.localized("手書きの表示を切り替え"), "eraser": AppText.localized("消しゴムを切り替え"), "whiteboardStylusOnly": AppText.localized("Apple Pencilのみで描く"), "undoWhiteboard": AppText.localized("手書きを取り消す"), "redoWhiteboard": AppText.localized("手書きをやり直す"), "clearWhiteboard": AppText.localized("手書きを消去"), "saveWhiteboard": AppText.localized("手書きを画像で保存"), "penColor": AppText.localized("ペンの色を変更"),
            "autoAdvance": AppText.localized("自動進行を切り替え"), "pageUp": AppText.localized("ページを上へスクロール"), "pageDown": AppText.localized("ページを下へスクロール"), "exitStudy": AppText.localized("学習を終了"), "hint": AppText.localized("次のヒントを表示"), "allHints": AppText.localized("すべてのヒントを表示")][rawValue] ?? rawValue
    }
}
struct ReviewGestureConfiguration: Codable {
    var left: ReviewGestureAction = .flipOrGood
    var right: ReviewGestureAction = .flipOrAgain
    var up: ReviewGestureAction = .none
    var down: ReviewGestureAction = .none
    var distance: Double = 60
    /// Other actions for the shown answer. Without them, both sides use the ones above.
    var answer: [String: ReviewGestureAction]?
    var minimumDistance: Double { distance.isFinite ? min(180, max(20, distance)) : 60 }
    static func load(_ data: Data? = UserDefaults.standard.data(forKey: "reviewGestureConfiguration")) -> Self {
        guard let data, let config = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return config
    }
    /// As upstream, these would compete with the swipe which opens the navigation.
    var takesNavigationSwipe: Bool {
        [up, down, right].contains { $0 != .none } || ["up", "down", "right"].contains { answer?[$0].map { $0 != .none } ?? false }
    }
    static let directions: [(key: String, action: WritableKeyPath<Self, ReviewGestureAction>)] = [("left", \.left), ("right", \.right), ("up", \.up), ("down", \.down)]
    var separatesAnswer: Bool {
        get { answer != nil }
        set {
            guard newValue != separatesAnswer else { return }
            answer = newValue ? Dictionary(uniqueKeysWithValues: Self.directions.map { ($0.key, self[keyPath: $0.action]) }) : nil
        }
    }
    func action(x: Double, y: Double, revealed: Bool = false) -> ReviewGestureAction {
        guard max(abs(x), abs(y)) >= minimumDistance else { return .none }
        let index: Int
        if abs(x) > abs(y) * 1.5 { index = x < 0 ? 0 : 1 }
        else if abs(y) > abs(x) * 1.5 { index = y < 0 ? 2 : 3 }
        else { return .none }
        let direction = Self.directions[index], usual = self[keyPath: direction.action]
        return revealed ? answer?[direction.key] ?? usual : usual
    }
}
#if os(iOS) || ANKIPAD_PARSE_UI
struct ReviewGestureSettingsView: View {
    @Binding var configuration: ReviewGestureConfiguration
    var body: some View {
        Form {
            Section(AppText.localized("スワイプ操作")) {
                actionPicker(AppText.localized("左"), value: $configuration.left)
                actionPicker(AppText.localized("右"), value: $configuration.right)
                actionPicker(AppText.localized("上"), value: $configuration.up)
                actionPicker(AppText.localized("下"), value: $configuration.down)
                Toggle(AppText.localized("裏面では別の操作にする"), isOn: $configuration.separatesAnswer).accessibilityIdentifier("swipe-separate-answer")
            }
            if configuration.separatesAnswer {
                Section(AppText.localized("裏面のスワイプ操作")) {
                    actionPicker(AppText.localized("左"), value: answerAction(0)).accessibilityIdentifier("swipe-answer-left")
                    actionPicker(AppText.localized("右"), value: answerAction(1)).accessibilityIdentifier("swipe-answer-right")
                    actionPicker(AppText.localized("上"), value: answerAction(2)).accessibilityIdentifier("swipe-answer-up")
                    actionPicker(AppText.localized("下"), value: answerAction(3)).accessibilityIdentifier("swipe-answer-down")
                }
            }
            Section(AppText.localized("スワイプの距離")) {
                Text(AppText.localized("\(Int(configuration.minimumDistance))ポイント"))
                Slider(value: $configuration.distance, in: 20...180, step: 10)
            }
            Section {
                Text(AppText.localized("手書き中はスワイプ操作を停止します（Apple Pencilのみで描く設定の場合を除く）。解答表示前に評価の操作をすると、先に解答を表示します。画面を3回タップすると全画面表示を解除できます。"))
                Button(AppText.localized("初期設定に戻す")) { configuration = ReviewGestureConfiguration() }
            }
        }.studyThemeSurface().navigationTitle(AppText.localized("スワイプの割り当て"))
    }
    private func answerAction(_ index: Int) -> Binding<ReviewGestureAction> {
        let direction = ReviewGestureConfiguration.directions[index]
        return Binding(get: { configuration.answer?[direction.key] ?? configuration[keyPath: direction.action] }, set: { configuration.answer?[direction.key] = $0 })
    }
    private func actionPicker(_ title: String, value: Binding<ReviewGestureAction>) -> some View {
        Picker(title, selection: value) { ForEach(ReviewGestureAction.allCases) { Text($0.title).tag($0) } }
    }
}

#endif

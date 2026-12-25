import Foundation
#if os(iOS) || ANKIPAD_PARSE_UI
import SwiftUI
#endif

enum ReviewGamepadButton: String, CaseIterable, Identifiable {
    case a, b, x, y, up, down, left, right, leftShoulder, rightShoulder, leftTrigger, rightTrigger
    case menu, options, leftStick, rightStick
    case leftStickUp, leftStickDown, leftStickLeft, leftStickRight, rightStickUp, rightStickDown, rightStickLeft, rightStickRight
    var id: String { rawValue }
    private var added: String? {
        switch self {
        case .menu: AppText.localized("メニュー（START）"); case .options: AppText.localized("オプション（SELECT）")
        case .leftStick: AppText.localized("左スティックを押す"); case .rightStick: AppText.localized("右スティックを押す")
        case .leftStickUp: AppText.localized("左スティック 上"); case .leftStickDown: AppText.localized("左スティック 下")
        case .leftStickLeft: AppText.localized("左スティック 左"); case .leftStickRight: AppText.localized("左スティック 右")
        case .rightStickUp: AppText.localized("右スティック 上"); case .rightStickDown: AppText.localized("右スティック 下")
        case .rightStickLeft: AppText.localized("右スティック 左"); case .rightStickRight: AppText.localized("右スティック 右")
        default: nil
        }
    }
    var title: String {
        added ?? ["a": AppText.localized("A / 下"), "b": AppText.localized("B / 右"), "x": AppText.localized("X / 左"), "y": AppText.localized("Y / 上"), "up": AppText.localized("方向キー 上"), "down": AppText.localized("方向キー 下"),
         "left": AppText.localized("方向キー 左"), "right": AppText.localized("方向キー 右"), "leftShoulder": "L1", "rightShoulder": "R1", "leftTrigger": "L2", "rightTrigger": "R2"][rawValue] ?? rawValue
    }
    var defaultAction: ReviewGestureAction {
        switch self {
        // AnkiDroid's layout (ViewerCommand): Y again, X hard, B good, A easy.
        case .a: .easy; case .b: .flipOrGood; case .x: .hard; case .y: .again
        case .leftShoulder: .undo; case .rightShoulder: .replay
        default: .none
        }
    }
}
/// A stick counts as pressed once per push, as upstream; it must come back before it counts again.
struct StickPress {
    private var held = false
    mutating func pushed(_ value: Float) -> Bool {
        if held { held = value > 0.3; return false }
        held = value >= 0.6
        return held
    }
}
struct ReviewGamepadConfiguration: Codable {
    var enabled = false
    var actions: [String: ReviewGestureAction] = [:]
    /// Optional so that configurations saved by earlier builds still decode.
    var preview: [String: PreviewAction]?
    private var layout: Int? = 2
    /// Buttons which do something else while the answer is shown.
    var answer: [String: ReviewGestureAction]?
    func action(for button: ReviewGamepadButton) -> ReviewGestureAction { actions[button.rawValue] ?? button.defaultAction }
    func action(for button: ReviewGamepadButton, revealed: Bool) -> ReviewGestureAction { (revealed ? answer?[button.rawValue] : nil) ?? action(for: button) }
    /// As upstream, only the pad's left and right are assigned at first.
    func previewAction(for button: ReviewGamepadButton) -> PreviewAction {
        preview?[button.rawValue] ?? (button == .left ? .previousCard : button == .right ? .nextCard : .none)
    }
    static func load(_ data: Data? = UserDefaults.standard.data(forKey: "reviewGamepadConfiguration")) -> Self {
        guard let data, var value = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        if value.layout == nil {
            // Saved before the defaults followed AnkiDroid: keep the buttons this player already uses.
            let previous: [ReviewGamepadButton: ReviewGestureAction] = [.a: .flipOrGood, .b: .flipOrAgain, .y: .easy]
            for (button, action) in previous where value.actions[button.rawValue] == nil { value.actions[button.rawValue] = action }
            value.layout = 2
        }
        return value
    }
}
#if os(iOS) || ANKIPAD_PARSE_UI
struct ReviewGamepadSettingsView: View {
    @Binding var configuration: ReviewGamepadConfiguration
    var body: some View {
        Form {
            Toggle(AppText.localized("ゲームパッドで学習"), isOn: $configuration.enabled)
            Section(AppText.localized("ボタンの割り当て")) {
                ForEach(ReviewGamepadButton.allCases) { button in
                    Picker(button.title, selection: Binding(get: { configuration.action(for: button) }, set: { configuration.actions[button.rawValue] = $0 })) {
                        ForEach(ReviewGestureAction.allCases) { action in Text(action.title).tag(action) }
                    }
                }
            }
            Section {
                ForEach(ReviewGamepadButton.allCases) { button in
                    Picker(button.title, selection: Binding(get: { configuration.answer?[button.rawValue] }, set: { action in
                        var answer = configuration.answer ?? [:]
                        answer[button.rawValue] = action
                        configuration.answer = answer.isEmpty ? nil : answer
                    })) {
                        Text(AppText.localized("表面と同じ")).tag(ReviewGestureAction?.none)
                        ForEach(ReviewGestureAction.allCases) { action in Text(action.title).tag(ReviewGestureAction?.some(action)) }
                    }.accessibilityIdentifier("gamepad-answer-" + button.rawValue)
                }
            } header: { Text(AppText.localized("裏面だけの割り当て")) }
            Section(AppText.localized("プレビューのボタン割り当て")) {
                ForEach(ReviewGamepadButton.allCases) { button in
                    Picker(button.title, selection: Binding(get: { configuration.previewAction(for: button) }, set: { configuration.preview = (configuration.preview ?? [:]).merging([button.rawValue: $0]) { $1 } })) {
                        ForEach(PreviewAction.allCases) { action in Text(action.title).tag(action) }
                    }
                }
            }
            Section {
                Text(AppText.localized("iPadの設定で接続した対応コントローラーを使います。機種によってボタンの名前が異なります。"))
                Button(AppText.localized("初期設定に戻す")) { configuration = ReviewGamepadConfiguration() }
            }
        }.studyThemeSurface().navigationTitle(AppText.localized("ゲームパッドの割り当て"))
    }
}

#endif

import Foundation
#if os(iOS) || ANKIPAD_PARSE_UI
import SwiftUI
#endif

/// Taps on the whole card, whichever area they hit, and shaking the iPad. Upstream assigns nothing to them at first.
enum ReviewCardGesture: String, CaseIterable, Identifiable {
    case doubleTap, twoFingerTap, threeFingerTap, fourFingerTap, shake
    var id: String { rawValue }
    var fingers: Int {
        switch self { case .doubleTap: 1; case .twoFingerTap: 2; case .threeFingerTap: 3; case .fourFingerTap: 4; case .shake: 0 }
    }
    var title: String {
        switch self {
        case .doubleTap: AppText.localized("ダブルタップ")
        case .twoFingerTap: AppText.localized("2本指でタップ")
        case .threeFingerTap: AppText.localized("3本指でタップ")
        case .fourFingerTap: AppText.localized("4本指でタップ")
        case .shake: AppText.localized("iPadを振る")
        }
    }
}

struct ReviewTouchConfiguration: Codable {
    var enabled = false
    var question: [String: ReviewGestureAction] = [:]
    var answer: [String: ReviewGestureAction] = [:]
    /// Upstream's four areas: the diagonals of the card separate them. The
    /// actions are those of the middle zones 1, 3, 5 and 7.
    var diagonal = false
    /// What the gestures do while the whiteboard is shown, before those of the card.
    var whiteboard: [String: ReviewGestureAction] = [:]
    static let whiteboardGestures: [ReviewCardGesture] = [.twoFingerTap, .threeFingerTap, .fourFingerTap, .shake]
    static let whiteboardActions: [ReviewGestureAction] = [.none, .eraser, .clearWhiteboard, .undoWhiteboard, .redoWhiteboard]
    init() {}
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try values.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        question = try values.decodeIfPresent([String: ReviewGestureAction].self, forKey: .question) ?? [:]
        answer = try values.decodeIfPresent([String: ReviewGestureAction].self, forKey: .answer) ?? [:]
        diagonal = try values.decodeIfPresent(Bool.self, forKey: .diagonal) ?? false
        whiteboard = try values.decodeIfPresent([String: ReviewGestureAction].self, forKey: .whiteboard) ?? [:]
    }
    func action(x: Double, y: Double, revealed: Bool) -> ReviewGestureAction {
        guard enabled, x.isFinite, y.isFinite, (0...1).contains(x), (0...1).contains(y) else { return .none }
        let zone = diagonal ? (x > y ? (y > 1 - x ? 5 : 1) : (y > 1 - x ? 7 : 3)) : min(2, Int(y * 3)) * 3 + min(2, Int(x * 3))
        return (revealed ? answer : question)[String(zone)] ?? .none
    }
    /// As upstream, a gesture without an action for the whiteboard keeps the one of the card.
    func action(for gesture: ReviewCardGesture, revealed: Bool, drawing: Bool) -> ReviewGestureAction {
        guard enabled else { return .none }
        if drawing, let action = whiteboard[gesture.rawValue], action != .none { return action }
        return (revealed ? answer : question)[gesture.rawValue] ?? .none
    }
    /// Whether the gesture does something on either side.
    func uses(_ gesture: ReviewCardGesture, drawing: Bool) -> Bool {
        [false, true].contains { action(for: gesture, revealed: $0, drawing: drawing) != .none }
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
/// Tells shaking from other movement as upstream does (Seismic at medium sensitivity): most of the
/// samples of the last half second must be well above gravity. One shake counts once.
struct ShakeRecognizer {
    /// Upstream found that a shorter pause counts one shake twice.
    static let pause: TimeInterval = 0.8
    private var samples: [(time: TimeInterval, strong: Bool)] = []
    private var last = -TimeInterval.infinity
    /// `metersPerSecondSquared` includes gravity.
    mutating func shaken(metersPerSecondSquared: Double, at time: TimeInterval) -> Bool {
        while samples.count >= 4, let first = samples.first, time - 0.5 > first.time { samples.removeFirst() }
        samples.append((time, metersPerSecondSquared > 13))
        guard let first = samples.first, time - first.time >= 0.25,
              samples.filter(\.strong).count >= samples.count / 2 + samples.count / 4 else { return false }
        samples = []
        guard time - last >= Self.pause else { return false }
        last = time
        return true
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
            Toggle(AppText.localized("タッチ操作を使う"), isOn: $configuration.enabled).accessibilityIdentifier("touch-enabled")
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
                    actionPicker([AppText.localized("上・左"), AppText.localized("上・中央"), AppText.localized("上・右"), AppText.localized("中央・左"), AppText.localized("中央"), AppText.localized("中央・右"), AppText.localized("下・左"), AppText.localized("下・中央"), AppText.localized("下・右")][zone], selection: action(String(zone)), id: "touch-zone-\(zone)")
                }
            }
            }
            Section(AppText.localized("カード全体の操作")) {
                ForEach(ReviewCardGesture.allCases) { gesture in
                    actionPicker(gesture.title, selection: action(gesture.rawValue), id: "touch-" + gesture.rawValue)
                }
            }
            Section {
                ForEach(ReviewTouchConfiguration.whiteboardGestures) { gesture in
                    actionPicker(gesture.title, selection: Binding(get: { configuration.whiteboard[gesture.rawValue] ?? .none },
                                                                   set: { configuration.whiteboard[gesture.rawValue] = $0 }),
                                 id: "touch-whiteboard-" + gesture.rawValue, actions: ReviewTouchConfiguration.whiteboardActions)
                }
            } header: {
                Text(AppText.localized("手書き中の操作"))
            } footer: {
                Text(AppText.localized("手書きを表示している間は、カード全体の操作より先に使います。表面と裏面で共通です。指で描く設定のときは、2本指のドラッグでカードをスクロールできます。"))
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
    private func action(_ input: String) -> Binding<ReviewGestureAction> {
        Binding(get: { (answer ? configuration.answer : configuration.question)[input] ?? .none },
                set: { if answer { configuration.answer[input] = $0 } else { configuration.question[input] = $0 } })
    }
    private func zonePicker(_ title: String, zone: Int) -> some View { actionPicker(title, selection: action(String(zone)), id: "touch-diagonal-\(zone)") }
    private func actionPicker(_ title: String, selection: Binding<ReviewGestureAction>, id: String,
                              actions: [ReviewGestureAction] = ReviewGestureAction.allCases) -> some View {
        Picker(title, selection: selection) {
            ForEach(actions) { action in Text(action.title).tag(action) }
        }.accessibilityIdentifier(id)
    }
}

#endif

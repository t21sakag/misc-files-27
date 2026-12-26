import Foundation
#if os(iOS) || ANKIPAD_PARSE_UI
import SwiftUI
#endif

enum ReviewKey: String, CaseIterable, Identifiable {
    case space, enter, one, two, three, four, r, e, a, t, z, shiftZ, w, v, shiftV, shiftS, star
    case control1, control2, control3, control4, control5, control6, control7
    case controlZ, controlShiftZ, minus, equals, at, exclamation, f5, h, g, shiftA, controlAltI, controlAltN, pageUp, pageDown, b, u, d
    var id: String { rawValue }
    var title: String {
        switch self {
        case .space: "Space"; case .enter: "Return"
        case .one: "1"; case .two: "2"; case .three: "3"; case .four: "4"
        case .shiftZ: "Shift＋Z"; case .shiftV: "Shift＋V"; case .shiftS: "Shift＋S"; case .star: "*"
        case .controlZ: "Ctrl＋Z"; case .controlShiftZ: "Ctrl＋Shift＋Z"; case .controlAltI: "Ctrl＋Option＋I"; case .controlAltN: "Ctrl＋Option＋N"; case .shiftA: "Shift＋A"
        case .minus: "-"; case .equals: "="; case .at: "@"; case .exclamation: "!"
        case .pageUp: "Page Up"; case .pageDown: "Page Down"
        default: rawValue.hasPrefix("control") ? "Ctrl＋" + String(rawValue.suffix(1)) : rawValue.uppercased()
        }
    }
    #if os(iOS) || ANKIPAD_PARSE_UI
    var shortcut: KeyboardShortcut {
        switch self {
        case .space: KeyboardShortcut(.space, modifiers: [])
        case .enter: KeyboardShortcut(.return, modifiers: [])
        case .one: KeyboardShortcut("1", modifiers: [])
        case .two: KeyboardShortcut("2", modifiers: [])
        case .three: KeyboardShortcut("3", modifiers: [])
        case .four: KeyboardShortcut("4", modifiers: [])
        case .shiftZ: KeyboardShortcut("z", modifiers: .shift)
        case .shiftV: KeyboardShortcut("v", modifiers: .shift)
        case .shiftS: KeyboardShortcut("s", modifiers: .shift)
        case .star: KeyboardShortcut("*", modifiers: [])
        case .controlZ: KeyboardShortcut("z", modifiers: .control)
        case .controlShiftZ: KeyboardShortcut("z", modifiers: [.control, .shift])
        case .controlAltI: KeyboardShortcut("i", modifiers: [.control, .option])
        case .controlAltN: KeyboardShortcut("n", modifiers: [.control, .option])
        case .shiftA: KeyboardShortcut("a", modifiers: .shift)
        case .minus: KeyboardShortcut("-", modifiers: [])
        case .equals: KeyboardShortcut("=", modifiers: [])
        case .at: KeyboardShortcut("@", modifiers: [])
        case .exclamation: KeyboardShortcut("!", modifiers: [])
        case .f5: KeyboardShortcut(KeyEquivalent("\u{F708}"), modifiers: []) // NSF5FunctionKey
        case .pageUp: KeyboardShortcut(.pageUp, modifiers: [])
        case .pageDown: KeyboardShortcut(.pageDown, modifiers: [])
        default: KeyboardShortcut(KeyEquivalent(Character(String(rawValue.suffix(1)))), modifiers: rawValue.hasPrefix("control") ? .control : [])
        }
    }
    #endif
    /// Symbols which need Shift on many layouts are also registered with it.
    var isShiftedSymbol: Bool { [.star, .at, .exclamation, .equals].contains(self) }
    var defaultAction: ReviewGestureAction {
        switch self {
        case .space, .enter: .flipOrGood
        case .one: .again; case .two: .hard; case .three: .good; case .four: .easy
        case .r: .replay; case .e: .edit; case .a: .add; case .t: .tags
        case .z: .undo; case .shiftZ: .redo; case .w: .whiteboard; case .v: .replayVoice; case .shiftV: .recordVoice; case .shiftS: .saveVoice; case .star: .mark
        case .control1: .flag1; case .control2: .flag2; case .control3: .flag3; case .control4: .flag4
        case .control5: .flag5; case .control6: .flag6; case .control7: .flag7
        case .controlZ: .undo; case .controlShiftZ: .redo; case .controlAltI: .previousCardInfo; case .controlAltN: .resetProgress
        case .minus: .bury; case .equals: .buryNote; case .at: .suspend; case .exclamation: .suspendNote
        case .f5: .replay; case .h: .hint; case .g: .allHints; case .shiftA: .autoAdvance
        case .pageUp: .pageUp; case .pageDown: .pageDown
        case .b: .browse
        case .u, .d: .none
        }
    }
}
/// Keys without a character of their own.
enum NamedReviewKey: String, Codable, CaseIterable, Identifiable {
    case space, enter, upArrow, downArrow, leftArrow, rightArrow, tab, escape, delete, forwardDelete, home, end, pageUp, pageDown
    case f1, f2, f3, f4, f5, f6, f7, f8, f9, f10, f11, f12
    var id: String { rawValue }
    var title: String {
        switch self {
        case .space: "Space"; case .enter: "Return"; case .forwardDelete: AppText.localized("前方削除")
        case .upArrow: "↑"; case .downArrow: "↓"; case .leftArrow: "←"; case .rightArrow: "→"
        case .tab: "Tab"; case .escape: "Esc"; case .delete: "Delete"; case .home: "Home"; case .end: "End"
        case .pageUp: "Page Up"; case .pageDown: "Page Down"
        default: rawValue.uppercased()
        }
    }
    /// The other keys move or edit the text of a typed answer.
    var worksWhileTyping: Bool { functionNumber != nil || [.enter, .escape, .pageUp, .pageDown].contains(self) }
    var functionNumber: Int? { rawValue.hasPrefix("f") ? Int(rawValue.dropFirst()) : nil }
    #if os(iOS) || ANKIPAD_PARSE_UI
    var equivalent: KeyEquivalent {
        switch self {
        case .space: .space; case .enter: .return; case .forwardDelete: .deleteForward
        case .upArrow: .upArrow; case .downArrow: .downArrow; case .leftArrow: .leftArrow; case .rightArrow: .rightArrow
        case .tab: .tab; case .escape: .escape; case .delete: .delete; case .home: .home; case .end: .end
        case .pageUp: .pageUp; case .pageDown: .pageDown
        default: KeyEquivalent(Character(UnicodeScalar(UInt16(0xF703 + (functionNumber ?? 1))) ?? " ")) // NSF1FunctionKey is 0xF704
        }
    }
    #endif
}
/// The side of the card on which an added key works.
enum ReviewKeySide: String, Codable, CaseIterable, Identifiable {
    case both, question, answer
    var id: String { rawValue }
    var title: String {
        switch self {
        case .both: AppText.localized("両面"); case .question: AppText.localized("表面のみ"); case .answer: AppText.localized("裏面のみ")
        }
    }
    func covers(revealed: Bool) -> Bool { self == .both || (self == .answer) == revealed }
}
/// One shortcut can be used once per screen, so what it does on each side is collected first.
/// Added keys come before the fixed ones, and only on the sides they cover.
struct SidedAction<Shortcut: Hashable, Action> {
    let id: String
    let shortcut: Shortcut
    let worksWhileTyping: Bool
    private(set) var question: Action?
    private(set) var answer: Action?
    func action(revealed: Bool) -> Action? { revealed ? answer : question }
    static func collect(_ entries: [(id: String, shortcut: Shortcut, side: ReviewKeySide, action: Action, typing: Bool)]) -> [Self] {
        var order: [Shortcut] = [], result: [Shortcut: Self] = [:]
        for entry in entries {
            if result[entry.shortcut] == nil {
                order.append(entry.shortcut)
                result[entry.shortcut] = Self(id: entry.id, shortcut: entry.shortcut, worksWhileTyping: entry.typing)
            }
            if entry.side.covers(revealed: false), result[entry.shortcut]?.question == nil { result[entry.shortcut]?.question = entry.action }
            if entry.side.covers(revealed: true), result[entry.shortcut]?.answer == nil { result[entry.shortcut]?.answer = entry.action }
        }
        return order.compactMap { result[$0] }
    }
    private init(id: String, shortcut: Shortcut, worksWhileTyping: Bool) { self.id = id; self.shortcut = shortcut; self.worksWhileTyping = worksWhileTyping }
}
/// A key which is not in the fixed list, entered in settings.
struct CustomReviewKey<Action: Codable & Equatable>: Codable, Equatable, Identifiable {
    var id = UUID()
    var character: String
    /// Used instead of the character; absent in settings saved by earlier builds.
    var named: NamedReviewKey?
    var control = false
    var option = false
    var shift = false
    var command = false
    var action: Action
    /// Absent for both sides, and in settings saved by earlier builds.
    var side: ReviewKeySide?
    var isValid: Bool { named != nil || character.count == 1 && !character.unicodeScalars.contains { CharacterSet.whitespacesAndNewlines.contains($0) } }
    var title: String {
        (control ? "Ctrl＋" : "") + (option ? "Option＋" : "") + (shift ? "Shift＋" : "") + (command ? "Command＋" : "") + (named?.title ?? character.uppercased())
    }
    var worksWhileTyping: Bool { control || option || command || named?.worksWhileTyping == true }
    #if os(iOS) || ANKIPAD_PARSE_UI
    var shortcut: KeyboardShortcut {
        var modifiers: EventModifiers = []
        if control { modifiers.insert(.control) }
        if option { modifiers.insert(.option) }
        if shift { modifiers.insert(.shift) }
        if command { modifiers.insert(.command) }
        return KeyboardShortcut(named?.equivalent ?? KeyEquivalent(Character(character.lowercased())), modifiers: modifiers)
    }
    #endif
}
struct ReviewKeyboardConfiguration: Codable, Equatable {
    var actions: [String: ReviewGestureAction] = [:]
    /// Optional so that configurations saved by earlier builds still decode.
    var custom: [CustomReviewKey<ReviewGestureAction>]?
    #if os(iOS) || ANKIPAD_PARSE_UI
    typealias KeyBinding = SidedAction<KeyboardShortcut, ReviewGestureAction>
    var bindings: [KeyBinding] {
        var entries = (custom ?? []).filter(\.isValid).map {
            (id: $0.id.uuidString, shortcut: $0.shortcut, side: $0.side ?? .both, action: $0.action, typing: $0.worksWhileTyping)
        }
        for key in ReviewKey.allCases {
            let typing = key == .enter || key.rawValue.hasPrefix("control") || [.f5, .pageUp, .pageDown].contains(key)
            entries.append((id: key.rawValue, shortcut: key.shortcut, side: .both, action: action(for: key), typing: typing))
            if key.isShiftedSymbol {
                entries.append((id: key.rawValue + "-shift", shortcut: KeyboardShortcut(key.shortcut.key, modifiers: .shift), side: .both, action: action(for: key), typing: false))
            }
        }
        return KeyBinding.collect(entries)
    }
    #endif
    func action(for key: ReviewKey) -> ReviewGestureAction { actions[key.rawValue] ?? key.defaultAction }
    static func load(_ data: Data? = UserDefaults.standard.data(forKey: "reviewKeyboardConfiguration")) -> Self {
        guard let data, let value = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return value
    }
}

enum PreviewAction: String, Codable, CaseIterable, Identifiable {
    case none, previousCard, nextCard, toggleSide, backSideOnly, edit, replay, mark
    case flag0, flag1, flag2, flag3, flag4, flag5, flag6, flag7
    var id: String { rawValue }
    var title: String {
        if rawValue.hasPrefix("flag") {
            return rawValue == "flag0" ? AppText.localized("フラグを外す") : AppText.localized("フラグ ") + String(rawValue.dropFirst(4))
        }
        return [
            "none": AppText.localized("何もしない"),
            "previousCard": AppText.localized("前のカード"),
            "nextCard": AppText.localized("次のカード"),
            "toggleSide": AppText.localized("表裏を切り替え"),
            "backSideOnly": AppText.localized("裏面のみを切り替え"),
            "edit": AppText.localized("ノートを編集"),
            "replay": AppText.localized("音声を再生"),
            "mark": AppText.localized("マークを切り替え")
        ][rawValue] ?? rawValue
    }
}

enum PreviewKey: String, Codable, CaseIterable, Identifiable {
    case leftArrow, rightArrow, space, enter, b, e, r, star
    case control0, control1, control2, control3, control4, control5, control6, control7
    var id: String { rawValue }
    var title: String {
        switch self {
        case .leftArrow: "←"
        case .rightArrow: "→"
        case .space: "Space"
        case .enter: "Return"
        case .star: "*"
        default:
            rawValue.hasPrefix("control") ? "Ctrl＋" + String(rawValue.suffix(1)) : rawValue.uppercased()
        }
    }
    #if os(iOS) || ANKIPAD_PARSE_UI
    var shortcut: KeyboardShortcut {
        switch self {
        case .leftArrow: KeyboardShortcut(.leftArrow, modifiers: [])
        case .rightArrow: KeyboardShortcut(.rightArrow, modifiers: [])
        case .space: KeyboardShortcut(.space, modifiers: [])
        case .enter: KeyboardShortcut(.return, modifiers: [])
        case .star: KeyboardShortcut("*", modifiers: [])
        default:
            KeyboardShortcut(KeyEquivalent(Character(String(rawValue.suffix(1)))), modifiers: rawValue.hasPrefix("control") ? .control : [])
        }
    }
    #endif
    var defaultAction: PreviewAction {
        switch self {
        case .leftArrow: .previousCard
        case .rightArrow: .nextCard
        case .space, .enter: .toggleSide
        case .b: .backSideOnly
        case .e: .edit
        case .r: .replay
        case .star: .mark
        case .control0: .flag0
        case .control1: .flag1
        case .control2: .flag2
        case .control3: .flag3
        case .control4: .flag4
        case .control5: .flag5
        case .control6: .flag6
        case .control7: .flag7
        }
    }
}

struct PreviewKeyboardConfiguration: Codable, Equatable {
    var actions: [String: PreviewAction] = [:]
    var custom: [CustomReviewKey<PreviewAction>]?
    #if os(iOS) || ANKIPAD_PARSE_UI
    struct KeyBinding: Identifiable {
        let id: String
        let shortcut: KeyboardShortcut
        let action: PreviewAction
        let worksWhileTyping: Bool
    }
    var bindings: [KeyBinding] {
        let added = (custom ?? []).filter(\.isValid)
        let taken = Set(added.map(\.shortcut))
        var result = added.map { KeyBinding(id: $0.id.uuidString, shortcut: $0.shortcut, action: $0.action, worksWhileTyping: $0.worksWhileTyping) }
        for key in PreviewKey.allCases where !taken.contains(key.shortcut) {
            result.append(KeyBinding(id: key.rawValue, shortcut: key.shortcut, action: action(for: key), worksWhileTyping: key == .enter || key.rawValue.hasPrefix("control")))
            if key == .star { result.append(KeyBinding(id: "star-shift", shortcut: KeyboardShortcut("*", modifiers: .shift), action: action(for: key), worksWhileTyping: false)) }
        }
        return result
    }
    #endif
    func action(for key: PreviewKey) -> PreviewAction { actions[key.rawValue] ?? key.defaultAction }
    func key(for target: PreviewAction) -> PreviewKey? {
        PreviewKey.allCases.first { action(for: $0) == target }
    }
    static func load(_ data: Data? = UserDefaults.standard.data(forKey: "previewKeyboardConfiguration")) -> Self {
        guard let data, let value = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return value
    }
}

#if os(iOS) || ANKIPAD_PARSE_UI
struct ReviewKeyboardSettingsView: View {
    @Binding var configuration: ReviewKeyboardConfiguration
    var previewConfiguration: Binding<PreviewKeyboardConfiguration>? = nil
    var body: some View {
        Form {
            Section(AppText.localized("キーの割り当て")) {
                ForEach(ReviewKey.allCases) { key in
                    Picker(key.title, selection: Binding(get: { configuration.action(for: key) }, set: { configuration.actions[key.rawValue] = $0 })) {
                        ForEach(ReviewGestureAction.allCases) { action in Text(action.title).tag(action) }
                    }
                }
            }
            CustomReviewKeySection(title: AppText.localized("追加したキー"), keys: Binding(get: { configuration.custom ?? [] }, set: { configuration.custom = $0.isEmpty ? nil : $0 }),
                                   actions: ReviewGestureAction.allCases, actionTitle: \.title, identifier: "review-custom-key", choosesSide: true)
            if let previewConfiguration {
                Section(AppText.localized("プレビューのキー割り当て")) {
                    ForEach(PreviewKey.allCases) { key in
                        Picker(key.title, selection: Binding(get: { previewConfiguration.wrappedValue.action(for: key) }, set: { previewConfiguration.wrappedValue.actions[key.rawValue] = $0 })) {
                            ForEach(PreviewAction.allCases) { action in Text(action.title).tag(action) }
                        }
                    }
                }
            }
            if let previewConfiguration {
                CustomReviewKeySection(title: AppText.localized("プレビューに追加したキー"),
                                       keys: Binding(get: { previewConfiguration.wrappedValue.custom ?? [] }, set: { previewConfiguration.wrappedValue.custom = $0.isEmpty ? nil : $0 }),
                                       actions: PreviewAction.allCases, actionTitle: \.title, identifier: "preview-custom-key")
            }
            Section {
                Text(AppText.localized("文字入力を求めるカードの表面では、文字を入力するキーの割り当てを停止します。編集画面やダイアログの表示中も停止します。"))
                Button(AppText.localized("初期設定に戻す")) {
                    configuration = ReviewKeyboardConfiguration()
                    previewConfiguration?.wrappedValue = PreviewKeyboardConfiguration()
                }
            }
        }.studyThemeSurface().navigationTitle(AppText.localized("キーボードの割り当て"))
    }
}

/// Lets any single key, with modifiers, run an action.
private struct CustomReviewKeySection<Action: Codable & Hashable & Identifiable>: View {
    let title: String
    @Binding var keys: [CustomReviewKey<Action>]
    let actions: [Action]
    let actionTitle: KeyPath<Action, String>
    let identifier: String
    var choosesSide = false
    var body: some View {
        Section(title) {
            ForEach($keys) { $key in
                VStack(alignment: .leading) {
                    HStack {
                        Picker(AppText.localized("キーの種類"), selection: $key.named) {
                            Text(AppText.localized("文字")).tag(NamedReviewKey?.none)
                            ForEach(NamedReviewKey.allCases) { Text($0.title).tag(NamedReviewKey?.some($0)) }
                        }.labelsHidden().accessibilityIdentifier(identifier + "-kind")
                        if key.named == nil {
                            TextField(AppText.localized("キー（1文字）"), text: Binding(get: { key.character }, set: { key.character = String($0.suffix(1)) }))
                                .textInputAutocapitalization(.never).autocorrectionDisabled().frame(maxWidth: 120)
                        }
                        Picker(key.title, selection: $key.action) { ForEach(actions) { Text($0[keyPath: actionTitle]).tag($0) } }
                    }
                    HStack {
                        Toggle("Ctrl", isOn: $key.control)
                        Toggle("Option", isOn: $key.option)
                        Toggle("Shift", isOn: $key.shift)
                        Toggle("Command", isOn: $key.command)
                    }.toggleStyle(.button).buttonStyle(.borderless)
                    if choosesSide {
                        Picker(AppText.localized("カードの面"), selection: Binding(get: { key.side ?? .both }, set: { key.side = $0 == .both ? nil : $0 })) {
                            ForEach(ReviewKeySide.allCases) { Text($0.title).tag($0) }
                        }.pickerStyle(.segmented).accessibilityIdentifier(identifier + "-side")
                    }
                }
            }.onDelete { keys.remove(atOffsets: $0) }
            Button(AppText.localized("キーを追加"), systemImage: "plus") {
                if let first = actions.first { keys.append(CustomReviewKey(character: "", action: first)) }
            }.accessibilityIdentifier(identifier + "-add")
        }
    }
}

#endif

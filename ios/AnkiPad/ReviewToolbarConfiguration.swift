import Foundation
#if os(iOS) || ANKIPAD_PARSE_UI
import SwiftUI
#endif

enum ReviewToolbarActionPlacement: String, Codable, CaseIterable, Identifiable {
    case always, menu, disabled
    var id: String { rawValue }
    var title: String {
        switch self {
        case .always: AppText.localized("常に表示")
        case .menu: AppText.localized("メニュー内")
        case .disabled: AppText.localized("無効")
        }
    }
}
struct ReviewToolbarItem: Codable, Identifiable {
    var id = UUID()
    var action: ReviewGestureAction
}
struct ReviewToolbarConfiguration: Codable {
    var enabled = false
    var items = [ReviewGestureAction.replay, .undo, .mark, .edit].map { ReviewToolbarItem(action: $0) }
    var replayPlacement: ReviewToolbarActionPlacement = .always
    var whiteboardPlacement: ReviewToolbarActionPlacement = .always
    var undoPlacement: ReviewToolbarActionPlacement = .always
    static let maximumItems = 12
    init(enabled: Bool = false,
         items: [ReviewToolbarItem] = [ReviewGestureAction.replay, .undo, .mark, .edit].map { ReviewToolbarItem(action: $0) },
         replayPlacement: ReviewToolbarActionPlacement = .always,
         whiteboardPlacement: ReviewToolbarActionPlacement = .always,
         undoPlacement: ReviewToolbarActionPlacement = .always) {
        self.enabled = enabled
        self.items = items
        self.replayPlacement = replayPlacement
        self.whiteboardPlacement = whiteboardPlacement
        self.undoPlacement = undoPlacement
    }
    enum CodingKeys: String, CodingKey {
        case enabled, items, replayPlacement, whiteboardPlacement, undoPlacement
    }
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        items = try container.decodeIfPresent([ReviewToolbarItem].self, forKey: .items)
            ?? [ReviewGestureAction.replay, .undo, .mark, .edit].map { ReviewToolbarItem(action: $0) }
        replayPlacement = try container.decodeIfPresent(ReviewToolbarActionPlacement.self, forKey: .replayPlacement) ?? .always
        whiteboardPlacement = try container.decodeIfPresent(ReviewToolbarActionPlacement.self, forKey: .whiteboardPlacement) ?? .always
        undoPlacement = try container.decodeIfPresent(ReviewToolbarActionPlacement.self, forKey: .undoPlacement) ?? .always
    }
    static func load(_ data: Data? = UserDefaults.standard.data(forKey: "reviewToolbarConfiguration")) -> Self {
        guard let data, let value = try? JSONDecoder().decode(Self.self, from: data),
              value.items.count <= maximumItems, Set(value.items.map(\.id)).count == value.items.count else { return Self() }
        return value
    }
}
#if os(iOS) || ANKIPAD_PARSE_UI
struct ReviewToolbarSettingsView: View {
    @Binding var configuration: ReviewToolbarConfiguration
    var body: some View {
        List {
            Section(AppText.localized("上部の標準ボタン")) {
                Picker(AppText.localized("音声を再生"), selection: $configuration.replayPlacement) {
                    ForEach(ReviewToolbarActionPlacement.allCases) { Text($0.title).tag($0) }
                }.accessibilityIdentifier("toolbar-placement-replay")
                Picker(AppText.localized("手書きボード"), selection: $configuration.whiteboardPlacement) {
                    ForEach(ReviewToolbarActionPlacement.allCases) { Text($0.title).tag($0) }
                }.accessibilityIdentifier("toolbar-placement-whiteboard")
                Picker(AppText.localized("取り消す"), selection: $configuration.undoPlacement) {
                    ForEach(ReviewToolbarActionPlacement.allCases) { Text($0.title).tag($0) }
                }.accessibilityIdentifier("toolbar-placement-undo")
            }
            Section {
                Toggle(AppText.localized("追加の操作バーを表示"), isOn: $configuration.enabled).accessibilityIdentifier("toolbar-enabled")
            }
            Section(AppText.localized("表示する操作と順序")) {
                ForEach($configuration.items) { $item in
                    Picker(AppText.localized("操作"), selection: $item.action) {
                        ForEach(ReviewGestureAction.allCases) { action in Text(action.title).tag(action) }
                    }
                }
                .onDelete { configuration.items.remove(atOffsets: $0) }
                .onMove { configuration.items.move(fromOffsets: $0, toOffset: $1) }
                Button(AppText.localized("操作を追加"), systemImage: "plus") { configuration.items.append(ReviewToolbarItem(action: .replay)) }
                    .disabled(configuration.items.count >= ReviewToolbarConfiguration.maximumItems)
            }
            Section {
                Text(AppText.localized("編集を押すと操作を並べ替え・削除できます。操作バーの位置は「学習画面のツールバー位置」の設定に従います。"))
                Button(AppText.localized("初期設定に戻す")) { configuration = ReviewToolbarConfiguration() }
            }
        }
        .studyThemeSurface().navigationTitle(AppText.localized("操作バーの設定"))
        .toolbar { EditButton() }
    }
}

#endif

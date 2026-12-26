import Foundation
#if os(iOS) || ANKIPAD_PARSE_UI
import SwiftUI
#endif

enum ReviewToolbarActionPlacement: String, Codable, CaseIterable, Identifiable {
    case always, ifRoom, menu, disabled
    var id: String { rawValue }
    var title: String {
        switch self {
        case .always: AppText.localized("常に表示")
        case .ifRoom: AppText.localized("空きがあれば表示")
        case .menu: AppText.localized("メニュー内")
        case .disabled: AppText.localized("無効")
        }
    }
}
/// Everything the study screen offers at the top, in its default order.
enum ReviewHeaderItem: String, CaseIterable, Identifiable {
    case replay, whiteboard, undo, redo, record, speech, addNote, whiteboardTools
    case eraser, penColor, whiteboardVisibility, whiteboardStylusOnly, clearWhiteboard, saveWhiteboard
    case mark, edit, autoAdvance, userAction, hint, allHints
    case tags, due, reset, cardInfo, previousCardInfo, deckOptions, browse, statistics, suspend, suspendNote, bury, buryNote, flag, delete
    var id: String { rawValue }
    /// The drawing tools are several items, so they only fit in the menu.
    var placements: [ReviewToolbarActionPlacement] {
        self == .whiteboardTools ? [.menu, .disabled] : ReviewToolbarActionPlacement.allCases
    }
    /// Without a place at the top, these stand among the drawing tools.
    static let drawingTools: Set<Self> = [.eraser, .penColor, .whiteboardVisibility, .whiteboardStylusOnly, .clearWhiteboard, .saveWhiteboard]
    var defaultPlacement: ReviewToolbarActionPlacement {
        switch self {
        case .clearWhiteboard: .always
        case .browse, .statistics: .disabled
        default: .menu
        }
    }
    var icon: String {
        switch self {
        case .replay: "speaker.wave.2"
        case .whiteboard: "pencil.tip.crop.circle"
        case .undo: "arrow.uturn.backward"
        case .redo: "arrow.uturn.forward"
        case .record: "mic"
        case .speech: "person.wave.2"
        case .addNote: "plus"
        case .whiteboardTools: "pencil.tip"
        case .eraser: "eraser"
        case .penColor: "paintpalette"
        case .whiteboardVisibility: "eye"
        case .whiteboardStylusOnly: "applepencil"
        case .clearWhiteboard: "eraser.line.dashed"
        case .saveWhiteboard: "photo"
        case .browse: "magnifyingglass"
        case .statistics: "chart.bar"
        case .mark: "star"
        case .edit: "square.and.pencil"
        case .autoAdvance: "timer"
        case .userAction: "bolt"
        case .hint: "lightbulb"
        case .allHints: "lightbulb.max"
        case .tags: "tag"
        case .due: "calendar"
        case .reset: "arrow.counterclockwise"
        case .cardInfo: "info.circle"
        case .previousCardInfo: "clock.arrow.circlepath"
        case .deckOptions: "gearshape"
        case .suspend: "pause.circle"
        case .suspendNote: "pause.rectangle"
        case .bury: "moon"
        case .buryNote: "moon.stars"
        case .flag: "flag"
        case .delete: "xmark.bin"
        }
    }
    var title: String {
        switch self {
        case .replay: AppText.localized("音声を再生")
        case .whiteboard: AppText.localized("手書きボード")
        case .undo: AppText.localized("取り消す")
        case .redo: AppText.localized("やり直す")
        case .record: AppText.localized("自分の声を録音・再生")
        case .speech: AppText.localized("読み上げ音声を選択")
        case .addNote: AppText.localized("ノートを追加")
        case .whiteboardTools: AppText.localized("手書きの道具")
        case .eraser: AppText.localized("消しゴム")
        case .penColor: AppText.localized("ペンの色・道具")
        case .whiteboardVisibility: AppText.localized("手書きの表示を切り替え")
        case .whiteboardStylusOnly: AppText.localized("Apple Pencilのみで描く")
        case .clearWhiteboard: AppText.localized("手書きを消す")
        case .saveWhiteboard: AppText.localized("手書きを画像で保存")
        case .browse: AppText.localized("カードブラウザー")
        case .statistics: AppText.localized("統計")
        case .mark: AppText.localized("マークを付ける")
        case .edit: AppText.localized("ノートを編集")
        case .autoAdvance: AppText.localized("自動進行")
        case .userAction: AppText.localized("ユーザー操作")
        case .hint: AppText.localized("次のヒントを表示")
        case .allHints: AppText.localized("すべてのヒントを表示")
        case .tags: AppText.localized("タグを編集")
        case .due: AppText.localized("期日を変更")
        case .reset: AppText.localized("新規カードに戻す")
        case .cardInfo: AppText.localized("カード情報")
        case .previousCardInfo: AppText.localized("前のカードの情報")
        case .deckOptions: AppText.localized("デッキオプション")
        case .suspend: AppText.localized("保留")
        case .suspendNote: AppText.localized("関連カードを保留")
        case .bury: AppText.localized("今日は表示しない")
        case .buryNote: AppText.localized("関連カードを今日は表示しない")
        case .flag: AppText.localized("フラグ")
        case .delete: AppText.localized("ノートを削除")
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
    /// Items not listed here are where they start.
    private(set) var placements: [String: ReviewToolbarActionPlacement] = [:]
    private(set) var order: [String] = []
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
        case enabled, items, replayPlacement, whiteboardPlacement, undoPlacement, placements, order
    }
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        items = try container.decodeIfPresent([ReviewToolbarItem].self, forKey: .items)
            ?? [ReviewGestureAction.replay, .undo, .mark, .edit].map { ReviewToolbarItem(action: $0) }
        replayPlacement = try container.decodeIfPresent(ReviewToolbarActionPlacement.self, forKey: .replayPlacement) ?? .always
        whiteboardPlacement = try container.decodeIfPresent(ReviewToolbarActionPlacement.self, forKey: .whiteboardPlacement) ?? .always
        undoPlacement = try container.decodeIfPresent(ReviewToolbarActionPlacement.self, forKey: .undoPlacement) ?? .always
        placements = (try container.decodeIfPresent([String: String].self, forKey: .placements) ?? [:]).compactMapValues(ReviewToolbarActionPlacement.init(rawValue:))
        order = try container.decodeIfPresent([String].self, forKey: .order) ?? []
    }
    func placement(_ item: ReviewHeaderItem) -> ReviewToolbarActionPlacement {
        let value: ReviewToolbarActionPlacement
        switch item {
        case .replay: value = replayPlacement
        case .whiteboard: value = whiteboardPlacement
        case .undo: value = undoPlacement
        default: value = placements[item.rawValue] ?? item.defaultPlacement
        }
        return item.placements.contains(value) ? value : item.defaultPlacement
    }
    mutating func setPlacement(_ value: ReviewToolbarActionPlacement, for item: ReviewHeaderItem) {
        switch item {
        case .replay: replayPlacement = value
        case .whiteboard: whiteboardPlacement = value
        case .undo: undoPlacement = value
        default: placements[item.rawValue] = value
        }
    }
    /// The chosen order. Items added in a later version follow their default neighbour.
    var orderedItems: [ReviewHeaderItem] {
        var result: [ReviewHeaderItem] = []
        for item in order.compactMap(ReviewHeaderItem.init(rawValue:)) where !result.contains(item) { result.append(item) }
        for (index, item) in ReviewHeaderItem.allCases.enumerated() where !result.contains(item) {
            let previous = index > 0 ? result.firstIndex(of: ReviewHeaderItem.allCases[index - 1]) : nil
            result.insert(item, at: previous.map { $0 + 1 } ?? 0)
        }
        return result
    }
    mutating func setOrder(_ items: [ReviewHeaderItem]) { order = items.map(\.rawValue) }
    /// Upstream measures the free space; here a wide window has room and a narrow one does not.
    func headerItems(roomy: Bool) -> [ReviewHeaderItem] {
        orderedItems.filter { placement($0) == .always || (roomy && placement($0) == .ifRoom) }
    }
    func menuItems(roomy: Bool) -> [ReviewHeaderItem] {
        orderedItems.filter { !ReviewHeaderItem.drawingTools.contains($0) && inMenu($0, roomy: roomy) }
    }
    /// Which of the drawing tools stand among them in the menu.
    func menuTools(roomy: Bool) -> Set<ReviewHeaderItem> { ReviewHeaderItem.drawingTools.filter { inMenu($0, roomy: roomy) } }
    private func inMenu(_ item: ReviewHeaderItem, roomy: Bool) -> Bool { placement(item) == .menu || (!roomy && placement(item) == .ifRoom) }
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
            Section {
                NavigationLink(AppText.localized("上部のボタンとメニュー")) { ReviewHeaderSettingsView(configuration: $configuration) }
                    .accessibilityIdentifier("toolbar-header-items")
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
                Text(AppText.localized("編集を押すと操作を並べ替え・削除できます。操作バーの位置は「操作バーの表示位置」の設定に従います。"))
                Button(AppText.localized("初期設定に戻す")) { configuration = ReviewToolbarConfiguration() }
            }
        }
        .studyThemeSurface().navigationTitle(AppText.localized("操作バーの設定"))
        .toolbar { EditButton() }
    }
}
/// Where each study action appears, and in which order.
struct ReviewHeaderSettingsView: View {
    @Binding var configuration: ReviewToolbarConfiguration
    var body: some View {
        List {
            Section {
                ForEach(configuration.orderedItems) { item in
                    Picker(item.title, selection: Binding(get: { configuration.placement(item) }, set: { configuration.setPlacement($0, for: item) })) {
                        ForEach(item.placements) { Text($0.title).tag($0) }
                    }.accessibilityIdentifier("toolbar-placement-" + item.rawValue)
                }
                .onMove { source, destination in
                    var items = configuration.orderedItems
                    items.move(fromOffsets: source, toOffset: destination)
                    configuration.setOrder(items)
                }
            } footer: {
                Text(AppText.localized("「空きがあれば表示」は、幅の狭い画面ではメニューに入ります。手書き用の操作は、手書きボードが有効な時だけ表示されます。編集を押すと並べ替えられます。"))
            }
        }
        .accessibilityIdentifier("toolbar-header-form")
        .studyThemeSurface().navigationTitle(AppText.localized("上部のボタンとメニュー"))
        .toolbar { EditButton() }
    }
}

#endif

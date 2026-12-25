import SwiftUI

struct ExportRequest: Identifiable {
    let id = UUID()
    var scope: ExportScope = .decks
    var deckID: String? = nil
}
struct ExportView: View {
    @ObservedObject var model: StudyModel
    let request: ExportRequest
    @Environment(\.dismiss) private var dismiss
    @State private var configuration: ExportConfiguration
    @State private var choosingDeck = false
    @State private var busy = false
    @State private var exported: URL?
    @State private var share = false
    @State private var error: String?
    private let engine: Engine
    private let profileID: String

    init(model: StudyModel, request: ExportRequest) {
        self.model = model; self.request = request
        engine = model.engine; profileID = model.currentProfileID
        _configuration = State(initialValue: ExportConfiguration(scope: request.scope, deckID: request.deckID))
    }
    private func title(_ format: ExportFormat) -> String {
        switch format {
        case .collection: AppText.localized("Ankiコレクションパッケージ (.colpkg)")
        case .package: AppText.localized("Ankiデッキパッケージ (.apkg)")
        case .notes: AppText.localized("ノートのテキスト (.txt)")
        case .cards: AppText.localized("カードのテキスト (.txt)")
        }
    }
    private var deckName: String {
        configuration.deckID == ExportConfiguration.allDecks ? AppText.localized("すべてのデッキ")
            : model.decks.first { $0.id == configuration.deckID }?.fullName ?? configuration.deckID
    }
    private var selectionLabel: String {
        switch request.scope {
        case .notes(let ids): AppText.localized("選択した\(ids.count)ノート")
        case .cards(let ids): AppText.localized("選択した\(ids.count)枚のカード")
        case .decks: deckName
        }
    }
    private var emptySelection: Bool {
        switch request.scope { case .notes(let ids), .cards(let ids): ids.isEmpty; case .decks: false }
    }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker(AppText.localized("形式"), selection: $configuration.format) {
                        ForEach(ExportFormat.allCases) { Text(title($0)).tag($0) }
                    }.accessibilityIdentifier("export-format")
                    if configuration.format != .collection {
                        if request.scope.isSelection {
                            LabeledContent(AppText.localized("対象"), value: selectionLabel).accessibilityIdentifier("export-selection")
                        } else {
                            Button { choosingDeck = true } label: { LabeledContent(AppText.localized("デッキ"), value: deckName) }
                                .accessibilityIdentifier("export-deck")
                        }
                    }
                }
                Section(AppText.localized("含める内容")) { options }
                if busy { ProgressView(AppText.localized("書き出し中…")).accessibilityIdentifier("export-progress") }
            }
            .disabled(busy)
            .studyThemeSurface().navigationTitle(AppText.localized("書き出す"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(AppText.localized("閉じる")) { dismiss() }.disabled(busy).accessibilityIdentifier("export-close") }
                ToolbarItem(placement: .confirmationAction) { Button(AppText.localized("書き出す")) { export() }.disabled(busy || emptySelection).accessibilityIdentifier("export-confirm") }
            }
            .interactiveDismissDisabled(busy)
            .sheet(isPresented: $choosingDeck) {
                DeckSelectionView(model: model, currentID: configuration.deckID == ExportConfiguration.allDecks ? nil : configuration.deckID,
                                  noneLabel: AppText.localized("すべてのデッキ"), allowsFiltered: true, engine: engine, profileID: profileID) { selected in
                    configuration.deckID = selected ?? ExportConfiguration.allDecks
                }
            }
            .sheet(isPresented: $share) { if let exported { ShareSheet(url: exported) } }
            .alert(AppText.localized("書き出せませんでした"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button(AppText.localized("閉じる"), role: .cancel) {}
            } message: { Text(error ?? "") }
        }
    }
    @ViewBuilder private var options: some View {
        switch configuration.format {
        case .collection:
            Toggle(AppText.localized("メディアを含める"), isOn: $configuration.collectionMedia).accessibilityIdentifier("export-media")
            Toggle(AppText.localized("古いAnkiに対応（低速・大容量）"), isOn: $configuration.collectionLegacy).accessibilityIdentifier("export-legacy")
        case .package:
            Toggle(AppText.localized("学習履歴を含める"), isOn: $configuration.scheduling).accessibilityIdentifier("export-scheduling")
            Toggle(AppText.localized("デッキ設定を含める"), isOn: $configuration.deckConfigs).accessibilityIdentifier("export-deck-configs")
            Toggle(AppText.localized("メディアを含める"), isOn: $configuration.packageMedia).accessibilityIdentifier("export-media")
            Toggle(AppText.localized("古いAnkiに対応（低速・大容量）"), isOn: $configuration.packageLegacy).accessibilityIdentifier("export-legacy")
        case .notes:
            Toggle(AppText.localized("HTMLとメディアの参照を含める"), isOn: $configuration.notesHTML).accessibilityIdentifier("export-html")
            Toggle(AppText.localized("タグを含める"), isOn: $configuration.notesTags).accessibilityIdentifier("export-tags")
            Toggle(AppText.localized("デッキ名を含める"), isOn: $configuration.notesDeck).accessibilityIdentifier("export-deck-name")
            Toggle(AppText.localized("ノートタイプを含める"), isOn: $configuration.notesType).accessibilityIdentifier("export-notetype")
            Toggle(AppText.localized("一意の識別子を含める"), isOn: $configuration.notesGUID).accessibilityIdentifier("export-guid")
        case .cards:
            Toggle(AppText.localized("HTMLとメディアの参照を含める"), isOn: $configuration.cardsHTML).accessibilityIdentifier("export-html")
        }
    }
    private func export() {
        busy = true
        let label = configuration.format == .collection ? AppText.localized("コレクション")
            : request.scope.isSelection ? AppText.localized("選択したノート") : deckName
        Task {
            defer { busy = false }
            do {
                exported = try await engine.export(configuration, scope: request.scope, label: label)
                share = true
            } catch { self.error = error.localizedDescription }
        }
    }
}

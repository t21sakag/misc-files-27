import SwiftUI

struct BrowserView: View {
    @ObservedObject var model: StudyModel
    @Environment(\.dismiss) private var dismiss
    @AppStorage("isTruncated") private var truncateRows = false
    @AppStorage("relativeCardBrowserFontSize") private var fontPercent = 100
    @AppStorage("card_browser_show_media_filenames") private var showMediaFilenames = false
    @AppStorage("browserSplitNoteEditor") private var splitNoteEditor = false
    @AppStorage("browserNoSorting") private var noSorting = false
    @State private var inlineEditor: EditorRequest?
    @StateObject private var editorPane = NoteEditorPane()
    @State private var pendingLeave: BrowserPendingLeave?
    @State private var leaveAfterSaving: BrowserPendingLeave?
    @ScaledMetric(relativeTo: .body) private var primarySize: CGFloat = 17
    @ScaledMetric(relativeTo: .body) private var secondarySize: CGFloat = 16
    @ScaledMetric(relativeTo: .body) private var metadataSize: CGFloat = 14
    private var fontScale: CGFloat { CGFloat(max(10, min(200, fontPercent))) / 100 }
    @State private var query: String
    private let hasExplicitInitialSearch: Bool
    @State private var openingProfileID: String
    @State private var positionPreferenceKey: String
    @State private var config = BrowserConfiguration(notesMode: false, columns: ["noteFld", "template", "cardDue", "deck"], sortColumn: "noteFld", backwards: false, savedSearches: [:])
    @State private var columns: [BrowserColumn] = []
    @State private var tags: [String] = []
    @State private var types: [NamedID] = []
    @State private var loaded = false
    @State private var undoStatus = BrowserUndoStatus()
    @State private var completedQuery = ""
    @State private var ids: [String] = []
    @State private var rows: [BrowserCard] = []
    @State private var selected: Set<String> = []
    @State private var selectionOrder: [String] = []
    @State private var editMode = EditMode.inactive
    @State private var editor: EditorRequest?
    @State private var changingType: BackendPageRequest?
    @State private var preview: CardPreviewRequest?
    @State private var filteredDeck: FilteredDeckRequest?
    @State private var forgettingCards: BrowserForgetRequest?
    @State private var findReplace: FindReplaceRequest?
    @State private var selectionExport: ExportRequest?
    @State private var gradePrompt = false
    @State private var notice = ""
    @State private var busy = false
    @State private var searchInFlight: UUID?
    private var interactionBlocked: Bool { busy || searchInFlight != nil }
    @State private var error: String?
    @State private var deleteConfirm = false
    @State private var tagPrompt = false
    @State private var editingTags: TagSelectionRequest?
    @State private var tagText = ""
    @State private var duePrompt = false
    @State private var days = ""
    @State private var dueInterval: Int?
    @State private var movePrompt = false
    @State private var browserOptions = false
    @State private var searchFilters = false
    @State private var fieldSearch = false
    @State private var searchHistory: [BrowserSearchRequest] = []
    @State private var activeSearchRequest: BrowserSearchRequest?
    @State private var historyRequest: BrowserSearchHistoryRequest?
    @State private var columnPicker = false
    @State private var saveSearchPrompt = false
    @State private var searchName = ""
    @State private var savedSearchValue = ""
    @State private var manageSearches = false
    @State private var removedSearchNames: Set<BrowserSavedSearchName> = []
    @State private var managingTags = false
    @State private var choosingDeckFilter = false
    @State private var choosingTagFilter = false
    @State private var repositioning: RepositionRequest?
    @State private var removingSearch: BrowserSavedSearchName?
    /// Shown above the results while typing; an alert would interrupt an unfinished search.
    @State private var searchError: String?
    @State private var failedQuery: String?
    @State private var submittedQuery: String?
    @State private var revision = 0
    @State private var choosingOrder = false
    @State private var startingCard: String?
    @State private var scrollingTo: String?
    @FocusState private var searchFocused: Bool
    init(model: StudyModel, initialSearch: String? = nil) {
        self.model = model
        let deckID = initialSearch == nil ? model.browserDeckID : nil
        hasExplicitInitialSearch = initialSearch != nil || deckID != nil
        _activeSearchRequest = State(initialValue: deckID.map { BrowserSearchRequest(deckIDs: [$0]) })
        _openingProfileID = State(initialValue: model.currentProfile.id)
        _positionPreferenceKey = State(initialValue: model.profilePreferenceKey("lastBrowserSearch"))
        _query = State(initialValue: initialSearch ?? model.browserSearch)
        _startingCard = State(initialValue: deckID == nil ? nil : model.browserCardID)
    }
    private struct SearchTaskIdentity: Hashable {
        let loaded: Bool
        let request: BrowserSearchRequest
        let revision: Int
        let notesMode: Bool
        let showMediaFilenames: Bool
    }
    private var searchTaskIdentity: SearchTaskIdentity {
        SearchTaskIdentity(loaded: loaded, request: effectiveSearchRequest, revision: revision,
                           notesMode: config.notesMode, showMediaFilenames: showMediaFilenames)
    }
    var body: some View {
        NavigationStack { dialogs }
            .dynamicTypeSize(.xLarge...)
            .task {
                traceSelection("initialize.start")
                await initialize()
                traceSelection("initialize.end")
            }
            .onAppear { traceSelection("appear") }
            .onChange(of: editMode.isEditing) { _, _ in traceSelection("editing.changed") }
            .onDisappear { savePosition() }
            .interactiveDismissDisabled(editorPane.dirty)
            .onAppear {
                editorPane.close = { saved in
                    // A saved note stays open with its stored contents, as in upstream's split view.
                    inlineEditor = saved ? inlineEditor.map { EditorRequest(cardID: $0.cardID, noteID: $0.noteID, deckID: $0.deckID) } : nil
                    revision += 1
                    let next = leaveAfterSaving
                    leaveAfterSaving = nil
                    if saved, let next { leaveEditor(next) }
                }
                editorPane.stay = { leaveAfterSaving = nil }
            }
            .alert(AppText.localized("変更を破棄しますか？"), isPresented: Binding(get: { pendingLeave != nil }, set: { if !$0 { pendingLeave = nil } })) {
                Button(AppText.localized("破棄"), role: .destructive) { let next = pendingLeave; pendingLeave = nil; editorPane.dirty = false; if let next { leaveEditor(next) } }
                Button(AppText.localized("保存")) { leaveAfterSaving = pendingLeave; pendingLeave = nil; editorPane.save() }
                Button(AppText.localized("編集を続ける"), role: .cancel) { pendingLeave = nil }
            }
            .task(id: searchTaskIdentity) { await search() }
    }
    private var list: some View {
        ScrollViewReader { scroll in
            cardList.onChange(of: scrollingTo) { _, row in
                guard let row else { return }
                scrollingTo = nil
                Task { scroll.scrollTo(row, anchor: .center) }
            }
        }
    }
    private var cardList: some View {
        List(selection: Binding(get: { selected }, set: { next in
            traceSelection("binding.set", incoming: next.count)
            updateSelection(next)
        })) {
            if effectiveSearchRequest.hasFilters { activeFilterSummary }
            if let searchError { Label(searchError, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.secondary).accessibilityIdentifier("browser-search-error") }
            Section {
                ForEach(rows) { row in
                    Group {
                        if editMode.isEditing { rowView(row) }
                        else { Button { edit(row) } label: { rowView(row) }.accessibilityIdentifier("browser-card-\(row.id)") }
                    }
                    .tag(row.id)
                    .contextMenu {
                        Button(AppText.localized("編集")) { edit(row) }
                        Button(AppText.localized("プレビュー")) { openPreview(selected: [row.id]) }.disabled(row.cardIDs.isEmpty)
                        Button(row.suspended ? AppText.localized("保留を解除") : AppText.localized("保留")) { mutate { if row.suspended { try await model.engine.restoreCards(row.cardIDs) } else { try await model.engine.suspend(row.cardIDs) } } }
                        Button(AppText.localized("今日は表示しないを切り替え")) { mutate { try await model.engine.toggleBuried(row.cardIDs) } }
                        Button(AppText.localized("マークを切り替え")) { mutate { try await model.engine.toggleMarked([row.noteID]) } }
                        Button(AppText.localized("カード情報")) { showCardInfo(row.cardIDs.first) }.disabled(row.cardIDs.isEmpty)
                    }
                }
                if rows.count < ids.count { Button(AppText.localized("さらに表示（\(rows.count) / \(ids.count)）"), action: loadMore).disabled(interactionBlocked) }
            } header: {
                Text(config.notesMode
                     ? AppText.localized("\(ids.count)ノート · \(selected.count)件選択中")
                     : AppText.localized("\(ids.count)枚 · \(selected.count)件選択中"))
                    .accessibilityIdentifier("browser-results").accessibilityValue(completedQuery)
            }
            if interactionBlocked { ProgressView() }
        }
        .accessibilityIdentifier("browser-card-list")
        .environment(\.editMode, $editMode)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: AppText.localized("検索（deck:、tag:、is:due など）"))
        .searchFocused($searchFocused)
        .onSubmit(of: .search) { submittedQuery = query; if searchError != nil, failedQuery == query { error = searchError } else { rememberSearch() } }
        .studyThemeSurface()
        .navigationTitle(config.notesMode ? AppText.localized("ノートブラウザー") : AppText.localized("カードブラウザー"))
        .toolbar { toolbar }
    }
    private func filterChip<Value>(_ title: String, names: [String], key: WritableKeyPath<BrowserSearchRequest, [Value]>, id: String) -> some View {
        Button { updateFilter(key, values: []) } label: {
            Label(title + ": " + names.joined(separator: ", "), systemImage: "xmark.circle")
        }
        .buttonStyle(.bordered).disabled(interactionBlocked)
        .accessibilityIdentifier("browser-filter-chip-" + id)
        .accessibilityHint(AppText.localized("この絞り込みを解除"))
    }
    private var activeFilterSummary: some View {
        ScrollView(.horizontal) {
            HStack {
                if !effectiveSearchRequest.deckIDs.isEmpty {
                    filterChip(AppText.localized("デッキ"), names: effectiveSearchRequest.deckIDs.map { id in model.decks.first(where: { $0.id == id })?.fullName ?? id }, key: \.deckIDs, id: "decks")
                }
                if !effectiveSearchRequest.flags.isEmpty {
                    filterChip(AppText.localized("フラグ"), names: effectiveSearchRequest.flags.map { model.flagLabels.name($0.rawValue) }, key: \.flags, id: "flags")
                }
                if !effectiveSearchRequest.tags.isEmpty {
                    filterChip(AppText.localized("タグ"), names: effectiveSearchRequest.tags, key: \.tags, id: "tags")
                }
                if !effectiveSearchRequest.noteTypeIDs.isEmpty {
                    filterChip(AppText.localized("ノートタイプ"), names: effectiveSearchRequest.noteTypeIDs.map { id in types.first(where: { $0.id == id })?.name ?? id }, key: \.noteTypeIDs, id: "types")
                }
                if !effectiveSearchRequest.cardStates.isEmpty {
                    filterChip(AppText.localized("状態"), names: effectiveSearchRequest.cardStates.map { state in
                        switch state {
                        case .new: return AppText.localized("新規")
                        case .learning: return AppText.localized("学習中")
                        case .review: return AppText.localized("復習")
                        case .buried: return AppText.localized("今日非表示")
                        case .suspended: return AppText.localized("保留")
                        case .due: return AppText.localized("期日到来")
                        }
                    }, key: \.cardStates, id: "states")
                }
            }
        }.accessibilityIdentifier("browser-active-filters")
    }
    @ViewBuilder private func rowView(_ row: BrowserCard) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                if row.suspended { Image(systemName: "pause.circle").foregroundStyle(.orange) }
                if row.flag > 0 { Image(systemName: "flag.fill").foregroundStyle(Color.cardFlag(row.flag)) }
                Text(row.front.isEmpty ? AppText.localized("（空のフィールド）") : row.front).font(.system(size: max(19, primarySize) * fontScale)).lineLimit(truncateRows ? 3 : nil).lineSpacing(3).fixedSize(horizontal: false, vertical: true).foregroundStyle(.primary)
                    .accessibilityIdentifier("browser-front-\(row.id)")
            }
            Text(row.back).font(.system(size: max(16 * 19 / 17, secondarySize) * fontScale)).foregroundStyle(.secondary).lineLimit(truncateRows ? 3 : nil)
                .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("browser-back-\(row.id)")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), alignment: .leading)], alignment: .leading, spacing: 10) {
                ForEach(config.columns.filter { $0 != "noteFld" }, id: \.self) { key in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(columnLabel(key)).foregroundStyle(.secondary)
                        Text(row.metadata[key] ?? "—").foregroundStyle(.secondary)
                            .accessibilityIdentifier("browser-metadata-\(row.id)-\(key)")
                    }.font(.system(size: max(14 * 19 / 17, metadataSize) * fontScale)).lineLimit(truncateRows ? 3 : nil)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }.padding(.vertical, 8)
    }
    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) { Button(AppText.localized("閉じる")) { if editorPane.dirty { pendingLeave = .close } else { dismiss() } } }
        ToolbarItemGroup(placement: .topBarTrailing) {
            EditButton().environment(\.editMode, $editMode).accessibilityIdentifier("browser-edit-mode")
            Button { editor = newNoteRequest } label: { Image(systemName: "plus") }.accessibilityLabel(AppText.localized("ノートを追加"))
            filterMenu
            actionsMenu
        }
    }
    @ViewBuilder private var sortOptions: some View {
        ForEach(columns.filter { config.notesMode ? $0.sortsNotes : $0.sortsCards }) { column in
            Button { noSorting = false; config.sortColumn = column.id; saveOrder() } label: {
                if !noSorting && config.sortColumn == column.id { Label(columnLabel(column.id), systemImage: "checkmark") } else { Text(columnLabel(column.id)) }
            }
        }
        Button { noSorting = true; revision += 1 } label: {
            if noSorting { Label(AppText.localized("並べ替えなし"), systemImage: "checkmark") } else { Text(AppText.localized("並べ替えなし")) }
        }
        // Choosing a direction sorts again, as upstream does.
        Toggle(AppText.localized("逆順"), isOn: Binding(get: { config.backwards }, set: { config.backwards = $0; noSorting = false; saveOrder() }))
        let fixed = columns.filter { !(config.notesMode ? $0.sortsNotes : $0.sortsCards) }
        if !fixed.isEmpty {
            Section(config.notesMode ? AppText.localized("ノート表示では並べ替えできない列") : AppText.localized("カード表示では並べ替えできない列")) {
                ForEach(fixed) { column in Button(columnLabel(column.id)) {}.disabled(true) }
            }
        }
    }
    private var filterMenu: some View {
        Menu {
            Button(AppText.localized("ブラウザーの設定")) { browserOptions = true }.accessibilityIdentifier("browser-options-open")
            Toggle(AppText.localized("ノート表示"), isOn: $config.notesMode).onChange(of: config.notesMode) { _, next in
                mutateOpening { config = try await model.browserConfiguration(notesMode: next); updateSelection([]); revision += 1 }
            }
            Button(AppText.localized("表示する列")) { columnPicker = true }
            Menu(AppText.localized("並べ替え")) { sortOptions }
            Button(AppText.localized("最近の検索")) {
                let key = model.profilePreferenceKey("browserSearchHistory")
                do {
                    searchHistory = try BrowserSearchHistory.entries(key: key)
                    historyRequest = BrowserSearchHistoryRequest(preferenceKey: key, profileID: model.currentProfile.id, engine: model.engine)
                } catch { self.error = AppText.localized("検索履歴を読み込めませんでした。") }
            }.accessibilityIdentifier("browser-history-open")
            Button(AppText.localized("検索条件を編集")) { searchFilters = true }.accessibilityIdentifier("browser-search-filters")
            Button(AppText.localized("フィールドを検索")) { fieldSearch = true }.accessibilityIdentifier("browser-field-search")
            Menu(AppText.localized("状態")) {
                Button(AppText.localized("すべて")) { updateFilter(\.cardStates, values: []) }
                Button(AppText.localized("新規")) { updateFilter(\.cardStates, values: [.new]) }; Button(AppText.localized("学習中")) { updateFilter(\.cardStates, values: [.learning]) }
                Button(AppText.localized("復習")) { updateFilter(\.cardStates, values: [.review]) }; Button(AppText.localized("期日到来")) { updateFilter(\.cardStates, values: [.due]) }
                Button(AppText.localized("保留")) { submitSearch("is:suspended") }; Button(AppText.localized("今日非表示")) { updateFilter(\.cardStates, values: [.buried]) }
                Button(AppText.localized("マーク付き")) { submitSearch("tag:marked") }
            }
            Button(AppText.localized("デッキで絞り込む")) { choosingDeckFilter = true }.accessibilityIdentifier("browser-filter-deck")
            Menu(AppText.localized("タグ")) {
                Button(AppText.localized("タグで絞り込む")) { choosingTagFilter = true }.accessibilityIdentifier("browser-filter-tags")
                Button(AppText.localized("タグ管理")) { managingTags = true }
            }
            Menu(AppText.localized("ノートタイプ")) { ForEach(types) { type in Button(type.name) { updateFilter(\.noteTypeIDs, values: [type.id]) } } }
            Menu(AppText.localized("フラグ")) { ForEach(0..<8, id: \.self) { value in Button(model.flagLabels.name(value)) { updateFilter(\.flags, values: [BrowserSearchFlag(rawValue: value)!]) }.accessibilityIdentifier("browser-filter-flag-\(value)") } }.accessibilityIdentifier("browser-filter-flags")
            Menu(AppText.localized("保存した検索")) {
                ForEach(BrowserSavedSearchName.displaySorted(config.savedSearches.keys), id: \.self) { name in Button(name.value) { selectSavedSearch(name) } }
                Button(AppText.localized("この検索を保存"), action: saveCurrentSearch).disabled(effectiveSearchRequest.isEmpty)
                Button(AppText.localized("保存した検索を管理"), action: openSavedSearches)
            }
            Button(AppText.localized("フィルターデッキを作成")) {
                withResolvedSearch { filteredDeck = FilteredDeckRequest(initialSearch: $0) }
            }.accessibilityIdentifier("browser-create-filtered")
            Button(AppText.localized("検索と置換")) { findReplace = FindReplaceRequest(noteIDs: []) }
                .accessibilityIdentifier("browser-find-replace")
            if !undoStatus.undo.isEmpty {
                Button(AppText.localized("「\(String(undoStatus.undo))」を元に戻す")) { mutate { try await model.engine.undo() } }
            }
            if !undoStatus.redo.isEmpty {
                Button(AppText.localized("「\(String(undoStatus.redo))」をやり直す")) { mutate { _ = try await model.engine.call("CollectionService.Redo") } }
            }
        } label: { Image(systemName: "line.3.horizontal.decrease.circle") }
            .disabled(interactionBlocked || model.currentProfile.id != openingProfileID).accessibilityIdentifier("browser-filter-menu")
    }
    private var actionsMenu: some View {
        Menu {
            Button(AppText.localized("すべて選択"), action: selectAll).disabled(ids.isEmpty)
            Button(AppText.localized("選択を解除")) { updateSelection([]) }
            Button(AppText.localized("プレビュー")) { openPreview(selected: selectionOrder) }.disabled(ids.isEmpty)
            Section {
                Button(AppText.localized("編集")) {
                    editSelected()
                }.disabled(selected.count != 1)
                Button(AppText.localized("カード情報")) { mutateOpening { showCardInfo(try await chosenCards().first) } }.disabled(selected.count != 1).accessibilityIdentifier("browser-card-info")
                Button(AppText.localized("マークを切り替え")) { performNotes { try await model.engine.toggleMarked($0) } }.accessibilityIdentifier("browser-toggle-mark")
                Button(AppText.localized("保留を切り替え")) { performCards { try await model.engine.toggleSuspended($0) } }.accessibilityIdentifier("browser-toggle-suspend")
                Button(AppText.localized("保留・非表示を解除")) { performCards { try await model.engine.restoreCards($0) } }
                Button(AppText.localized("今日は表示しないを切り替え")) { performCards { try await model.engine.toggleBuried($0) } }.accessibilityIdentifier("browser-toggle-bury")
                Button(AppText.localized("今すぐ評価")) { gradePrompt = true }.accessibilityIdentifier("browser-grade-now")
                Menu(AppText.localized("フラグ")) { ForEach(0..<8, id: \.self) { flag in Button(model.flagLabels.name(flag)) { performCards { try await model.engine.setFlag($0, flag: flag) } } } }
                Button(AppText.localized("デッキを移動")) { movePrompt = true }
                Button(AppText.localized("ノートタイプを変更"), action: changeType)
                Button(AppText.localized("書き出す"), action: exportSelected)
                Button(AppText.localized("検索と置換")) { mutateOpening { findReplace = FindReplaceRequest(noteIDs: try await chosenNotes()) } }
                Button(AppText.localized("タグを編集")) {
                    editSelectedTags()
                }.accessibilityIdentifier("browser-edit-tags")
                Button(AppText.localized("タグを追加・削除")) { tagPrompt = true }
                Button(AppText.localized("期日を変更"), action: openDueDate)
                Button(AppText.localized("新規カードの順番を変更")) { openReposition() }.accessibilityIdentifier("browser-reposition")
                Button(AppText.localized("新規カードに戻す")) { openForgetCards() }.accessibilityIdentifier("browser-forget-open")
                Button(AppText.localized("ノートを削除"), role: .destructive) { deleteConfirm = true }
            }.disabled(selected.isEmpty)
        } label: { Image(systemName: "ellipsis.circle") }.disabled(interactionBlocked).accessibilityIdentifier("browser-actions-menu")
    }
    private var sheets: some View {
        ResizablePanes(shown: splitNoteEditor && inlineEditor != nil, storageKey: "cardBrowserPaneWeight") { list } second: {
            if let inlineEditor { NoteEditorView(model: model, request: inlineEditor, pane: editorPane).id(inlineEditor.id) }
        }
            .sheet(item: $changingType, onDismiss: { revision += 1 }) { BackendPageView(model: model, request: $0) }
            .sheet(item: $editor, onDismiss: { revision += 1 }) { NoteEditorView(model: model, request: $0) }
            .sheet(item: $selectionExport) { ExportView(model: model, request: $0) }
            .sheet(item: $forgettingCards) { request in
                BrowserForgetCardsView(model: model, request: request) { updateSelection([]); revision += 1 }
            }
            .sheet(item: $filteredDeck, onDismiss: { revision += 1 }) { FilteredDeckView(model: model, request: $0) }
            .sheet(item: $findReplace, onDismiss: { revision += 1 }) { FindReplaceView(model: model, request: $0) }
            .sheet(item: $editingTags) { request in
                TagSelectionView(model: model, dialogType: request.dialogType, noteIDs: request.noteIDs, extraCheckedTags: request.extraCheckedTags, engine: model.engine, profileID: openingProfileID) { _, _ in
                    updateSelection([])
                    revision += 1
                    Task {
                        do { tags = try await model.engine.call("TagsService.AllTags")["vals"] as? [String] ?? [] }
                        catch { self.error = error.localizedDescription }
                    }
                }
            }
            .sheet(item: $preview, onDismiss: { revision += 1 }) { CardPreviewView(model: model, request: $0) }
            .sheet(isPresented: $managingTags, onDismiss: {
                revision += 1
                Task {
                    do { tags = try await model.engine.call("TagsService.AllTags")["vals"] as? [String] ?? [] }
                    catch { self.error = error.localizedDescription }
                }
            }) { TagManagerView(model: model) }
            .sheet(item: $historyRequest) { request in
                BrowserSearchHistoryView(entries: $searchHistory, preferenceKey: request.preferenceKey, resolve: { entry in
                    try await request.engine.browserSearchQuery(entry)
                }, save: { name, entry in
                    try requireOpeningProfile()
                    guard model.currentProfile.id == request.profileID else {
                        throw EngineError(message: AppText.localized("プロファイルが変わりました。検索画面を開き直してください。"))
                    }
                    let searches = try await request.engine.saveBrowserSearch(name: name, request: entry)
                    try requireOpeningProfile()
                    guard model.currentProfile.id == request.profileID else {
                        throw EngineError(message: AppText.localized("プロファイルが変わりました。検索画面を開き直してください。"))
                    }
                    config.savedSearches = searches; revision += 1
                }) { entry, _ in
                    guard model.currentProfile.id == request.profileID else {
                        throw EngineError(message: AppText.localized("プロファイルが変わりました。検索画面を開き直してください。"))
                    }
                    try commitSearch(entry)
                }
            }
            .sheet(isPresented: $searchFilters) {
                BrowserSearchFiltersView(model: model, request: effectiveSearchRequest, noteTypes: types) { entry, _ in
                    try commitSearch(entry)
                }
            }
            .sheet(isPresented: $fieldSearch) { BrowserFieldSearchView(model: model, currentRequest: effectiveSearchRequest) { entry, _ in try commitSearch(entry) } }
            .sheet(isPresented: $browserOptions, onDismiss: {
                mutateOpening {
                    let saved = try await model.browserConfiguration()
                    if saved.notesMode != config.notesMode { updateSelection([]) }
                    config = saved; revision += 1
                }
            }) { BrowserOptionsView(model: model) }
            .sheet(isPresented: $columnPicker) { BrowserColumnPicker(columns: columns, config: config, sample: { [engine = model.engine, columns, config, first = ids.first] in
                guard let first else { return [:] }
                return try await engine.browserColumnSamples(first, columns: columns.map(\.id), config: config)
            }) { config.columns = $0; saveConfig() } }
            .sheet(isPresented: $movePrompt) {
                DeckSelectionView(model: model, currentID: nil, engine: model.engine, profileID: openingProfileID) { deck in
                    if let deck { performCards { try await model.engine.moveCards($0, deck: deck) } }
                }
            }
            .sheet(isPresented: $manageSearches, onDismiss: {
                let names = removedSearchNames.map(\.value), engine = model.engine
                removedSearchNames = []
                guard !names.isEmpty else { return }
                mutateOpening {
                    try requireOpeningProfile()
                    let searches = try await engine.removeBrowserSearches(names)
                    try requireOpeningProfile()
                    config.savedSearches = searches; revision += 1
                }
            }) {
                NavigationStack {
                    List { ForEach(BrowserSavedSearchName.displaySorted(config.savedSearches.keys), id: \.self) { name in
                        Button { selectSavedSearch(name) } label: {
                            VStack(alignment: .leading) {
                                Text(name.value)
                                Text(config.savedSearches[name] ?? "").font(.caption).foregroundStyle(.secondary)
                            }.frame(maxWidth: .infinity, alignment: .leading).foregroundStyle(.primary)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityIdentifier("browser-saved-select-" + Data(name.value.utf8).base64EncodedString())
                    }.onDelete { offsets in
                        let names = BrowserSavedSearchName.displaySorted(config.savedSearches.keys)
                        removingSearch = offsets.first.map { names[$0] }
                    } }
                    .accessibilityIdentifier("browser-saved-search-list")
                    .confirmationDialog(AppText.localized("保存した検索「\(String(removingSearch?.value ?? ""))」を削除しますか？"), isPresented: Binding(get: { removingSearch != nil }, set: { if !$0 { removingSearch = nil } }), titleVisibility: .visible) {
                        Button(AppText.localized("削除"), role: .destructive) {
                            guard let name = removingSearch else { return }
                            removedSearchNames.insert(name); config.savedSearches.removeValue(forKey: name); removingSearch = nil
                        }.accessibilityIdentifier("browser-saved-search-delete-confirm")
                        Button(AppText.localized("キャンセル"), role: .cancel) { removingSearch = nil }
                    }
                    .disabled(busy)
                    .studyThemeSurface().navigationTitle(AppText.localized("保存した検索")).toolbar { ToolbarItem(placement: .confirmationAction) { Button(AppText.localized("閉じる")) { manageSearches = false }.disabled(busy) } }
                }.interactiveDismissDisabled(busy)
            }
            .sheet(item: $repositioning) { request in
                RepositionView(request: request) { start, step, random, shift in
                    mutate {
                        try requireOpeningProfile()
                        let count = try await model.engine.reposition(request.cardIDs, start: start, step: step, random: random, shift: shift)
                        notice = AppText.localized("\(count)枚の順番を変更しました。")
                        UIAccessibility.post(notification: .announcement, argument: notice)
                    }
                }
            }
    }
    private var filterSheets: some View {
        sheets
            .sheet(isPresented: $choosingDeckFilter) {
                DeckSelectionView(model: model, currentID: effectiveSearchRequest.deckIDs.count == 1 ? effectiveSearchRequest.deckIDs.first : nil,
                                  noneLabel: AppText.localized("すべてのデッキ"), allowsFiltered: true, engine: model.engine, profileID: openingProfileID) { id in
                    updateFilter(\.deckIDs, values: id.map { [$0] } ?? [])
                }
            }
            .background { keyboardCommands }
            .sheet(isPresented: $choosingOrder) {
                NavigationStack {
                    List { sortOptions }.studyThemeSurface().navigationTitle(AppText.localized("並べ替え"))
                        .toolbar { ToolbarItem(placement: .confirmationAction) { Button(AppText.localized("閉じる")) { choosingOrder = false }.accessibilityIdentifier("browser-order-close") } }
                }.dynamicTypeSize(.xLarge...)
            }
            .sheet(isPresented: $choosingTagFilter) {
                TagSelectionView(model: model, dialogType: .filterByTag, extraCheckedTags: effectiveSearchRequest.tags, engine: model.engine, profileID: openingProfileID) { checked, _ in
                    updateFilter(\.tags, values: checked)
                }
            }
    }
    private var dialogs: some View {
        filterSheets
            .overlay(alignment: .bottom) {
                if !notice.isEmpty {
                    Text(notice).padding().background(.regularMaterial, in: Capsule()).padding().accessibilityIdentifier("browser-notice")
                        .task(id: notice) {
                            do { try await Task.sleep(nanoseconds: 3_500_000_000); notice = "" } catch {}
                        }
                }
            }
            .confirmationDialog(AppText.localized("今すぐ評価"), isPresented: $gradePrompt, titleVisibility: .visible) {
                ForEach(Array([AppText.localized("もう一度"), AppText.localized("難しい"), AppText.localized("普通"), AppText.localized("簡単")].enumerated()), id: \.offset) { rating, title in
                    Button(title) {
                        performCards {
                            try await model.engine.gradeNow($0, rating: rating)
                            notice = AppText.localized("\($0.count)枚を評価しました。")
                            UIAccessibility.post(notification: .announcement, argument: notice)
                        }
                    }.accessibilityIdentifier("browser-grade-\(rating)")
                }
                Button(AppText.localized("キャンセル"), role: .cancel) {}
            } message: { Text(AppText.localized("選択したカードを、いま学習したものとして評価します。")) }
            .confirmationDialog(AppText.localized("選択したノートとすべての関連カードを削除しますか？"), isPresented: $deleteConfirm) {
                Button(AppText.localized("削除"), role: .destructive) { performNotes { try await model.engine.removeNotes($0) } }
            }
            .alert(AppText.localized("タグ（空白で区切る）"), isPresented: $tagPrompt) {
                TextField(AppText.localized("タグ"), text: $tagText)
                Button(AppText.localized("追加")) { performNotes { try await model.engine.tagNotes($0, tags: tagText, remove: false) } }
                Button(AppText.localized("削除"), role: .destructive) { performNotes { try await model.engine.tagNotes($0, tags: tagText, remove: true) } }
                Button(AppText.localized("キャンセル"), role: .cancel) {}
            }
            .alert(AppText.localized("期日を変更"), isPresented: $duePrompt) {
                TextField(AppText.localized("今日からの日数（例: 3、3-7）"), text: $days)
                Button(AppText.localized("変更")) { if let days = DueDateInput.normalized(days) { performCards { try await model.engine.setDue($0, days: days) } } }.disabled(DueDateInput.normalized(days) == nil)
                Button(AppText.localized("キャンセル"), role: .cancel) {}
            } message: {
                let help = AppText.localized("範囲を指定すると、その範囲にカードを割り振ります。末尾に ! を付けると間隔も日数に合わせて変更します。")
                Text(dueInterval.map { AppText.localized("現在の間隔: \($0)日") + "\n" + help } ?? help)
            }
            .alert(AppText.localized("検索を保存"), isPresented: $saveSearchPrompt) {
                TextField(AppText.localized("名前"), text: $searchName)
                Button(AppText.localized("保存")) {
                    let name = searchName, query = savedSearchValue, engine = model.engine
                    mutateOpening {
                        try requireOpeningProfile()
                        let searches = try await engine.saveBrowserSearch(name: name, query: query)
                        try requireOpeningProfile()
                        config.savedSearches = searches; revision += 1
                    }
                }.disabled(searchName.isEmpty)
                Button(AppText.localized("キャンセル"), role: .cancel) {}
            }
            .alert(AppText.localized("処理できませんでした"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button(AppText.localized("閉じる"), role: .cancel) { error = nil }
            } message: { Text(error ?? "") }
    }
    private func requireOpeningProfile() throws {
        guard model.currentProfile.id == openingProfileID else {
            throw EngineError(message: AppText.localized("プロファイルが変わりました。検索画面を開き直してください。"))
        }
    }
    private func initialize() async {
        do {
            config = try await model.browserConfiguration()
            columns = try await model.engine.browserColumns()
            tags = try await model.engine.call("TagsService.AllTags")["vals"] as? [String] ?? []
            types = try await model.engine.noteTypes()
            if query.isEmpty && !hasExplicitInitialSearch {
                let defaultQuery = try await model.engine.call("ConfigService.GetConfigString", ["key": "DEFAULT_SEARCH_TEXT"])["val"] as? String ?? ""
                let request = BrowserSearchPosition.initialRequest(query: query, explicit: hasExplicitInitialSearch,
                    defaultQuery: defaultQuery)
                guard model.currentProfile.id == openingProfileID else {
                    throw EngineError(message: AppText.localized("プロファイルが変わりました。検索画面を開き直してください。"))
                }
                activeSearchRequest = request; query = request.query
                // As upstream, the default search applies inside the last deck. A search handed in from elsewhere does not.
                restoreLastDeck()
            }
            model.browserDeckID = nil; model.browserCardID = nil
            guard model.currentProfile.id == openingProfileID else {
                throw EngineError(message: AppText.localized("プロファイルが変わりました。検索画面を開き直してください。"))
            }
            loaded = true
            do { searchHistory = try BrowserSearchHistory.entries(key: model.profilePreferenceKey("browserSearchHistory")) }
            catch { self.error = AppText.localized("検索履歴を読み込めませんでした。") }
        } catch { self.error = error.localizedDescription }
    }
    private func savePosition() {
        guard loaded, model.currentProfile.id == openingProfileID else { return }
        do { try BrowserSearchPosition.save(effectiveSearchRequest, key: positionPreferenceKey) }
        catch { NSLog("browser.search.position.save.failed") }
    }
    private var effectiveSearchRequest: BrowserSearchRequest {
        var request = activeSearchRequest ?? BrowserSearchRequest()
        request.query = query
        return request
    }
    private func commitSearch(_ request: BrowserSearchRequest) throws {
        guard model.currentProfile.id == openingProfileID else {
            throw EngineError(message: AppText.localized("プロファイルが変わりました。検索画面を開き直してください。"))
        }
        let updated = try BrowserSearchHistory.remember(request, key: model.profilePreferenceKey("browserSearchHistory"))
        rememberDeck(from: effectiveSearchRequest, to: request)
        searchHistory = updated; activeSearchRequest = request; query = request.query
    }
    private func rememberSearch() {
        do { try commitSearch(effectiveSearchRequest) }
        catch { self.error = AppText.localized("検索履歴を保存できませんでした。") }
    }
    private func selectSavedSearch(_ name: BrowserSavedSearchName) {
        let engine = model.engine
        let removals = removedSearchNames.map(\.value)
        mutateOpening {
            try requireOpeningProfile()
            let searches: BrowserSavedSearches
            if removals.isEmpty { searches = try await engine.browserSavedSearches() }
            else { searches = try await engine.removeBrowserSearches(removals) }
            try requireOpeningProfile()
            removedSearchNames = []
            config.savedSearches = searches
            manageSearches = false
            guard let query = searches[name] else { return }
            // A saved query is a complete snapshot. Current graphical filters
            // must not narrow it, and selecting it explicitly refreshes results.
            try commitSearch(BrowserSearchRequest(query: query))
            revision += 1
        }
    }

    private func submitSearch(_ value: String) {
        var request = effectiveSearchRequest
        request.query = value
        submitRequest(request)
    }
    private func updateFilter<Value>(_ key: WritableKeyPath<BrowserSearchRequest, [Value]>, values: [Value]) {
        var request = effectiveSearchRequest
        request[keyPath: key] = values
        submitRequest(request)
    }
    private func submitRequest(_ request: BrowserSearchRequest) {
        let engine = model.engine, profileID = model.currentProfile.id
        mutateOpening {
            if request.hasFilters { _ = try await engine.browserSearchQuery(request) }
            guard model.currentProfile.id == profileID else {
                throw EngineError(message: AppText.localized("プロファイルが変わりました。検索画面を開き直してください。"))
            }
            try commitSearch(request)
        }
    }
    private func withResolvedSearch(_ action: @escaping (String) -> Void) {
        let request = effectiveSearchRequest, engine = model.engine, profileID = model.currentProfile.id
        mutateOpening {
            let value = request.hasFilters ? try await engine.browserSearchQuery(request) : request.query
            guard model.currentProfile.id == profileID, profileID == openingProfileID else {
                throw EngineError(message: AppText.localized("プロファイルが変わりました。検索画面を開き直してください。"))
            }
            action(value)
        }
    }
    private func search() async {
        undoStatus = BrowserUndoStatus()
        guard loaded, model.currentProfile.id == openingProfileID else { return }
        let identity = searchTaskIdentity
        let request = identity.request, snapshot = config, filenames = showMediaFilenames, unsorted = noSorting
        let engine = model.engine, profileID = openingProfileID
        do {
            try await Task.sleep(nanoseconds: 250_000_000)
            try Task.checkCancellation()
            let token = UUID()
            searchInFlight = token
            defer { if searchInFlight == token { searchInFlight = nil } }
            let resolved = request.hasFilters ? try await engine.browserSearchQuery(request) : request.query
            try Task.checkCancellation()
            let result = try await engine.searchBrowserIDs(resolved, config: snapshot, sorted: !unsorted)
            try Task.checkCancellation()
            var starting: Int?
            if let card = startingCard {
                let row = snapshot.notesMode ? try await engine.noteIDsForCards([card]).first : card
                // Rows are drawn one after another, so a card far down is not worth the wait.
                starting = row.flatMap { result.firstIndex(of: $0) }.flatMap { $0 < 2000 ? $0 : nil }
            }
            let cards = try await engine.browserRows(Array(result.prefix(max(100, (starting ?? 0) + 20))), config: snapshot, showMediaFilenames: filenames)
            let undo = try await engine.browserUndoStatus()
            try Task.checkCancellation()
            guard model.currentProfile.id == profileID, searchTaskIdentity == identity else { return }
            ids = result; rows = cards; updateSelection(selected.intersection(Set(ids))); completedQuery = resolved
            undoStatus = undo; searchError = nil; failedQuery = nil
            startingCard = nil; scrollingTo = starting.map { result[$0] }
        } catch is CancellationError {} catch {
            guard !Task.isCancelled, searchTaskIdentity == identity else { return }
            searchError = error.localizedDescription; failedQuery = request.query
            if submittedQuery == request.query { self.error = error.localizedDescription }
        }
    }
    private func edit(_ row: BrowserCard) {
        let request = config.notesMode ? EditorRequest(noteID: row.noteID, deckID: row.deckID) : EditorRequest(cardID: row.id, deckID: row.deckID)
        if splitNoteEditor { if editorPane.dirty { pendingLeave = .open(request) } else { leaveEditor(.open(request)) } }
        else { editor = request }
    }
    private func columnLabel(_ key: String) -> String { columns.first(where: { $0.id == key }).map { config.notesMode ? $0.noteLabel : $0.cardLabel } ?? key }
    private func quoted(_ value: String) -> String { "\"" + value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\"" }
    private func saveConfig() {
        model.setBrowserColumns(config.columns, notesMode: config.notesMode)
        saveOrder()
    }
    /// Sorting alone leaves the columns to follow the collection until they are chosen here.
    private func saveOrder() {
        mutateOpening { try await model.engine.saveBrowserConfiguration(config); revision += 1 }
    }
    private func traceSelection(_ phase: String, incoming: Int = -1) {
        #if DEBUG
        guard UITestIsolation.namespace() != nil else { return }
        NSLog("browser.selection.trace phase=%@ rows=%d selected=%d ordered=%d incoming=%d editing=%d busy=%d notes=%d",
              phase, ids.count, selected.count, selectionOrder.count, incoming,
              editMode.isEditing ? 1 : 0, busy ? 1 : 0, config.notesMode ? 1 : 0)
        #endif
    }
    private func updateSelection(_ next: Set<String>) {
        traceSelection("update.enter", incoming: next.count)
        // AnkiDroid's LinkedHashSet preserves the order rows were selected.
        selectionOrder = BrowserSelectionOrder.updating(previous: selectionOrder, next: next, rowIDs: ids)
        selected = next
        traceSelection("update.exit", incoming: next.count)
    }
    private func openPreview(selected: [String]) {
        // Use the complete ordered result, not just the first displayed page.
        let rowIDs = ids
        let notesMode = config.notesMode
        mutateOpening {
            preview = try await model.engine.browserPreview(rowIDs: rowIDs, selected: selected, notesMode: notesMode)
        }
    }
    private func selectAll() {
        traceSelection("all.enter")
        editMode = .active
        traceSelection("all.editing")
        updateSelection(Set(ids))
        traceSelection("all.exit")
    }
    private func editSelected() {
        if let id = selected.first { editor = config.notesMode ? EditorRequest(noteID: id) : EditorRequest(cardID: id) }
    }
    private func editSelectedTags() {
        mutateOpening { editingTags = TagSelectionRequest(dialogType: .editTags, noteIDs: try await chosenNotes(), extraCheckedTags: []) }
    }
    private func exportSelected() {
        mutateOpening { selectionExport = ExportRequest(scope: config.notesMode ? .notes(try await chosenNotes()) : .cards(try await chosenCards())) }
    }
    private func replaceInSelected() { mutateOpening { findReplace = FindReplaceRequest(noteIDs: try await chosenNotes()) } }
    private func saveCurrentSearch() {
        withResolvedSearch { value in searchName = ""; savedSearchValue = value; saveSearchPrompt = true }
    }
    private func openSavedSearches() {
        let engine = model.engine
        mutateOpening {
            try requireOpeningProfile()
            let searches = try await engine.browserSavedSearches()
            try requireOpeningProfile()
            config.savedSearches = searches; removedSearchNames = []; manageSearches = true
        }
    }
    private var presentationActive: Bool {
        let requests: [Any?] = [editor, changingType, preview, filteredDeck, forgettingCards, findReplace, selectionExport, editingTags, historyRequest,
                                repositioning, removingSearch, pendingLeave, error]
        let shown = [gradePrompt, deleteConfirm, tagPrompt, duePrompt, movePrompt, browserOptions, searchFilters, fieldSearch, columnPicker,
                     saveSearchPrompt, manageSearches, managingTags, choosingDeckFilter, choosingTagFilter, choosingOrder]
        return requests.contains { $0 != nil } || shown.contains(true)
    }
    private var keyboardCommands: some View {
        KeyboardActions(enabled: !interactionBlocked && !presentationActive && model.currentProfile.id == openingProfileID, actions: keyboardActions)
    }
    /// The keys of upstream's browser. Keys without a modifier would be lost to a text field.
    private var keyboardActions: [KeyboardAction] {
        let typing = searchFocused || inlineEditor != nil
        var actions: [KeyboardAction] = [
            KeyboardAction("f", .control, AppText.localized("検索")) { searchFocused = true },
            KeyboardAction("e", .control, AppText.localized("ノートを追加")) { editor = newNoteRequest },
            KeyboardAction("t", .control, AppText.localized("タグで絞り込む")) { choosingTagFilter = true },
            KeyboardAction("t", [.control, .option], AppText.localized("ブラウザーの設定")) { browserOptions = true },
            KeyboardAction("s", [.control, .option], AppText.localized("保存した検索を管理"), perform: openSavedSearches),
            KeyboardAction("s", .option, AppText.localized("保留のカードを検索")) { submitSearch("is:suspended") },
            KeyboardAction("m", .control, AppText.localized("マーク付きのノートを検索")) { submitSearch("tag:marked") },
            KeyboardAction("o", .control, AppText.localized("並べ替え")) { choosingOrder = true }
        ]
        if !effectiveSearchRequest.isEmpty { actions.append(KeyboardAction("s", .control, AppText.localized("この検索を保存"), perform: saveCurrentSearch)) }
        if !undoStatus.undo.isEmpty {
            actions.append(KeyboardAction("z", .control, AppText.localized("「\(String(undoStatus.undo))」を元に戻す")) { mutate { try await model.engine.undo() } })
        }
        if !ids.isEmpty {
            actions.append(KeyboardAction("a", .control, AppText.localized("すべて選択"), perform: selectAll))
            actions.append(KeyboardAction("p", [.control, .shift], AppText.localized("プレビュー")) { openPreview(selected: selectionOrder) })
        }
        return selected.isEmpty ? actions : actions + selectionKeyboardActions(typing: typing)
    }
    private func selectionKeyboardActions(typing: Bool) -> [KeyboardAction] {
        var actions: [KeyboardAction] = [
            KeyboardAction("a", [.control, .shift], AppText.localized("タグを編集"), perform: editSelectedTags),
            KeyboardAction("e", [.control, .shift], AppText.localized("書き出す"), perform: exportSelected),
            KeyboardAction("d", .control, AppText.localized("デッキを移動")) { movePrompt = true },
            KeyboardAction("k", .control, AppText.localized("マークを切り替え")) { performNotes { try await model.engine.toggleMarked($0) } },
            KeyboardAction("r", [.control, .option], AppText.localized("期日を変更"), perform: openDueDate),
            KeyboardAction("f", [.control, .option], AppText.localized("検索と置換"), perform: replaceInSelected),
            KeyboardAction("n", [.control, .option], AppText.localized("新規カードに戻す"), perform: openForgetCards),
            KeyboardAction("s", [.control, .shift], AppText.localized("新規カードの順番を変更"), perform: openReposition),
            KeyboardAction("j", [.control, .shift], AppText.localized("今日は表示しないを切り替え")) { performCards { try await model.engine.toggleBuried($0) } },
            KeyboardAction("j", .control, AppText.localized("保留を切り替え")) { performCards { try await model.engine.toggleSuspended($0) } },
            KeyboardAction("m", [.control, .shift], AppText.localized("ノートタイプを変更"), perform: changeType),
            KeyboardAction("g", [.control, .shift], AppText.localized("今すぐ評価")) { gradePrompt = true }
        ]
        for flag in 1...7 {
            actions.append(KeyboardAction(KeyEquivalent(Character(String(flag))), .control, model.flagLabels.name(flag)) {
                performCards { try await model.engine.setFlag($0, flag: flag) }
            })
        }
        if selected.count == 1 {
            actions.append(KeyboardAction("i", [.control, .shift], AppText.localized("カード情報")) { mutateOpening { showCardInfo(try await chosenCards().first) } })
            if !typing, !splitNoteEditor { actions.append(KeyboardAction("e", [], AppText.localized("編集"), perform: editSelected)) }
        }
        if !typing {
            actions.append(KeyboardAction(.delete, [], AppText.localized("ノートを削除")) { deleteConfirm = true })
            actions.append(KeyboardAction(.escape, [], AppText.localized("選択を解除")) { updateSelection([]) })
        }
        return actions
    }
    private func chosenCards() async throws -> [String] { let ordered = ids.filter { selected.contains($0) }; return config.notesMode ? try await model.engine.cardIDsForNotes(ordered) : ordered }
    private func chosenNotes() async throws -> [String] { let ordered = ids.filter { selected.contains($0) }; return config.notesMode ? ordered : try await model.engine.noteIDsForCards(ordered) }
    private func showCardInfo(_ id: String?) {
        guard let id else { return }
        changingType = BackendPageRequest(path: "card-info/" + id, title: AppText.localized("カード情報"))
    }
    private func leaveEditor(_ next: BrowserPendingLeave) {
        switch next {
        case .open(let request): inlineEditor = request
        case .close: dismiss()
        }
    }
    /// The chosen deck receives the note, and plain search text starts its first field.
    private var newNoteRequest: EditorRequest {
        let request = effectiveSearchRequest, text = request.query.trimmingCharacters(in: .whitespacesAndNewlines)
        var value = EditorRequest(deckID: request.deckIDs.count == 1 ? request.deckIDs[0] : "0")
        if !text.isEmpty, !BrowserSearchRequest.usesOperators(text) { value.initialDraft = IncomingNoteDraft(front: text) }
        return value
    }
    private var lastDeckKey: String { model.profilePreferenceKey("browserLastDeck") }
    private func rememberDeck(from old: BrowserSearchRequest, to new: BrowserSearchRequest) {
        if new.deckIDs.count == 1 { UserDefaults.standard.set(new.deckIDs[0], forKey: lastDeckKey) }
        else if !old.deckIDs.isEmpty { UserDefaults.standard.removeObject(forKey: lastDeckKey) }
    }
    private func restoreLastDeck() {
        guard !effectiveSearchRequest.hasFilters,
              let id = UserDefaults.standard.string(forKey: lastDeckKey), model.decks.contains(where: { $0.id == id }) else { return }
        activeSearchRequest = BrowserSearchRequest(query: query, deckIDs: [id])
    }
    private func openReposition() {
        let ordered = selectionOrder, notesMode = config.notesMode
        mutateOpening {
            try requireOpeningProfile()
            // Cards are numbered in the order they were selected.
            let cards = notesMode ? try await model.engine.cardIDsForNotes(ordered) : ordered
            guard let request = try await model.engine.repositionRequest(cards) else {
                throw EngineError(message: AppText.localized("新規カードだけ順番を変更できます。"))
            }
            repositioning = request
        }
    }
    /// As upstream, a single card's current interval is shown for guidance. The change works without it.
    private func openDueDate() {
        mutateOpening {
            let cards = try await chosenCards()
            let card = cards.count == 1 ? try? await model.engine.call("CardsService.GetCard", ["cid": cards[0]]) : nil
            dueInterval = (card?["interval"] as? Int).flatMap { $0 > 0 ? $0 : nil }
            days = ""; duePrompt = true
        }
    }
    private func openForgetCards() {
        let profileID = model.currentProfile.id, engine = model.engine
        let ordered = ids.filter { selected.contains($0) }, notesMode = config.notesMode
        mutateOpening {
            guard profileID == openingProfileID else {
                throw EngineError(message: AppText.localized("プロファイルが変わりました。検索画面を開き直してください。"))
            }
            let cards = notesMode ? try await engine.cardIDsForNotes(ordered) : ordered
            guard model.currentProfile.id == profileID else {
                throw EngineError(message: AppText.localized("プロファイルが変わりました。検索画面を開き直してください。"))
            }
            guard !cards.isEmpty else { return }
            forgettingCards = BrowserForgetRequest(cardIDs: cards, profileID: profileID)
        }
    }
    private func changeType() {
        mutateOpening {
            let notes = try await chosenNotes()
            let response = try await model.engine.call("NotesService.GetSingleNotetypeOfNotes", ["noteIds": notes])
            guard let old = response["ntid"] as? String else { throw EngineError(message: AppText.localized("同じノートタイプのノートを選んでください。")) }
            changingType = BackendPageRequest(path: "change-notetype/" + old, title: AppText.localized("ノートタイプを変更"), noteIDs: notes)
        }
    }
    private func performCards(_ action: @escaping ([String]) async throws -> Void) { mutate { let cards = try await chosenCards(); try await action(cards) } }
    private func performNotes(_ action: @escaping ([String]) async throws -> Void) { mutate { let notes = try await chosenNotes(); try await action(notes) } }
    private func loadMore() { mutateOpening { rows += try await model.engine.browserRows(Array(ids.dropFirst(rows.count).prefix(100)), config: config, showMediaFilenames: showMediaFilenames) } }
    private func mutateOpening(_ action: @escaping () async throws -> Void) {
        guard !busy else { return }; busy = true
        Task { defer { busy = false }; do { try await action() } catch { self.error = error.localizedDescription } }
    }
    private func mutate(_ action: @escaping () async throws -> Void) {
        mutateOpening { try await action(); updateSelection([]); revision += 1; model.refreshAfterEditing() }
    }
}

enum BrowserPendingLeave { case open(EditorRequest), close }

extension StudyModel {
    /// As upstream, the deck being studied becomes the filter and the list starts at the current card.
    func browseStudiedDeck() {
        browserSearch = ""; browserDeckID = selected?.id; browserCardID = card?.id
        showingBrowser = true
    }
}
extension StudyModel {
    private func browserColumnsKey(_ notesMode: Bool) -> String { profilePreferenceKey(notesMode ? "browserNoteColumns" : "browserCardColumns") }
    func setBrowserColumns(_ columns: [String], notesMode: Bool) { UserDefaults.standard.set(columns, forKey: browserColumnsKey(notesMode)) }
    /// Without a choice on this device, the browser starts with the collection's columns.
    func browserConfiguration(notesMode: Bool? = nil) async throws -> BrowserConfiguration {
        var config = try await engine.browserConfiguration(notesMode: notesMode)
        if let columns = UserDefaults.standard.stringArray(forKey: browserColumnsKey(config.notesMode)), !columns.isEmpty { config.columns = columns }
        return config
    }
}
struct BrowserColumnPicker: View {
    let columns: [BrowserColumn]
    let notesMode: Bool
    let sample: () async throws -> [String: String]
    let save: ([String]) -> Void
    private let original: [String]
    @State private var chosen: [String]
    @State private var samples: [String: String] = [:]
    @State private var confirmingDiscard = false
    @Environment(\.dismiss) private var dismiss
    init(columns: [BrowserColumn], config: BrowserConfiguration, sample: @escaping () async throws -> [String: String], save: @escaping ([String]) -> Void) {
        self.columns = columns; notesMode = config.notesMode; self.sample = sample; self.save = save; original = config.columns
        _chosen = State(initialValue: config.columns)
    }
    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(chosen, id: \.self) { key in row(key) }
                        .onMove { chosen.move(fromOffsets: $0, toOffset: $1) }
                        .onDelete { chosen.remove(atOffsets: $0) }
                } header: { Text(AppText.localized("表示する列")) } footer: {
                    if chosen.isEmpty { Text(AppText.localized("列を1つ以上選んでください。")) }
                }
                Section(AppText.localized("追加できる列")) {
                    ForEach(columns.filter { !chosen.contains($0.id) }) { column in
                        Button { chosen.append(column.id) } label: { row(column.id) }.accessibilityLabel(label(column.id)).accessibilityValue(samples[column.id] ?? "")
                    }
                }
            }.studyThemeSurface().navigationTitle(AppText.localized("ブラウザーの列"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(AppText.localized("キャンセル")) { if chosen == original { dismiss() } else { confirmingDiscard = true } }.accessibilityIdentifier("browser-columns-cancel")
                }
                ToolbarItem(placement: .primaryAction) { EditButton() }
                ToolbarItem(placement: .confirmationAction) {
                    Button(AppText.localized("保存")) { save(chosen); dismiss() }.disabled(chosen.isEmpty).accessibilityIdentifier("browser-columns-save")
                }
            }
            // The columns stay usable without their samples.
            .task { samples = (try? await sample()) ?? [:] }
            .interactiveDismissDisabled(chosen != original)
            .confirmationDialog(AppText.localized("変更を破棄しますか？"), isPresented: $confirmingDiscard, titleVisibility: .visible) {
                Button(AppText.localized("破棄"), role: .destructive) { dismiss() }
                Button(AppText.localized("キャンセル"), role: .cancel) {}
            }
        }
    }
    @ViewBuilder private func row(_ key: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label(key))
            if let sample = samples[key], !sample.isEmpty { Text(verbatim: sample).font(.footnote).foregroundStyle(.secondary).lineLimit(1) }
        }
    }
    private func label(_ key: String) -> String { columns.first(where: { $0.id == key }).map { notesMode ? $0.noteLabel : $0.cardLabel } ?? key }
}

extension Color {
    static func cardFlag(_ flag: Int) -> Color { [.gray, .red, .orange, .green, .blue, .pink, .cyan, .purple][min(7, max(0, flag))] }
}

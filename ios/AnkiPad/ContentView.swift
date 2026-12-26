import SwiftUI
import UniformTypeIdentifiers
import PencilKit
import UIKit

private enum ReviewerPanelAction: String, CaseIterable, Identifiable {
    case edit, add, tags, due, reset, info, previousInfo, deckOptions, mark, suspend, suspendNote, bury, buryNote, delete, undo, redo, replay, voice, speech, whiteboard
    var id: String { rawValue }
    var title: String {
        switch self {
        case .edit: AppText.localized("ノートを編集"); case .add: AppText.localized("ノートを追加"); case .tags: AppText.localized("タグを編集")
        case .due: AppText.localized("期日を変更"); case .reset: AppText.localized("新規カードに戻す"); case .info: AppText.localized("カード情報")
        case .previousInfo: AppText.localized("前のカードの情報"); case .deckOptions: AppText.localized("デッキオプション"); case .delete: AppText.localized("ノートを削除")
        case .mark: AppText.localized("マークを切り替え"); case .suspend: AppText.localized("カードを保留"); case .suspendNote: AppText.localized("関連カードを保留")
        case .bury: AppText.localized("カードを今日は表示しない"); case .buryNote: AppText.localized("関連カードを今日は表示しない")
        case .undo: AppText.localized("取り消す"); case .redo: AppText.localized("やり直す"); case .replay: AppText.localized("音声を再生"); case .voice: AppText.localized("自分の声を録音・再生"); case .speech: AppText.localized("読み上げ音声を選択"); case .whiteboard: AppText.localized("手書きを切り替え")
        }
    }
}
struct ContentView: View {
    private struct BackgroundRequest: Hashable { let root: URL?; let settingsOpen: Bool }
    @StateObject private var model = StudyModel.shared
    @StateObject private var sharedInbox = SharedInboxController()
    @State private var showingSharedInbox = false
    @State private var activeSharedEditorReceipt: SharedInboxReceipt?
    @State private var deckBackgroundImage: UIImage?
    @State private var deckBackgroundRoot: URL?
    @State private var deckBackgroundError: String?
    @ObservedObject private var notificationRoute = ReviewNotificationRoute.shared
    @ObservedObject private var quickActions = QuickActionRoute.shared
    @State private var browserLinks = BrowserLinkInbox()
    @State private var pendingWidgetRoute: WidgetRoute?
    @State private var browserLinkSearch: String?
    @State private var browserSessionActive = false
    @State private var openingReminder = false
    private struct ReceivedRequest: Identifiable {
        var id: UUID { file.id }
        let file: IncomingImportFile
        var receipt: SharedInboxReceipt?
        var draft: IncomingNoteDraft?
    }
    @State private var incomingFiles: [ReceivedRequest] = []
    @State private var incomingFileReview: ReceivedRequest?
    @State private var activeIncomingReceipt: SharedInboxReceipt?
    @State private var incomingFileCopies = 0
    private enum PendingNoteAction { case edit(EditorRequest), occlusion(ReceivedRequest) }
    @State private var pendingNoteActions: [PendingNoteAction] = []
    @State private var receivedOcclusionFile: ReceivedRequest?
    @State private var addingTextNote = false
    @State private var importing = false
    #if DEBUG
    @State private var lastReviewSwipe = "none"
    @State private var lastReviewTap = "none"
    #endif
    @State private var pendingTemplateAction: Int?
    @State private var templateActionKey: String?
    @State private var pendingPanelAction: ReviewerPanelAction?
    @State private var addingOcclusion = false
    @State private var customStudy: CustomStudyRequest?
    @State private var filteredDeck: FilteredDeckRequest?
    @State private var deckDescription: DeckDescriptionRequest?
    @State private var reminderDeck: CustomStudyRequest?
    @State private var deckName = ""
    @State private var exportRequest: ExportRequest?
    @State private var subdeckParent: Deck?
    @State private var buriedDecks: Set<String> = []
    @State private var undoStatus = BrowserUndoStatus()
    @State private var whiteboardCardKey: String?
    @State private var brushToDelete: Int?
    @State private var choosingUnbury = false
    @State private var deckSearch = ""
    @FocusState private var deckSearchFocused: Bool
    @State private var uploadConfirmation = ""
    @State private var namingDeck = false
    @State private var renamingDeck: Deck?
    @State private var deletingDeck: Deck?
    @State private var drawing = PKDrawing()
    @State private var whiteboardHistory = WhiteboardStrokeHistory<PKStroke>()
    @State private var whiteboardPreferences = WhiteboardPreferences()
    @State private var whiteboardToolPicker = true
    @State private var eraser = false
    @State private var cardScroll = CardScrollLink()
    @State private var tapSuppressedUntil = Date.distantPast
    @AppStorage("whiteboardPencilOnly") private var legacyPencilOnly = false
    @AppStorage("keepWhiteboard") private var keepWhiteboard = false
    @AppStorage("reviewKeyboardConfiguration") private var keyboardConfigurationData = Data()
    @AppStorage("reviewGamepadConfiguration") private var gamepadConfigurationData = Data()
    @AppStorage("reviewTouchConfiguration") private var touchConfigurationData = Data()
    @AppStorage("reviewToolbarConfiguration") private var toolbarConfigurationData = Data()
    @AppStorage("answerButtonPosition") private var answerButtonPosition = "bottom"
    @AppStorage("answerButtonSize") private var answerButtonSize = 100
    @AppStorage("showLargeAnswerButtons") private var largeAnswerButtons = false
    @AppStorage("showDeckTitle") private var showDeckTitle = false
    @AppStorage("showETA") private var showETA = false
    @AppStorage("reviewerFrameStyle") private var reviewerFrameStyle = ReviewerFrameStyle.card.rawValue
    @AppStorage("reviewerToolbarPosition") private var reviewerToolbarPosition = ReviewerToolbarPosition.top.rawValue
    @AppStorage("hideSystemBarsInReview") private var hideSystemBarsInReview = false
    @AppStorage("hideHomeIndicatorInReview") private var hideHomeIndicatorInReview = false
    @AppStorage("hideHardAndEasyButtons") private var hideHardAndEasyButtons = false
    @AppStorage("showBottomNavigationBar") private var showBottomNavigationBar = false
    @AppStorage("showCardAnswerButtonTime") private var answerHoldMilliseconds = 0
    @AppStorage("dayTheme") private var dayTheme = "1"
    @AppStorage("nightTheme") private var nightTheme = "3"
    private var activeTheme: StudyTheme { StudyTheme.resolve(dark: colorScheme == .dark, day: dayTheme, night: nightTheme) }
    @ScaledMetric(relativeTo: .body) private var answerFontSize: CGFloat = 17
    @AppStorage("swipeReview") private var swipeReview = true
    @AppStorage("syncShowStatusBadge") private var showSyncStatusBadge = true
    @State private var copiedDeckLink = false
    @Environment(\.scenePhase) private var phase
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    private let ratings: [(String, Color)] = [(AppText.localized("もう一度"), .red), (AppText.localized("難しい"), .orange), (AppText.localized("普通"), .green), (AppText.localized("簡単"), .blue)]
    var body: some View {
        NavigationStack { observedContent }
            .safeAreaInset(edge: .bottom) {
                if !incomingFiles.isEmpty || !pendingNoteActions.isEmpty || browserLinks.pending != nil || quickActions.pending != nil {
                    Button(AppText.localized("受け取りを開く"), action: openPendingExternalRequest)
                        .disabled(!canPresentExternalRequest).padding(8)
                        .accessibilityIdentifier("received-open")
                } else if incomingFileCopies > 0 {
                    ProgressView(AppText.localized("ファイルを受信しています…")).padding(8)
                } else if !sharedInbox.entries.isEmpty || !sharedInbox.invalid.isEmpty {
                    Button(AppText.localized("共有の受信トレイ")) { showingSharedInbox = true }
                        .disabled(!canPresentExternalRequest).padding(8).accessibilityIdentifier("shared-inbox-open")
                }
            }
            .onChange(of: model.selected?.id, initial: true) { _, _ in loadWhiteboard() }
            // Outside the card view: it disappears while the next card is loading.
            .onChange(of: model.card?.mutationKey) { _, key in
                guard let key, key != whiteboardCardKey else { return }
                whiteboardCardKey = key
                if !keepWhiteboard { discardWhiteboard() }
            }
            // The finished screen has no whiteboard, so its strokes must not catch "undo".
            .onChange(of: model.finished) { _, finished in
                if finished, !keepWhiteboard { discardWhiteboard() }
            }
            .onChange(of: drawing.strokes.isEmpty) { _, empty in if empty { eraser = false } }
            .task(id: BackgroundRequest(root: model.profilesReady ? model.engine.root : nil, settingsOpen: model.showingSettings)) {
                guard model.profilesReady, !model.showingSettings else { return }
                let root = model.engine.root
                do {
                    let image = try await DeckBackgroundStore.shared.load(root: root)
                    guard !Task.isCancelled, model.engine.root == root else { return }
                    deckBackgroundImage = image; deckBackgroundRoot = root; deckBackgroundError = nil
                } catch {
                    guard !Task.isCancelled, model.engine.root == root else { return }
                    deckBackgroundImage = nil; deckBackgroundRoot = root
                    deckBackgroundError = AppText.localized("デッキ一覧の背景を読み込めませんでした: ") + error.localizedDescription
                }
            }
            .background { reviewKeyboardCommands; deckKeyboardCommands }
            .background { reviewGamepadCommands }
            .overlay(alignment: .bottomTrailing) {
                #if DEBUG
                if UITestIsolation.namespace() != nil,
                   ProcessInfo.processInfo.arguments.contains("--uitest-browser-input-trace")
                    || ProcessInfo.processInfo.environment["ANKIPAD_UI_TEST_INPUT_OBSERVATION"] == "1" {
                    BrowserInputDiagnosticsView(identifier: "incoming-native-state", readValue: {
                        incomingInspection + "\n" + BrowserInputDiagnostics.read(loaded: model.profilesReady, busy: model.busy, notes: false)
                    })
                        .frame(width: 1, height: 1)
                }
                if ProcessInfo.processInfo.arguments.contains("--uitest-reminders") {
                    Text(AppText.localized("通知予約の更新")).font(.caption2).allowsHitTesting(false)
                        .accessibilityIdentifier("reminder-refresh-completions")
                        .accessibilityValue(String(model.reminderRefreshCompletions))
                }
                if UITestIsolation.namespace() != nil, ProcessInfo.processInfo.arguments.contains("--uitest-widgets") {
                    Text("Widget snapshot observation").font(.caption2).allowsHitTesting(false)
                        .accessibilityIdentifier("widget-snapshot-state")
                        .accessibilityValue(model.widgetSnapshotInspection)
                }
                #endif
            }
            .overlay(alignment: .bottom) { if model.card == nil { cardToast } }
    }
    /// While studying, this belongs above the card and never over the answer buttons.
    @ViewBuilder private var cardToast: some View {
        if let toast = model.cardToast {
            VStack(spacing: 8) {
                Text(toast).multilineTextAlignment(.center).accessibilityIdentifier("card-script-toast")
                if let help = model.cardToastHelp {
                    Link(AppText.localized("説明を見る"), destination: help).accessibilityIdentifier("card-script-toast-help")
                }
            }
            .padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12)).padding()
            .onTapGesture { model.cardToast = nil }
        }
    }
    private var toolbarConfiguration: ReviewToolbarConfiguration { ReviewToolbarConfiguration.load(toolbarConfigurationData) }
    private var activeNavigationTitle: String {
        guard let selected = model.selected else {
            return model.profileRegistry.profiles.count > 1 ? "AnkiPad · " + model.currentProfile.name : "AnkiPad"
        }
        guard showDeckTitle else { return "" }
        if let card = model.card, let subdeck = model.decks.first(where: { $0.id == card.deckID }) {
            return subdeck.name
        }
        return selected.name
    }
    @ViewBuilder private var customReviewToolbar: some View {
        let configuration = toolbarConfiguration
        if configuration.enabled && model.effectiveReviewDisplayMode == .buttonsAndMenu && !configuration.items.isEmpty {
            ScrollView(.horizontal) {
                HStack {
                    ForEach(configuration.items) { item in
                        Button(item.action.title) { performGesture(item.action) }
                            .buttonStyle(.bordered)
                            .disabled(item.action == .none || model.card == nil || model.busy || model.reviewingInteractionBlocked || !model.schedulerReady)
                            .accessibilityIdentifier("review-toolbar-" + item.id.uuidString)
                    }
                }.padding(.horizontal).padding(.vertical, 6)
            }.accessibilityIdentifier("custom-review-toolbar")
        }
    }
    private var listensForShakes: Bool {
        model.selected != nil && model.card != nil && phase == .active && !model.reviewingInteractionBlocked
            && ReviewTouchConfiguration.load(touchConfigurationData).uses(.shake, drawing: whiteboard)
    }
    private var reviewGamepadCommands: some View {
        let configuration = ReviewGamepadConfiguration.load(gamepadConfigurationData)
        return ReviewGamepadInput(enabled: configuration.enabled && model.card != nil && !model.busy
            && !model.reviewingInteractionBlocked && model.schedulerReady && phase == .active) { button in
            guard !model.busy, !model.reviewingInteractionBlocked, model.schedulerReady, phase == .active else { return }
            performGesture(configuration.action(for: button, revealed: model.revealed))
        }
        .background { ReviewShakeInput(enabled: listensForShakes) { if let card = model.card { performCardGesture(.shake, cardKey: card.mutationKey) } } }
        .frame(width: 0, height: 0).accessibilityHidden(true)
    }
    /// Upstream also deletes a deck without asking with Shift+Delete, next to a pane which names it. There is no such pane here.
    private var deckKeyboardCommands: some View {
        KeyboardActions(enabled: model.selected == nil && canPresentExternalRequest && !deckSearchFocused, actions: deckKeyboardActions)
    }
    private var deckKeyboardActions: [KeyboardAction] {
        var actions: [KeyboardAction] = [
            KeyboardAction("a", [], AppText.localized("ノートを追加")) { model.editorRequest = EditorRequest() },
            KeyboardAction("b", [], AppText.localized("カードブラウザー")) { model.browserSearch = ""; model.showingBrowser = true },
            KeyboardAction("y", [], AppText.localized("AnkiWebと同期")) { model.synchronize() },
            KeyboardAction("/", [], AppText.localized("デッキを検索")) { deckSearchFocused = true },
            KeyboardAction("t", [], AppText.localized("統計"), perform: openStatistics),
            KeyboardAction("c", [], AppText.localized("データベースをチェック")) { model.maintenanceCheck = .database; model.showingMaintenance = true },
            KeyboardAction("m", [], AppText.localized("画像・音声をチェック")) { model.maintenanceCheck = .media; model.showingMaintenance = true },
            KeyboardAction("b", .control, AppText.localized("バックアップとチェック")) { model.showingMaintenance = true },
            KeyboardAction("d", [], AppText.localized("デッキを作成")) { renamingDeck = nil; deckName = ""; namingDeck = true },
            KeyboardAction("f", [], AppText.localized("フィルターデッキを作成")) { filteredDeck = FilteredDeckRequest() },
            KeyboardAction("p", [], AppText.localized("設定")) { model.showingSettings = true },
            KeyboardAction("e", .control, AppText.localized("書き出す")) { exportRequest = ExportRequest() },
            KeyboardAction("i", [.control, .shift], AppText.localized("デッキを取り込む")) { importing = true },
            KeyboardAction("n", [.control, .shift], AppText.localized("ノートタイプ")) { model.showingNoteTypes = true }
        ]
        actions.append(KeyboardAction("b", [.control, .shift], AppText.localized("今すぐバックアップ")) {
            model.run {
                let created = try await model.engine.backup()
                model.showCardToast(created ? AppText.localized("バックアップを作成しました") : AppText.localized("前回のバックアップから変更がないため、作成しませんでした。"), short: true)
            }
        })
        if let deck = model.decks.first(where: \.isSelected) {
            actions.append(KeyboardAction("s", [], AppText.localized("選択中のデッキを学習")) { model.select(deck) })
            actions.append(KeyboardAction("r", [], AppText.localized("デッキ名を変更")) { renamingDeck = deck; deckName = deck.fullName; namingDeck = true })
            actions.append(KeyboardAction(.delete, [], AppText.localized("デッキを削除")) { deletingDeck = deck })
        }
        if !undoStatus.undo.isEmpty {
            actions.append(KeyboardAction("z", .control, AppText.localized("「\(String(undoStatus.undo))」を元に戻す"), perform: model.undo))
        }
        if showBottomNavigationBar {
            actions.append(KeyboardAction("2", .option, AppText.localized("カードブラウザー")) { model.browserSearch = ""; model.showingBrowser = true })
            actions.append(KeyboardAction("3", .option, AppText.localized("統計"), perform: openStatistics))
            actions.append(KeyboardAction("4", .option, AppText.localized("ナビゲーション")) { model.showingNavigationDrawer = true })
        }
        return actions
    }
    private func openStatistics() { model.backendPage = BackendPageRequest(path: "graphs", title: AppText.localized("統計")) }
    private var reviewKeyboardCommands: some View {
        let configuration = ReviewKeyboardConfiguration.load(keyboardConfigurationData)
        return VStack {
            ForEach(configuration.bindings, id: \.id) { binding in
                let action = binding.action(revealed: model.revealed) ?? ReviewGestureAction.none
                Button(action.title) {
                    // Answer keys belong to the answer side; Space and Return flip the card.
                    if !model.revealed && [.again, .hard, .good, .easy].contains(action) { return }
                    performGesture(action)
                }
                    .keyboardShortcut(binding.shortcut)
                    .disabled(action == .none || model.card == nil || model.busy || model.reviewingInteractionBlocked || !model.schedulerReady
                        || (!model.revealed && model.card?.typing != nil && !binding.worksWhileTyping))
            }
        }.frame(width: 0, height: 0).clipped().opacity(0).accessibilityHidden(true)
    }
    private func openCardAction(_ action: ReviewCardAction) {
        guard let card = model.card else { return }
        model.cardActionRequest = ReviewCardActionRequest(cardID: card.id, noteID: card.noteID, action: action)
    }
    private var navigationContent: some View {
        VStack(spacing: 0) {
            if model.selected != nil { reviewer }
            else {
                deckList
                if showBottomNavigationBar {
                    Divider()
                    HStack {
                        Button { model.leave() } label: { Label(AppText.localized("デッキ一覧"), systemImage: "rectangle.stack").frame(maxWidth: .infinity) }
                            .accessibilityIdentifier("bottom-nav-decks")
                        Button { model.browserSearch = ""; model.showingBrowser = true } label: { Label(AppText.localized("カードブラウザー"), systemImage: "magnifyingglass").frame(maxWidth: .infinity) }
                            .accessibilityIdentifier("bottom-nav-browser")
                        Button { model.showingNavigationDrawer = true } label: { Label(AppText.localized("ナビゲーション"), systemImage: "ellipsis.circle").frame(maxWidth: .infinity) }
                            .accessibilityIdentifier("bottom-nav-more")
                    }.buttonStyle(.borderless).padding(.vertical, 8).background(.bar).accessibilityIdentifier("bottom-navigation-bar")
                }
            }
            if model.busy {
                HStack {
                    ProgressView(model.isSyncing ? model.syncStatus : AppText.localized("処理中…"))
                    if model.isSyncing { Button(AppText.localized("中止"), action: model.cancelSync) }
                }.padding().accessibilityIdentifier("busy")
            }
        }
        .disabled(!model.profilesReady)
        .navigationTitle(activeNavigationTitle)
        .navigationBarTitleDisplayMode(model.selected == nil ? .large : .inline)
        .toolbar { navigationToolbar }
        .toolbar(model.selected != nil && (model.effectiveReviewDisplayMode.isFullscreen || reviewBarAtBottom) ? .hidden : .visible, for: .navigationBar)
        .statusBarHidden(model.selected != nil && (model.effectiveReviewDisplayMode.isFullscreen || hideSystemBarsInReview))
        .persistentSystemOverlays(model.selected != nil && (model.effectiveReviewDisplayMode.isFullscreen || hideHomeIndicatorInReview) ? .hidden : .automatic)
        .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { value in
            guard allowsNavigationSwipe, !model.busy, UserDefaults.standard.bool(forKey: "navigationDrawerSwipeAnywhere") || value.startLocation.x < 28, value.translation.width > 60, abs(value.translation.height) < value.translation.width else { return }
            model.showingNavigationDrawer = true
        })
        .simultaneousGesture(TapGesture(count: 3).onEnded {
            tapSuppressedUntil = Date().addingTimeInterval(0.8)
            model.revealFullscreenControlsTemporarily()
        }, including: model.selected != nil && model.effectiveReviewDisplayMode.isFullscreen ? .all : .subviews)
    }
    /// While studying, swipes belong to the card or to the whiteboard first.
    private var allowsNavigationSwipe: Bool {
        guard model.selected != nil else { return true }
        return !whiteboard && !model.reviewingInteractionBlocked && !(swipeReview && ReviewGestureConfiguration.load().takesNavigationSwipe)
    }
    /// One action of the study screen, as an icon at the top or as a line in its menu.
    @ViewBuilder private func reviewHeaderItem(_ item: ReviewHeaderItem, inMenu: Bool) -> some View {
        switch item {
        case .whiteboardTools: Group { whiteboardToolItems }.disabled(model.card == nil)
        case .eraser, .penColor, .whiteboardStylusOnly, .clearWhiteboard, .saveWhiteboard, .whiteboardVisibility:
            if item == .whiteboardVisibility ? whiteboardPreferences.enabled : whiteboard {
                Button { performReviewHeaderItem(item) } label: { reviewHeaderLabel(item, inMenu: inMenu) }
                    .disabled(reviewHeaderDisabled(item)).accessibilityIdentifier(reviewHeaderIdentifier(item))
            }
        case .autoAdvance where !inMenu:
            if offersAutoAdvance {
                Button(action: model.toggleAutoAdvance) { reviewHeaderLabel(item, inMenu: false) }
                    .disabled(model.card == nil).accessibilityIdentifier("review-autoAdvance").accessibilityAddTraits(model.autoAdvance ? .isSelected : [])
            }
        case .autoAdvance:
            if offersAutoAdvance {
                Toggle(AppText.localized("自動進行"), isOn: Binding(get: { model.autoAdvance }, set: { if $0 != model.autoAdvance { model.toggleAutoAdvance() } }))
                    .disabled(model.card == nil).accessibilityIdentifier("auto-advance-toggle")
            }
        case .flag:
            Menu {
                ForEach(0..<8, id: \.self) { flag in Button(model.flagLabels.name(flag)) { model.setCurrentFlag(flag) } }
            } label: { reviewHeaderLabel(item, inMenu: inMenu) }
                .disabled(model.card == nil).accessibilityIdentifier("review-flag")
        case .undo where !inMenu:
            Button(AppText.localized("取り消す"), action: undoStrokeOrReview).disabled(reviewHeaderDisabled(item))
                .accessibilityLabel(reviewUndoTitle).accessibilityIdentifier("review-undo")
        default:
            Button(role: item == .delete ? .destructive : nil) { performReviewHeaderItem(item) } label: { reviewHeaderLabel(item, inMenu: inMenu) }
                .disabled(reviewHeaderDisabled(item)).accessibilityIdentifier(reviewHeaderIdentifier(item))
        }
    }
    /// As upstream: while it runs, so that it can be stopped, or when the deck has times for it.
    private var offersAutoAdvance: Bool {
        model.autoAdvance || model.card.map { $0.options.questionSeconds > 0 || $0.options.answerSeconds > 0 } == true
    }
    @ViewBuilder private func reviewHeaderLabel(_ item: ReviewHeaderItem, inMenu: Bool) -> some View {
        let title = reviewHeaderTitle(item, inMenu: inMenu)
        if inMenu { Label(title, systemImage: reviewHeaderIcon(item)) }
        else { Image(systemName: reviewHeaderIcon(item)).accessibilityLabel(title) }
    }
    private func reviewHeaderTitle(_ item: ReviewHeaderItem, inMenu: Bool) -> String {
        switch item {
        case .undo: reviewUndoTitle
        case .redo: reviewRedoTitle
        case .whiteboard where inMenu && whiteboardPreferences.enabled: AppText.localized("手書きボードを無効にする")
        case .mark where model.card?.marked == true: AppText.localized("マークを外す")
        case .eraser where eraser: AppText.localized("消しゴムを終える")
        case .penColor: whiteboardToolPicker ? AppText.localized("ペンの色・道具を隠す") : AppText.localized("ペンの色・道具を表示")
        case .whiteboardVisibility: whiteboardPreferences.visible ? AppText.localized("手書きを隠す") : AppText.localized("手書きを表示")
        case .whiteboardStylusOnly where whiteboardPreferences.stylusOnly: AppText.localized("指でも描く")
        case .autoAdvance where model.autoAdvance: AppText.localized("自動進行を止める")
        default: item.title
        }
    }
    private func reviewHeaderIcon(_ item: ReviewHeaderItem) -> String {
        switch item {
        case .whiteboard where whiteboardPreferences.enabled: "pencil.tip.crop.circle.fill"
        case .mark where model.card?.marked == true: "star.fill"
        case .eraser where eraser: "eraser.fill"
        case .whiteboardVisibility where !whiteboardPreferences.visible: "eye.slash"
        case .whiteboardStylusOnly where whiteboardPreferences.stylusOnly: "hand.draw"
        case .autoAdvance where model.autoAdvance: "stop.circle"
        default: item.icon
        }
    }
    private func reviewHeaderIdentifier(_ item: ReviewHeaderItem) -> String {
        switch item {
        case .replay: "review-replay-audio"
        case .whiteboard: "whiteboard-toggle"
        case .speech: "review-speech-choice"
        case .edit: "review-edit-note"
        case .userAction: "template-actions-menu"
        case .hint: "template-hint-next"
        case .previousCardInfo: "review-previous-card-info"
        case .deckOptions: "review-deck-options"
        case .suspendNote: "review-suspend-note"
        case .delete: "review-delete-note"
        default: "review-" + item.rawValue
        }
    }
    private func reviewHeaderDisabled(_ item: ReviewHeaderItem) -> Bool {
        switch item {
        // As upstream, both are greyed out when there is nothing to take back or repeat.
        case .undo: model.busy || !model.profilesReady || !undoesStroke && undoStatus.undo.isEmpty
        case .redo: model.busy || !redoesStroke && undoStatus.redo.isEmpty
        case .addNote, .previousCardInfo, .browse, .statistics: model.busy
        case .penColor, .whiteboardVisibility, .whiteboardStylusOnly: model.card == nil
        // As upstream, there must be something to erase.
        case .eraser: model.card == nil || drawing.strokes.isEmpty && !eraser
        case .clearWhiteboard, .saveWhiteboard: model.card == nil || drawing.strokes.isEmpty
        case .replay, .whiteboard: model.card == nil
        default: model.busy || model.card == nil
        }
    }
    private func performReviewHeaderItem(_ item: ReviewHeaderItem) {
        switch item {
        case .replay: model.replay()
        case .whiteboard: updateWhiteboard { $0.toggleEnabled() }
        case .undo: undoStrokeOrReview()
        case .redo: redoStrokeOrReview()
        case .record: model.openReviewVoice()
        case .speech: model.openSpeechVoicePicker()
        case .addNote: model.editorRequest = EditorRequest(deckID: model.selected?.id ?? "0", reviewCardID: model.card?.id)
        case .mark: model.toggleCurrentMark()
        case .edit: if let card = model.card { model.editorRequest = EditorRequest(cardID: card.id, deckID: card.deckID) }
        case .userAction:
            templateActionKey = model.card?.mutationKey
            model.showingTemplateActions = true
        case .hint: model.showTemplateHint(all: false)
        case .allHints: model.showTemplateHint(all: true)
        case .tags: openCardAction(.tags)
        case .due: openCardAction(.due)
        case .reset: openCardAction(.reset)
        case .cardInfo: if let card = model.card { model.backendPage = BackendPageRequest(path: "card-info/" + card.id, title: AppText.localized("カード情報")) }
        case .previousCardInfo: model.showPreviousCardInfo()
        case .deckOptions: model.openDeckOptionsForReview()
        case .suspend: model.modifyCurrent { try await model.engine.suspend([$0.id]) }
        case .suspendNote: model.suspendCurrentNote()
        case .bury: model.modifyCurrent { try await model.engine.bury([$0.id]) }
        case .buryNote: model.modifyCurrent { try await model.engine.bury([$0.noteID], note: true) }
        case .delete: model.askToDeleteCurrentNote()
        case .eraser: performGesture(.eraser)
        case .penColor: performGesture(.penColor)
        case .whiteboardVisibility: performGesture(.whiteboardVisibility)
        case .whiteboardStylusOnly: performGesture(.whiteboardStylusOnly)
        case .clearWhiteboard: clearWhiteboard()
        case .saveWhiteboard: saveWhiteboardImage()
        case .browse: performGesture(.browse)
        case .statistics: openStatistics()
        case .whiteboardTools, .autoAdvance, .flag: break
        }
    }
    @ViewBuilder private var whiteboardToolItems: some View {
        let tools = toolbarConfiguration.menuTools(roomy: horizontalSizeClass != .compact)
        if whiteboardPreferences.enabled, tools.contains(.whiteboardVisibility) {
            Button(whiteboardPreferences.visible ? AppText.localized("手書きを隠す") : AppText.localized("手書きを表示")) { updateWhiteboard { $0.toggleVisible() } }
                .accessibilityIdentifier("whiteboard-visibility")
        }
        if whiteboard {
            if tools.contains(.penColor) {
                Button(whiteboardToolPicker ? AppText.localized("ペンの色・道具を隠す") : AppText.localized("ペンの色・道具を表示")) { toggleWhiteboardToolPicker() }
                    .accessibilityIdentifier("whiteboard-pen-palette")
            }
            // The general items take strokes first, so these would list the same command twice.
            if toolbarConfiguration.placement(.undo) == .disabled {
                Button(AppText.localized("手書きを取り消す")) { undoWhiteboardStroke() }
                    .disabled(!whiteboardHistory.canUndo)
                    .accessibilityIdentifier("whiteboard-undo")
            }
            if toolbarConfiguration.placement(.redo) == .disabled {
                Button(AppText.localized("手書きをやり直す")) { redoWhiteboardStroke() }
                    .disabled(!whiteboardHistory.canRedo)
                    .accessibilityIdentifier("whiteboard-redo")
            }
            Menu(AppText.localized("ブラシと太さ")) {
                Button(AppText.localized("現在のペンをブラシに追加")) { addCurrentWhiteboardBrush() }
                    .accessibilityIdentifier("whiteboard-add-brush")
                ForEach([1.0, 3.0, 6.0, 12.0, 24.0], id: \.self) { width in
                    Button(AppText.localized("太さ \(Int(width))pt"), systemImage: whiteboardPreferences.clampedStrokeWidth == width ? "checkmark" : "lineweight") {
                        eraser = false
                        updateWhiteboard { $0.setStrokeWidth(width) }
                    }
                }
                let brushes = whiteboardPreferences.brushes(dark: colorScheme == .dark)
                if !brushes.isEmpty {
                    ForEach(Array(brushes.enumerated()), id: \.offset) { offset, brush in
                        Button {
                            eraser = false
                            updateWhiteboard { $0.selectBrush(offset, dark: colorScheme == .dark) }
                        } label: {
                            brushLabel(offset, brush)
                        }.accessibilityIdentifier("whiteboard-brush-\(offset)")
                    }
                }
            }.accessibilityIdentifier("whiteboard-brushes-menu")
            let savedBrushes = whiteboardPreferences.brushes(dark: colorScheme == .dark)
            if !savedBrushes.isEmpty {
                Menu(AppText.localized("ブラシを現在の色と太さに変更")) {
                    ForEach(Array(savedBrushes.enumerated()), id: \.offset) { offset, brush in
                        Button { replaceWhiteboardBrush(offset) } label: { brushLabel(offset, brush) }
                            .accessibilityIdentifier("whiteboard-brush-replace-\(offset)")
                    }
                }.accessibilityIdentifier("whiteboard-brushes-replace-menu")
                Menu(AppText.localized("ブラシを削除")) {
                    ForEach(Array(savedBrushes.enumerated()), id: \.offset) { offset, brush in
                        Button(role: .destructive) { brushToDelete = offset } label: { brushLabel(offset, brush) }
                            .accessibilityIdentifier("whiteboard-brush-delete-\(offset)")
                    }
                }.accessibilityIdentifier("whiteboard-brushes-delete-menu")
            }
            if tools.contains(.eraser) { Toggle(AppText.localized("消しゴム"), isOn: $eraser).disabled(drawing.strokes.isEmpty && !eraser) }
            if tools.contains(.whiteboardStylusOnly) {
                Toggle(AppText.localized("Apple Pencilのみで描く"), isOn: Binding(get: { whiteboardPreferences.stylusOnly }, set: { value in updateWhiteboard { $0.stylusOnly = value } }))
                    .accessibilityIdentifier("whiteboard-stylus-only")
            }
            if tools.contains(.clearWhiteboard) { Button(AppText.localized("手書きを消す")) { clearWhiteboard() }.disabled(drawing.strokes.isEmpty) }
            if tools.contains(.saveWhiteboard) {
                Button(AppText.localized("手書きを画像で保存")) { saveWhiteboardImage() }
                    .disabled(drawing.strokes.isEmpty)
            }
        }
    }
    @ViewBuilder private var reviewHeaderControls: some View {
        reviewHeaderButtons
        reviewHeaderMenu
    }
    @ViewBuilder private var reviewHeaderButtons: some View {
        let shown = toolbarConfiguration.headerItems(roomy: horizontalSizeClass != .compact)
        ForEach(shown) { item in reviewHeaderItem(item, inMenu: false) }
    }
    private var reviewHeaderMenu: some View {
        Menu {
            // After the last card, undo and the items about past cards still work.
            ForEach(toolbarConfiguration.menuItems(roomy: horizontalSizeClass != .compact)) { item in reviewHeaderItem(item, inMenu: true) }
            // As upstream, a whiteboard in use can always be switched off, even without its own item.
            if whiteboardPreferences.enabled, toolbarConfiguration.placement(.whiteboard) == .disabled { reviewHeaderItem(.whiteboard, inMenu: true) }
        } label: { Image(systemName: "ellipsis.circle") }.disabled(model.busy).accessibilityIdentifier("reviewer-menu")
    }
    private var leaveReviewButton: some View {
        Button(AppText.localized("デッキ"), action: model.leave).disabled(model.busy || !model.profilesReady)
    }
    /// As upstream, the whole bar moves down with its setting. Without a card it stays at the top.
    private var reviewBarAtBottom: Bool {
        model.selected != nil && model.card != nil && !model.effectiveReviewDisplayMode.isFullscreen
            && reviewerToolbarPosition == ReviewerToolbarPosition.bottom.rawValue
    }
    @ViewBuilder private func bottomReviewBar(_ card: StudyCard) -> some View {
        if reviewBarAtBottom {
            HStack(spacing: 20) {
                leaveReviewButton.fixedSize()
                if !activeNavigationTitle.isEmpty { Text(activeNavigationTitle).font(.headline).lineLimit(1) }
                Spacer(minLength: 0)
                reviewStatusBar(card).fixedSize()
                Spacer(minLength: 0)
                // Unlike the navigation bar, a plain row has no overflow menu of its own.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 20) { reviewHeaderButtons }
                    ScrollView(.horizontal) { HStack(spacing: 20) { reviewHeaderButtons } }.scrollIndicators(.hidden)
                }.layoutPriority(1)
                reviewHeaderMenu
            }.imageScale(.large).padding(.horizontal).frame(minHeight: 48)
        } else { reviewStatusBar(card) }
    }
    @ToolbarContentBuilder private var navigationToolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            if model.selected != nil { leaveReviewButton }
            else { Button { model.showingNavigationDrawer = true } label: { Image(systemName: "sidebar.left") }.accessibilityLabel(AppText.localized("ナビゲーション")).accessibilityIdentifier("navigation-menu") }
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            if model.selected != nil {
                reviewHeaderControls
            } else {
                Button(action: { model.synchronize() }) { Image(systemName: "arrow.triangle.2.circlepath") }
                    .accessibilityLabel(AppText.localized("AnkiWebと同期")).accessibilityIdentifier("sync")
                    .disabled(model.busy || !model.profilesReady)
                Button { model.showingAccount = true } label: { Image(systemName: "person.crop.circle") }
                    .accessibilityLabel(AppText.localized("AnkiWebアカウント")).accessibilityIdentifier("ankiweb-account")
                    .disabled(model.busy || !model.profilesReady)
                Button { model.editorRequest = EditorRequest() } label: { Image(systemName: "plus") }.accessibilityLabel(AppText.localized("ノートを追加")).accessibilityIdentifier("add-note").disabled(model.busy || !model.profilesReady)
                Menu {
                    Button(AppText.localized("カードブラウザー"), systemImage: "rectangle.stack") { model.browserSearch = ""; model.showingBrowser = true }.accessibilityIdentifier("browser-open")
                    Button(AppText.localized("テキストからノートを追加"), systemImage: "text.badge.plus") { addingTextNote = true }
                        .accessibilityIdentifier("add-text-note")
                    Button(AppText.localized("共有の受信トレイ"), systemImage: "tray") { showingSharedInbox = true }
                        .accessibilityIdentifier("shared-inbox-menu")
                    Button(AppText.localized("プロファイル"), systemImage: "person.2") { model.showingProfiles = true }.accessibilityIdentifier("profiles-open")
                    Button(AppText.localized("共有デッキを取得"), systemImage: "arrow.down.circle") { model.showingSharedDecks = true }.accessibilityIdentifier("shared-decks")
                    Button(AppText.localized("統計"), systemImage: "chart.bar") { model.backendPage = BackendPageRequest(path: "graphs", title: AppText.localized("統計")) }.accessibilityIdentifier("statistics")
                    Button(AppText.localized("フィルターデッキを作成")) { filteredDeck = FilteredDeckRequest() }
                    Button(AppText.localized("画像穴埋めを追加"), systemImage: "rectangle.dashed") { addingOcclusion = true }.accessibilityIdentifier("add-occlusion")
                    Button(AppText.localized("ノートタイプ"), systemImage: "square.stack.3d.up") { model.showingNoteTypes = true }.accessibilityIdentifier("notetypes")
                    Button(AppText.localized("設定"), systemImage: "gearshape") { model.showingSettings = true }
                    Button(AppText.localized("バックアップとチェック"), systemImage: "externaldrive") { model.showingMaintenance = true }
                    Button(AppText.localized("デッキを作成"), systemImage: "folder.badge.plus") { renamingDeck = nil; deckName = ""; namingDeck = true }
                    Button(AppText.localized("デッキを取り込む"), systemImage: "square.and.arrow.down") { importing = true }
                    Button(AppText.localized("書き出す"), systemImage: "square.and.arrow.up") { exportRequest = ExportRequest() }.accessibilityIdentifier("export-open")
                    if !undoStatus.undo.isEmpty {
                        Button(AppText.localized("「\(String(undoStatus.undo))」を元に戻す"), systemImage: "arrow.uturn.backward", action: model.undo).accessibilityIdentifier("collection-undo")
                    }
                    if !undoStatus.redo.isEmpty {
                        Button(AppText.localized("「\(String(undoStatus.redo))」をやり直す"), systemImage: "arrow.uturn.forward", action: model.redo).accessibilityIdentifier("collection-redo")
                    }
                    Button(AppText.localized("更新"), systemImage: "arrow.clockwise", action: model.refresh)
                } label: { Image(systemName: "ellipsis.circle") }.disabled(model.busy || !model.profilesReady).accessibilityIdentifier("collection-menu")
            }
        }
    }
    private var reviewerOptionsPanel: some View {
        NavigationStack {
            List {
                ForEach(ReviewerPanelAction.allCases) { action in
                    Button(action.title) { pendingPanelAction = action; model.showingReviewerOptions = false }
                        .disabled(model.busy || !model.profilesReady).accessibilityIdentifier("review-option-" + action.rawValue)
                }
            }
            .accessibilityIdentifier("reviewer-options-list")
            .studyThemeSurface().navigationTitle(AppText.localized("カードの操作"))
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(AppText.localized("閉じる")) { model.showingReviewerOptions = false } } }
        }
    }
    private func finishReviewerPanelAction() {
        guard let action = pendingPanelAction else { return }
        pendingPanelAction = nil
        guard !model.busy else { return }
        switch action {
        case .edit: if let card = model.card { model.editorRequest = EditorRequest(cardID: card.id, deckID: card.deckID) }
        case .add: model.editorRequest = EditorRequest(deckID: model.selected?.id ?? "0", reviewCardID: model.card?.id)
        case .tags: openCardAction(.tags)
        case .due: openCardAction(.due)
        case .reset: openCardAction(.reset)
        case .info: if let card = model.card { model.backendPage = BackendPageRequest(path: "card-info/" + card.id, title: AppText.localized("カード情報")) }
        case .previousInfo: model.showPreviousCardInfo()
        case .deckOptions: model.openDeckOptionsForReview()
        case .delete: model.askToDeleteCurrentNote()
        case .mark: model.toggleCurrentMark()
        case .suspend: model.modifyCurrent { try await model.engine.suspend([$0.id]) }
        case .suspendNote: model.suspendCurrentNote()
        case .bury: model.modifyCurrent { try await model.engine.bury([$0.id]) }
        case .buryNote: model.modifyCurrent { try await model.engine.bury([$0.noteID], note: true) }
        case .undo: undoStrokeOrReview()
        case .redo: redoStrokeOrReview()
        case .replay: model.replay()
        case .voice: model.openReviewVoice()
        case .speech: model.openSpeechVoicePicker()
        case .whiteboard: updateWhiteboard { $0.toggleEnabled() }
        }
    }
    private var templateActionPicker: some View {
        NavigationStack {
            List(1...9, id: \.self) { number in
                Button(AppText.localized("ユーザー操作 \(number)")) {
                    pendingTemplateAction = number
                    model.showingTemplateActions = false
                }.accessibilityIdentifier("template-action-\(number)")
            }
            .studyThemeSurface().navigationTitle(AppText.localized("ユーザー操作"))
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(AppText.localized("キャンセル")) { model.showingTemplateActions = false } } }
        }
    }
    private func finishTemplateAction() {
        defer { pendingTemplateAction = nil; templateActionKey = nil }
        guard let number = pendingTemplateAction, model.card?.mutationKey == templateActionKey else { return }
        model.performTemplateAction(number)
    }
    private var sheetContent: some View {
        navigationContent
        .alert(AppText.localized("このブラシを削除しますか？"), isPresented: Binding(get: { brushToDelete != nil }, set: { if !$0 { brushToDelete = nil } })) {
            Button(AppText.localized("削除"), role: .destructive) {
                if let index = brushToDelete { updateWhiteboard { $0.removeBrush(at: index, dark: colorScheme == .dark) } }
                brushToDelete = nil
            }.accessibilityIdentifier("whiteboard-brush-delete-confirm")
            Button(AppText.localized("キャンセル"), role: .cancel) { brushToDelete = nil }
        }
        .sheet(isPresented: $model.showingNavigationDrawer, onDismiss: { model.finishNavigationSelection(); openPendingExternalRequest() }) { AppNavigationDrawerView(model: model) }
        .sheet(item: model.speechRequestBinding, onDismiss: { model.finishSpeechChoice(); openPendingExternalRequest() }) { request in
            ReviewSpeechVoiceView(model: model, request: request)
        }
        .sheet(isPresented: $model.showingTemplateActions, onDismiss: { finishTemplateAction(); openPendingExternalRequest() }) { templateActionPicker }
        .sheet(isPresented: $model.showingReviewerOptions, onDismiss: { finishReviewerPanelAction(); openPendingExternalRequest() }) { reviewerOptionsPanel }
        .sheet(isPresented: $model.showingNoteTypes, onDismiss: openPendingExternalRequest) { NoteTypeManagerView(model: model).presentationSizing(.page) }
        .sheet(isPresented: $model.showingSettings, onDismiss: openPendingExternalRequest) { SettingsView(model: model) }
        .sheet(isPresented: $model.showingMaintenance, onDismiss: openPendingExternalRequest) { MaintenanceView(model: model) }
        .sheet(item: $model.backendPage, onDismiss: { model.releaseClosedImport(); openPendingExternalRequest() }) { BackendPageView(model: model, request: $0) }
        .sheet(item: $model.editorRequest, onDismiss: {
            activeSharedEditorReceipt?.deferUntilRequested(); activeSharedEditorReceipt = nil
            openPendingExternalRequest()
        }) { NoteEditorView(model: model, request: $0) }
        .sheet(isPresented: $showingSharedInbox, onDismiss: openPendingExternalRequest) {
            SharedInboxView(inbox: sharedInbox, profileName: model.currentProfile.name) { entry in
                guard model.profilesReady, !model.busy, !model.isSyncing else { return }
                prepareSharedEntry(entry)
                showingSharedInbox = false
            }
        }
        .sheet(isPresented: Binding(get: { model.showingProfiles }, set: {
            if model.showingProfiles != $0 { model.showingProfiles = $0 }
        }), onDismiss: openPendingExternalRequest) { ProfileManagerView(model: model) }
        .sheet(isPresented: $model.showingSharedDecks, onDismiss: {
            if model.downloadedDeck != nil { model.importDownloadedDeck() } else { openPendingExternalRequest() }
        }) { SharedDeckBrowserView(model: model) }
        .sheet(isPresented: $model.showingBrowser, onDismiss: {
            browserLinkSearch = nil; browserSessionActive = false; openPendingExternalRequest()
        }) { BrowserView(model: model, initialSearch: browserLinkSearch).onAppear { browserSessionActive = true } }
        .sheet(item: $model.cardActionRequest, onDismiss: openPendingExternalRequest) { ReviewCardActionsView(model: model, request: $0) }
        .sheet(item: $deckDescription, onDismiss: openPendingExternalRequest) { DeckDescriptionView(model: model, request: $0) }
        .sheet(item: $customStudy, onDismiss: openPendingExternalRequest) { CustomStudyView(model: model, request: $0) }
        .sheet(item: $filteredDeck, onDismiss: openPendingExternalRequest) { FilteredDeckView(model: model, request: $0) }
        .sheet(item: $reminderDeck, onDismiss: openPendingExternalRequest) { request in
            NavigationStack {
                ReviewReminderSettingsView(model: model, initialDeckID: request.deck.id)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(AppText.localized("閉じる")) { reminderDeck = nil }.accessibilityIdentifier("reminder-close")
                        }
                    }
            }
        }
        .sheet(isPresented: $addingOcclusion, onDismiss: {
            receivedOcclusionFile?.receipt?.deferUntilRequested()
            receivedOcclusionFile = nil; openPendingExternalRequest()
        }) { ImageOcclusionEntryView(model: model, initialFile: receivedOcclusionFile?.file, sharedReceipt: receivedOcclusionFile?.receipt) }
        .sheet(isPresented: $addingTextNote, onDismiss: openPendingExternalRequest) {
            SharedTextEntryView { draft in
                guard addingTextNote else { return }
                pendingNoteActions.append(.edit(EditorRequest(initialDraft: draft)))
                addingTextNote = false
            }
        }
        .sheet(isPresented: $model.showingAccount, onDismiss: openPendingExternalRequest) { AccountView(model: model) }
        .sheet(item: $incomingFileReview, onDismiss: {
            activeIncomingReceipt?.deferUntilRequested(); activeIncomingReceipt = nil
            openPendingExternalRequest()
        }) { request in
            IncomingImportView(model: model, file: request.file) { action in
                let file = request.file
                guard incomingFileReview?.id == file.id, model.profilesReady, !model.busy, !model.isSyncing else { return }
                switch action {
                case .importDocument:
                    guard [.deck, .collection, .text].contains(file.kind) else { return }
                    model.importFile(file.url, retaining: file, sharedReceipt: request.receipt)
                case .attachToNote:
                    guard [.image, .audio, .video].contains(file.kind) else { return }
                    pendingNoteActions.append(.edit(EditorRequest(initialDraft: request.draft, incomingMedia: file, sharedReceipt: request.receipt)))
                case .imageOcclusion:
                    guard file.kind == .image else { return }
                    pendingNoteActions.append(.occlusion(request))
                }
                activeIncomingReceipt = nil // Ownership moves to the import/editor.
                incomingFileReview = nil
            }
        }
    }
    private var deckDialogContent: some View {
        sheetContent
        .alert(renamingDeck == nil ? AppText.localized("デッキを作成") : AppText.localized("デッキ名を変更"), isPresented: $namingDeck) {
            TextField(AppText.localized("デッキ名"), text: $deckName)
            Button(AppText.localized("保存")) {
                if let deck = renamingDeck { model.renameDeck(deck, name: deckName) }
                else { model.createDeck(deckName) }
            }.disabled(deckName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button(AppText.localized("キャンセル"), role: .cancel) {}
        }
        .sheet(item: $exportRequest, onDismiss: openPendingExternalRequest) { ExportView(model: model, request: $0) }
        .sheet(item: $subdeckParent, onDismiss: openPendingExternalRequest) { parent in
            DeckCreationForm(parentName: parent.fullName) { name in
                _ = try await model.engine.createDeckForSelection(name, parentID: parent.id)
                model.refresh()
            }
        }
        .confirmationDialog(AppText.localized("デッキオプション"), isPresented: Binding(get: { model.deckOptionsTargets.count > 1 }, set: { if !$0, !model.deckOptionsTargets.isEmpty { model.deckOptionsTargets = [] } }), titleVisibility: .visible) {
            ForEach(model.deckOptionsTargets) { target in
                Button(target.name) { model.deckOptionsTargets = []; openDeckOptions(target) }.accessibilityIdentifier("review-deck-options-" + target.id)
            }
            Button(AppText.localized("キャンセル"), role: .cancel) { model.deckOptionsTargets = [] }
        }
        .onChange(of: model.deckOptionsTargets.count) { _, count in
            guard count == 1, let target = model.deckOptionsTargets.first else { return }
            model.deckOptionsTargets = []
            openDeckOptions(target)
        }
        .confirmationDialog(AppText.localized("デッキとカードを削除しますか？"), isPresented: Binding(get: { deletingDeck != nil }, set: { if !$0 { deletingDeck = nil } }), presenting: deletingDeck) { deck in
            Button(AppText.localized("削除"), role: .destructive) { model.deleteDeck(deck); deletingDeck = nil }
                .accessibilityIdentifier("deck-delete-confirm")
        } message: { _ in Text(AppText.localized("子デッキと関連するカードも削除します。バックアップを保存してから削除します。")) }
    }
    private var syncDialogContent: some View {
        deckDialogContent
        .alert(AppText.localized("従量課金の回線です"), isPresented: Binding(get: { model.meteredSyncPrompt }, set: { if model.meteredSyncPrompt != $0 { model.meteredSyncPrompt = $0 } })) {
            Button(AppText.localized("続ける")) { model.meteredSyncPrompt = false; model.synchronize(allowMeteredThisTime: true) }.accessibilityIdentifier("metered-sync-continue")
            Button(AppText.localized("今後は確認しない")) { model.meteredSyncPrompt = false; model.allowMeteredSyncAlways() }
            Button(AppText.localized("キャンセル"), role: .cancel) {}
        } message: { Text(AppText.localized("モバイル回線などで同期すると、データ通信量がかかる場合があります。")) }
        .confirmationDialog(AppText.localized("同期するデータを選択"), isPresented: Binding(get: { model.chooseFullSync && !model.busy && phase == .active }, set: {
            // SwiftUI can repeat its dismissal write while updating the view.
            // Publishing the same state again would invalidate that update.
            if model.chooseFullSync != $0 { model.chooseFullSync = $0 }
        }), titleVisibility: .visible) {
            if let decision = model.syncDecision {
                if decision.canDownload { Button(AppText.localized("AnkiWebのデータをこのiPadにダウンロード"), role: .destructive) { model.confirmDirection = false } }
                if decision.canUpload { Button(AppText.localized("このiPadのデータをAnkiWebにアップロード"), role: .destructive) { uploadConfirmation = ""; model.confirmDirection = true } }
                Button(AppText.localized("キャンセル"), role: .cancel) { model.syncDecision = nil }
            }
        } message: { Text((model.syncDecision?.localSummary ?? "") + AppText.localized("\n一方のコレクション全体を使う必要があります。置き換える側だけの変更は失われます。")) }
        .alert(AppText.localized("データを置き換えますか？"), isPresented: Binding(get: { model.confirmDirection != nil }, set: { if !$0, model.confirmDirection != nil { model.confirmDirection = nil } })) {
            if let upload = model.confirmDirection {
                if upload { TextField(AppText.localized("アップロード と入力"), text: $uploadConfirmation) }
                Button(AppText.localized("置き換えて同期"), role: .destructive) {
                    model.fullSync(upload: upload)
                    model.confirmDirection = nil
                    uploadConfirmation = ""
                }.disabled(upload && uploadConfirmation != AppText.localized("アップロード"))
            }
            Button(AppText.localized("キャンセル"), role: .cancel) { uploadConfirmation = ""; model.confirmDirection = nil; model.syncDecision = nil }
        } message: { Text((model.syncDecision?.localSummary ?? "") + "\n" + (model.confirmDirection == true ? AppText.localized("AnkiWebのコレクション全体を、このiPadのデータで置き換えます。AnkiWebだけにある変更は失われます。続ける場合は「アップロード」と入力してください。") : AppText.localized("このiPadのコレクションをAnkiWebのデータで置き換えます。取り込み前のローカルバックアップを保存します。"))) }
    }
    private var importExportContent: some View {
        syncDialogContent
        .fileImporter(isPresented: $importing, allowedContentTypes: [UTType(filenameExtension: "apkg") ?? .data, UTType(filenameExtension: "colpkg") ?? .data, .commaSeparatedText, .tabSeparatedText, .plainText]) { result in
            switch result {
            case .success(let url):
                if url.pathExtension.lowercased() == "colpkg" { model.pendingCollectionImport = url }
                else { model.importFile(url) }
            case .failure(let error): model.error = error.localizedDescription
            }
        }
        .confirmationDialog(AppText.localized("コレクションを置き換えますか？"), isPresented: Binding(get: { model.pendingCollectionImport != nil }, set: { if !$0, model.pendingCollectionImport != nil { model.pendingCollectionImport = nil } })) {
            if let url = model.pendingCollectionImport { Button(AppText.localized("バックアップして置き換える"), role: .destructive) { model.importFile(url); model.pendingCollectionImport = nil } }
        } message: { Text(AppText.localized("現在のコレクションを読み込むファイルで置き換えます。現在のデータはバックアップに保存します。")) }
        .sheet(isPresented: Binding(get: { model.exportURL != nil }, set: { if !$0, model.exportURL != nil { model.exportURL = nil } }), onDismiss: openPendingExternalRequest) {
            if let url = model.exportURL { ShareSheet(url: url) }
        }
    }
    private var errorContent: some View {
        importExportContent
        .alert(AppText.localized("処理できませんでした"), isPresented: Binding(get: { model.error != nil && !model.showingAccount }, set: { if !$0 && model.error != nil { model.error = nil } })) {
            Button(AppText.localized("閉じる"), role: .cancel) { model.error = nil }
        } message: { Text(model.error ?? "") }
        .sheet(isPresented: Binding(get: { model.openProblem != nil }, set: { if !$0, model.openProblem != nil { model.openProblem = nil } })) {
            CollectionRecoveryView(model: model, problem: model.openProblem ?? "")
        }
        .modifier(BackupReminderPrompt(model: model) { exportRequest = ExportRequest() })
    }
    private func openDeckOptions(_ target: DeckOptionsTarget) {
        if target.filtered { filteredDeck = FilteredDeckRequest(deckID: target.id) }
        else { model.backendPage = BackendPageRequest(path: "deck-options/" + target.id, title: AppText.localized("デッキオプション")) }
    }
    private func browseCards(_ deck: Deck) {
        model.run {
            try await model.engine.select(deck.id)
            model.browserSearch = ""; model.browserDeckID = deck.id
            model.showingBrowser = true
        }
    }
    private func openPendingReminder() {
        guard model.profilesReady, !model.busy, phase == .active,
              !model.reviewingInteractionBlocked, let target = notificationRoute.take() else { return }
        guard model.profileRegistry.profiles.contains(where: { $0.id == target.profileID }) else {
            model.error = AppText.localized("通知のプロファイルが見つかりません。削除済みの可能性があります。")
            return
        }
        openingReminder = true
        Task {
            defer { openingReminder = false; openPendingExternalRequest() }
            do {
                try await model.switchProfile(target.profileID)
                guard let deckID = target.deckID else {
                    if model.selected != nil { model.leave() }
                    return
                }
                // The route leaves the current session itself; leaving here would keep it from opening.
                guard try await model.engine.decks().contains(where: { $0.id == deckID }) else {
                    throw EngineError(message: AppText.localized("通知のデッキが見つかりません。削除済みの可能性があります。"))
                }
                try await model.openWidgetRoute(WidgetRoute(profileID: target.profileID, deckID: deckID, destination: .review))
            } catch { model.error = error.localizedDescription }
        }
    }
    private var canPresentExternalRequest: Bool {
        model.profilesReady && !model.busy && !model.isSyncing && phase == .active
            && !model.reviewingInteractionBlocked && !localCollectionPresentationActive
            && !model.chooseFullSync && model.confirmDirection == nil && !model.meteredSyncPrompt
            && !openingReminder && !browserSessionActive && notificationRoute.target == nil
    }
    #if DEBUG
    private var incomingInspection: String {
        let window = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first(where: \.isKeyWindow)
        let controller = window?.rootViewController?.presentedViewController
        let presented = controller.map { String(describing: type(of: $0)) } ?? "none"
        return "model=\(ObjectIdentifier(model));profilesReady=\(model.profilesReady);busy=\(model.busy);syncing=\(model.isSyncing);phase=\(phase);canPresent=\(canPresentExternalRequest);reviewBlocked=\(model.reviewingInteractionBlocked);localPresentation=\(localCollectionPresentationActive);copies=\(incomingFileCopies);queued=\(incomingFiles.count);review=\(incomingFileReview != nil);presented=\(presented)"
    }
    #endif
    private func traceIncoming(_ stage: String) {
        #if DEBUG
        guard UITestIsolation.namespace() != nil,
              ProcessInfo.processInfo.arguments.contains("--uitest-browser-input-trace") else { return }
        NSLog("incoming.file.trace phase=%@ %@", stage, incomingInspection)
        #endif
    }
    private func openPendingExternalRequest() {
        traceIncoming("presentation.check")
        guard pendingWidgetRoute != nil || quickActions.pending != nil || !incomingFiles.isEmpty || !pendingNoteActions.isEmpty || browserLinks.pending != nil || sharedInbox.nextAutomaticEntry != nil,
              canPresentExternalRequest else { return }
        let window = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first(where: \.isKeyWindow)
        // Model bindings can clear before a sheet's dismissal animation ends.
        // Its onDismiss retries after the real controller has gone away.
        guard let root = window?.rootViewController, root.presentedViewController == nil else { return }
        if let route = pendingWidgetRoute {
            pendingWidgetRoute = nil
            Task {
                guard canPresentExternalRequest else {
                    if pendingWidgetRoute == nil { pendingWidgetRoute = route }
                    return
                }
                do { try await model.openWidgetRoute(route) }
                catch { model.error = error.localizedDescription }
                openPendingExternalRequest()
            }
            return
        }
        if let action = quickActions.take() {
            Task {
                do { try await model.openQuickAction(action) }
                catch { model.error = error.localizedDescription }
                openPendingExternalRequest()
            }
            return
        }
        if !pendingNoteActions.isEmpty {
            switch pendingNoteActions.removeFirst() {
            case .edit(let request): activeSharedEditorReceipt = request.sharedReceipt; model.editorRequest = request
            case .occlusion(let file): receivedOcclusionFile = file; addingOcclusion = true
            }
            return
        }
        if !incomingFiles.isEmpty {
            let request = incomingFiles.removeFirst()
            activeIncomingReceipt = request.receipt
            incomingFileReview = request
            traceIncoming("presentation.requested")
            return
        }
        guard incomingFileCopies == 0 else { return }
        if let request = browserLinks.take(canPresent: true) {
            browserLinkSearch = request.search
            model.showingBrowser = true
        } else if let entry = sharedInbox.nextAutomaticEntry {
            prepareSharedEntry(entry)
            openPendingExternalRequest()
        }
    }
    private func prepareSharedEntry(_ entry: SharedInboxEntry) {
        guard entry.transfer.attachments.count <= 1, let receipt = sharedInbox.begin(entry) else { return }
        let draft = entry.transfer.text.map { IncomingNoteDraft(subject: $0.subject, text: $0.text, tags: $0.tags, isHTML: $0.isHTML) }
        guard let attachment = entry.transfer.attachments.first else {
            if let draft { pendingNoteActions.append(.edit(EditorRequest(initialDraft: draft, sharedReceipt: receipt))) }
            else { receipt.deferUntilRequested() }
            return
        }
        incomingFileCopies += 1
        Task {
            defer { incomingFileCopies -= 1; openPendingExternalRequest() }
            do {
                let file = try await IncomingImportStager.shared.copy(entry.file(attachment), name: attachment.originalName, typeIdentifier: attachment.typeIdentifier)
                incomingFiles.append(ReceivedRequest(file: file, receipt: receipt, draft: draft))
            } catch {
                receipt.deferUntilRequested()
                model.error = error.localizedDescription
            }
        }
    }
    private func receiveDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first, let type = ShareProviderFile.documentType(provider) else { return false }
        incomingFileCopies += 1
        ShareProviderFile.start(provider, type: type) { result in
            Task { @MainActor in
                do {
                    let received = try result.get()
                    let file = try await IncomingImportStager.shared.copy(received.file.url, name: received.file.name, typeIdentifier: received.file.typeIdentifier)
                    withExtendedLifetime(received) {}
                    incomingFiles.append(ReceivedRequest(file: file))
                } catch { model.error = error.localizedDescription }
                incomingFileCopies -= 1
                openPendingExternalRequest()
            }
        }
        return true
    }
    /// Ends at once, because the sync shows its own progress.
    @MainActor private func pullToSync() async {
        guard !model.busy, model.profilesReady else { return }
        model.synchronize()
    }
    private func receiveExternalURL(_ url: URL) {
        if let route = WidgetRoute(url: url) {
            pendingWidgetRoute = route
            openPendingExternalRequest()
        } else if url.isFileURL {
            traceIncoming("receive.file")
            incomingFileCopies += 1
            Task {
                traceIncoming("copy.begin")
                do {
                    let file = try await IncomingImportStager.shared.copy(url)
                    incomingFiles.append(ReceivedRequest(file: file))
                    traceIncoming("copy.end")
                } catch {
                    model.error = error.localizedDescription
                    traceIncoming("copy.error")
                }
                incomingFileCopies -= 1
                openPendingExternalRequest()
            }
        } else if let draft = IncomingNoteDraft(url: url) {
            guard ExternalAPIPreferences.isEnabled() else {
                model.error = AppText.localized("外部連携URLは設定で無効になっています。")
                return
            }
            pendingNoteActions.append(.edit(EditorRequest(initialDraft: draft)))
            openPendingExternalRequest()
        } else if BrowserLink(url: url) != nil {
            guard ExternalAPIPreferences.isEnabled() else {
                model.error = AppText.localized("外部連携URLは設定で無効になっています。")
                return
            }
            if browserLinks.receive(url) { openPendingExternalRequest() }
        }
    }
    private var observedContent: some View {
        errorContent
        .onReceive(model.$decks) { decks in
            guard model.profilesReady else { return }
            let engine = model.engine
            Task {
                // The menu simply omits the command if this lookup fails.
                let ids = (try? await engine.decksWithBuriedCards(decks)) ?? []
                let status = (try? await engine.browserUndoStatus()) ?? BrowserUndoStatus()
                if model.engine === engine { buriedDecks = ids; undoStatus = status }
            }
        }
        // Flags and marks change the last operation without reloading the deck list, and so may the card's own scripts.
        .onChange(of: [model.card?.mutationKey ?? "", String(model.card?.flag ?? 0), String(model.card?.marked ?? false)]) { _, _ in
            guard !model.busy, model.selected != nil else { return }
            refreshUndoStatus()
        }
        .onChange(of: model.busy) { _, busy in
            guard !busy, model.selected != nil else { return }
            refreshUndoStatus()
        }
        .task { traceIncoming("root.task"); model.bootstrap(); sharedInbox.refresh(); openPendingReminder(); openPendingExternalRequest(); model.requestAutomaticSync(.foreground) }
        .onChange(of: sharedInbox.entries.map(\.id)) { _, _ in openPendingExternalRequest() }
        .onOpenURL(perform: receiveExternalURL)
        .onChange(of: quickActions.pending) { _, action in if action != nil { openPendingExternalRequest() } }
        .onChange(of: canPresentExternalRequest) { _, ready in if ready { openPendingExternalRequest() } }
        .onChange(of: model.currentProfileID) { _, _ in model.requestAutomaticSync(.foreground) }
        .onChange(of: localCollectionPresentationActive) { _, active in
            model.collectionPresentationActive = active
            if !active { model.processPendingAutomaticSync() }
        }
        .onChange(of: notificationRoute.target) { _, _ in openPendingReminder() }
        .onChange(of: model.profilesReady) { _, _ in openPendingReminder() }
        .onChange(of: model.busy) { _, busy in if !busy { openPendingReminder() } }
        .onChange(of: phase) { _, value in
            if value == .inactive { model.pauseReviewScene() }
            if value == .background { model.replayStop(); model.requestAutomaticSync(.background) }
            if value == .active { sharedInbox.refresh(); model.scheduleWidgetRefresh(force: true); model.resumeReviewScene(); openPendingReminder(); model.requestAutomaticSync(.foreground) }
        }
        .onChange(of: model.reviewingInteractionBlocked) { _, blocked in
            if blocked { model.pauseReviewInteraction() } else { model.resumeReviewInteraction(); model.scheduleConditionalReminderRefresh(); openPendingReminder(); model.processPendingAutomaticSync() }
        }
        .alert(AppText.localized("学習の区切り"), isPresented: Binding(get: { model.timeboxReport != nil && !model.busy && phase == .active }, set: { if !$0, model.timeboxReport != nil { model.timeboxReport = nil } })) {
            Button(AppText.localized("続ける")) { model.timeboxReport = nil }.accessibilityIdentifier("timebox-continue")
            Button(AppText.localized("学習を終了")) { model.leave() }.accessibilityIdentifier("timebox-finish")
        } message: { Text(model.timeboxReport?.message ?? "") }
        .alert(AppText.localized("ノートを削除しますか？"), isPresented: Binding(get: { model.noteDeletion != nil }, set: { if !$0, model.noteDeletion != nil { model.noteDeletion = nil } }), presenting: model.noteDeletion) { request in
            Button(AppText.localized("削除"), role: .destructive) { model.deleteNote(request) }.accessibilityIdentifier("review-delete-confirm")
            Button(AppText.localized("キャンセル"), role: .cancel) {}
        } message: { Text(AppText.localized("このノートとすべてのカードを削除します。") + ($0.question.isEmpty ? "" : "\n" + $0.question)) }
        .alert(AppText.localized("自動進行"), isPresented: Binding(get: { model.timedReminder }, set: { if model.timedReminder != $0 { model.timedReminder = $0 } })) { Button(AppText.localized("閉じる"), role: .cancel) {} } message: { Text(AppText.localized("カードの表示時間が終了しました。解答または評価を選んでください。")) }
    }
    private func refreshUndoStatus() {
        let engine = model.engine
        Task { if let status = try? await engine.browserUndoStatus(), model.engine === engine { undoStatus = status } }
    }
    private var localCollectionPresentationActive: Bool {
        model.openProblem != nil || model.backupReminderDue || importing || addingOcclusion || addingTextNote || showingSharedInbox || customStudy != nil || filteredDeck != nil || deckDescription != nil
            || reminderDeck != nil || namingDeck || deletingDeck != nil || exportRequest != nil || subdeckParent != nil || !model.deckOptionsTargets.isEmpty || model.pendingCollectionImport != nil || incomingFileReview != nil
    }
    private var deckList: some View {
        themedDeckList.refreshable { await pullToSync() }.scrollContentBackground(.hidden).background {
            GeometryReader { geometry in
                if let image = currentDeckBackground {
                    Image(uiImage: image).resizable().scaledToFill()
                        .frame(width: geometry.size.width, height: geometry.size.height).clipped()
                        .allowsHitTesting(false).accessibilityHidden(true)
                } else { Color(uiColor: activeTheme.nativeBackground) }
            }
        }
        .onDrop(of: [UTType.data, .fileURL], isTargeted: nil, perform: receiveDrop)
    }
    private var currentDeckBackground: UIImage? { model.profilesReady && deckBackgroundRoot == model.engine.root ? deckBackgroundImage : nil }
    private var deckRowBackground: Color? { currentDeckBackground == nil ? nil : .clear }
    private var themedDeckList: some View {
        List {
            if let error = deckBackgroundError, deckBackgroundRoot == model.engine.root {
                Text(error).foregroundStyle(.secondary).listRowBackground(deckRowBackground)
            }
            if let warning = model.reminderUpdateError { Text(warning).foregroundStyle(.secondary) }
            Section {
                ForEach(Deck.visible(model.decks, search: deckSearch)) { deck in
                    HStack(spacing: 0) {
                        if deck.hasChildren {
                            Button { model.toggleDeckCollapsed(deck) } label: {
                                Image(systemName: deck.collapsed ? "chevron.right" : "chevron.down")
                                    .frame(width: 36, height: 44).contentShape(Rectangle())
                            }
                            .buttonStyle(.borderless)
                        .accessibilityLabel(deck.collapsed ? AppText.localized("\(deck.name)を展開") : AppText.localized("\(deck.name)を折りたたむ"))
                            .accessibilityValue(deck.collapsed ? AppText.localized("折りたたみ") : AppText.localized("展開"))
                            .accessibilityIdentifier("deck-collapse-\(deck.id)")
                            .disabled(model.busy || !model.profilesReady)
                        } else { Color.clear.frame(width: 36, height: 1).accessibilityHidden(true) }
                        Button { model.select(deck) } label: {
                            HStack(alignment: .firstTextBaseline) {
                                Text(deck.name).foregroundStyle(.primary)
                                    .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
                                Spacer()
                                Text("\(deck.newCount)").foregroundStyle(activeTheme == .eink ? Color.primary : .blue).monospacedDigit()
                                Text("\(deck.learnCount)").foregroundStyle(activeTheme == .eink ? Color.primary : .orange).monospacedDigit()
                                Text("\(deck.reviewCount)").foregroundStyle(activeTheme == .eink ? Color.primary : .green).monospacedDigit()
                            }.padding(.vertical, 8).frame(maxWidth: .infinity).contentShape(Rectangle())
                        }.buttonStyle(.borderless).disabled(model.busy || !model.profilesReady).accessibilityIdentifier("deck-\(deck.id)")
                        .accessibilityAddTraits(deck.isSelected ? .isSelected : [])
                        .contextMenu {
                            Button(AppText.localized("ノートを追加")) { model.editorRequest = EditorRequest(deckID: deck.id) }.accessibilityIdentifier("deck-add-note-\(deck.id)")
                            Button(AppText.localized("カードを一覧表示")) { browseCards(deck) }.accessibilityIdentifier("deck-browse-\(deck.id)")
                            if deck.filtered {
                                Button(AppText.localized("フィルターデッキを編集")) { filteredDeck = FilteredDeckRequest(deckID: deck.id) }
                                Button(AppText.localized("フィルターデッキを再構築")) { model.run { _ = try await model.engine.call("SchedulerService.RebuildFilteredDeck", ["did": deck.id]); try await model.reloadAfterEditing() } }
                                Button(AppText.localized("フィルターデッキを空にする")) { model.run { _ = try await model.engine.call("SchedulerService.EmptyFilteredDeck", ["did": deck.id]); try await model.reloadAfterEditing() } }
                            }
                            Button(AppText.localized("名前を変更")) { renamingDeck = deck; deckName = deck.fullName; namingDeck = true }
                            if !deck.filtered {
                                Button(AppText.localized("サブデッキを作成")) { subdeckParent = deck }.accessibilityIdentifier("deck-add-child-\(deck.id)")
                            }
                            // A filtered deck has its own editor, listed above.
                            if !deck.filtered { Button(AppText.localized("デッキオプション")) { model.backendPage = BackendPageRequest(path: "deck-options/" + deck.id, title: AppText.localized("デッキオプション")) } }
                            if !deck.filtered { Button(AppText.localized("カスタム学習")) { customStudy = CustomStudyRequest(deck: deck) } }
                            Button(AppText.localized("書き出す")) { exportRequest = ExportRequest(deckID: deck.id) }.accessibilityIdentifier("deck-export-\(deck.id)")
                            if buriedDecks.contains(deck.id) {
                                Button(AppText.localized("今日非表示にしたカードを戻す")) { model.run { try await model.engine.unburyDeck(deck.id); try await model.reloadAfterEditing() } }
                                    .accessibilityIdentifier("deck-unbury-\(deck.id)")
                            }
                            // iPadOS lets only the Shortcuts app put a link on the Home Screen.
                            Button(AppText.localized("ホーム画面用のリンクをコピー")) {
                                UIPasteboard.general.url = WidgetRoute(profileID: model.currentProfileID, deckID: deck.id, destination: .review).url
                                copiedDeckLink = true
                            }.accessibilityIdentifier("deck-link-\(deck.id)")
                            if !deck.filtered { Button(AppText.localized("デッキの説明")) { deckDescription = DeckDescriptionRequest(deck: deck) } }
                            Button(AppText.localized("学習リマインダー")) { reminderDeck = CustomStudyRequest(deck: deck) }.accessibilityIdentifier("deck-reminder-\(deck.id)")
                            Button(AppText.localized("統計")) { model.run { try await model.engine.select(deck.id); model.backendPage = BackendPageRequest(path: "graphs", title: AppText.localized("統計")) } }
                            Button(AppText.localized("削除"), role: .destructive) { deletingDeck = deck }
                        }
                    }.padding(.leading, CGFloat(deck.level) * 16)
                        .listRowBackground(deck.isSelected
                            ? activeTheme.selectedDeckBackground.opacity(currentDeckBackground == nil ? 1 : 114.0 / 255)
                            : deckRowBackground)
                }
            } header: { Text(AppText.localized("デッキ                         新規 · 学習 · 復習")) }
            .listRowBackground(deckRowBackground)
            Section {
                if let account = model.account {
                    Text(account.username).font(.subheadline)
                    if let date = model.lastSync { Text(AppText.localized("最終同期: \(date.formatted(.dateTime.locale(AppText.locale)))")).font(.caption).foregroundStyle(.secondary) }
                    #if DEBUG
                    if ProcessInfo.processInfo.arguments.contains("--uitest-sync-timing"), let date = model.lastSync {
                        Text(String(date.timeIntervalSince1970)).accessibilityIdentifier("sync-completed-at")
                    }
                    if ProcessInfo.processInfo.arguments.contains("--uitest-sync-timing"), let date = model.debugBackgroundSyncCompletedAt {
                        Text(String(date.timeIntervalSince1970)).accessibilityIdentifier("background-sync-completed-at")
                    }
                    #endif
                } else {
                    Button(AppText.localized("AnkiWebにログイン")) { model.showingAccount = true }.accessibilityIdentifier("login-entry")
                }
                if !model.syncStatus.isEmpty { Text(model.syncStatus).font(.caption).foregroundStyle(.secondary) }
                if model.syncDecision != nil {
                    Text(AppText.localized("同期方向の確認が必要です")).accessibilityIdentifier("sync-direction-pending")
                } else if model.localSyncState?.hasChanges == true {
                    if showSyncStatusBadge {
                        let oneWay = model.localSyncState?.schemaChanged == true && model.localSyncState?.neverSynced == false
                        Label(oneWay ? AppText.localized("次の同期では、一方の内容で全体を置き換える必要があります") : AppText.localized("未同期の変更があります"),
                              systemImage: oneWay ? "exclamationmark.arrow.triangle.2.circlepath" : "arrow.triangle.2.circlepath").accessibilityIdentifier("sync-local-changes")
                    }
                } else if model.mediaSyncPending {
                    Text(AppText.localized("同期が完了していません")).font(.caption).accessibilityIdentifier("sync-media-pending")
                } else if model.localSyncState?.neverSynced == true {
                    Text(AppText.localized("まだ同期していません")).font(.caption)
                } else if showSyncStatusBadge, let status = model.serverSyncStatus, status == .normalSync || status == .fullSync {
                    Label(status == .normalSync ? AppText.localized("サーバーに新しい変更があります") : status.title, systemImage: "arrow.triangle.2.circlepath")
                        .accessibilityIdentifier("sync-server-changes")
                } else if model.localSyncState == nil && !model.busy {
                    Text(AppText.localized("ローカルの同期状態を確認できませんでした")).font(.caption)
                }
                Button(AppText.localized(".apkgファイルを取り込む"), systemImage: "square.and.arrow.down") { importing = true }.disabled(model.busy || !model.profilesReady)
                Text(AppText.localized("AnkiDroidまたはAnkiから書き出したデッキを読み込めます。"))
                    .font(.footnote).foregroundStyle(.secondary)
            }.listRowBackground(deckRowBackground)
        }
        .searchable(text: $deckSearch, prompt: AppText.localized("デッキを検索"))
        .searchFocused($deckSearchFocused)
        .alert(AppText.localized("リンクをコピーしました"), isPresented: $copiedDeckLink) {
            Button(AppText.localized("閉じる"), role: .cancel) {}
        } message: { Text(AppText.localized("「ショートカット」アプリで「URLを開く」に貼り付け、ホーム画面に追加すると、このデッキの学習をすぐに開けます。")) }
        .task(id: serverStatusKey) { if showSyncStatusBadge, phase == .active { await model.refreshServerSyncStatus() } }
    }
    /// The server is asked again after a sync, a local change, or a return to the app.
    private var serverStatusKey: [String] {
        [String(showSyncStatusBadge), String(phase == .active), model.account?.hkey ?? "", String(model.busy || model.isSyncing), String(model.localSyncState?.hasChanges ?? true), model.currentProfileID]
    }
    private var effectiveAnswerPosition: AnswerButtonPosition {
        model.effectiveReviewDisplayMode == .allGone ? .none : (AnswerButtonPosition(rawValue: answerButtonPosition) ?? .bottom)
    }
    private var answerScale: CGFloat { CGFloat(min(200, max(10, answerButtonSize))) / 100 }
    private func ratingButton(_ rating: Int, card: StudyCard) -> some View {
        Button {
            model.answerFromButton(rating, cardKey: card.mutationKey)
        } label: {
            VStack(spacing: 6 * answerScale) {
                if card.options.showIntervals && card.intervals.indices.contains(rating) {
                    Text(card.intervals[rating]).font(.system(size: answerFontSize * 0.75 * answerScale))
                }
                Text(ratings[rating].0).fontWeight(.semibold)
            }.font(.system(size: answerFontSize * answerScale))
                .frame(maxWidth: .infinity, minHeight: max(44, 44 * answerScale))
                .padding(.vertical, 6 * answerScale).contentShape(Rectangle())
        }
        .buttonStyle(.bordered).tint(activeTheme.isMonochrome ? activeTheme.accent : ratings[rating].1)
        .disabled(model.busy || model.reviewingInteractionBlocked || !model.schedulerReady)
        .accessibilityIdentifier("answer-\(rating)")
    }
    @ViewBuilder private func answerControls(_ card: StudyCard) -> some View {
        Divider()
        if model.revealed {
            VStack(spacing: 8) {
                if hideHardAndEasyButtons {
                    HStack(spacing: 12) {
                        ForEach([0, 2], id: \.self) { rating in
                            ratingButton(rating, card: card)
                        }
                    }
                } else {
                    // Upstream's large layout: Hard/Easy, then Again/Good.
                    ForEach(0..<(largeAnswerButtons ? 2 : 1), id: \.self) { row in
                        HStack(spacing: 12) {
                            ForEach(largeAnswerButtons ? (row == 0 ? [1, 3] : [0, 2]) : [0, 1, 2, 3], id: \.self) { rating in
                                ratingButton(rating, card: card)
                            }
                        }
                    }
                }
            }.padding()
        } else {
            ReviewRevealButton(milliseconds: answerHoldMilliseconds,
                               enabled: !model.busy && !model.reviewingInteractionBlocked && model.schedulerReady,
                               cardKey: card.mutationKey, action: { model.revealFromButton(cardKey: card.mutationKey) }) {
                VStack {
                    Text(AppText.localized("解答を表示")).font(.system(size: answerFontSize * answerScale))
                    if answerHoldMilliseconds > 0 { Text(AppText.localized("\(answerHoldMilliseconds)ミリ秒長押し")).font(.caption) }
                }.frame(minHeight: max(44, 44 * answerScale))
            }.buttonStyle(.borderedProminent).controlSize(.large).padding()
                .disabled(model.busy || model.reviewingInteractionBlocked || !model.schedulerReady)
                .accessibilityIdentifier("reveal")
        }
    }
    @ViewBuilder private func reviewCardMarks(_ card: StudyCard) -> some View {
        if card.marked {
            Image(systemName: "star.fill").foregroundStyle(.yellow)
                .accessibilityLabel(AppText.localized("マーク付き")).accessibilityIdentifier("review-mark-indicator")
        }
        if card.flag > 0 {
            Image(systemName: "flag.fill").foregroundStyle(Color.cardFlag(card.flag))
                .accessibilityLabel(model.flagLabels.name(card.flag)).accessibilityIdentifier("review-flag-indicator")
        }
    }
    private var showsReviewStatusBar: Bool {
        model.showReviewTopbar && model.effectiveReviewDisplayMode != .allGone && reviewerToolbarPosition != ReviewerToolbarPosition.none.rawValue
    }
    @ViewBuilder private func reviewStatusBar(_ card: StudyCard) -> some View {
        if showsReviewStatusBar {
            HStack {
                if card.options.showCounts { Text(card.counts) }
                reviewCardMarks(card)
                if card.options.showTimer {
                    TimelineView(.periodic(from: Date(), by: 1)) { _ in
                        let elapsed = max(0, Int(model.elapsed()))
                        let seconds = card.options.capMilliseconds > 0 ? min(card.options.capMilliseconds / 1000, elapsed) : elapsed
                        Text(String(format: "%02d:%02d", seconds / 60, seconds % 60))
                    }
                }
            }.font(.subheadline.monospacedDigit()).foregroundStyle(.secondary).padding(12)
            .accessibilityIdentifier("review-status-bar")
        }
    }
    private func nextLearnMessage(_ info: StudyCongratsInfo) -> String {
        let secs = max(0, info.secsUntilNextLearn)
        let minutes = max(1, (secs + 30) / 60)
        if minutes < 60 {
            return AppText.localized("次の学習カードまで約\(String(minutes))分です（残り\(String(info.learnRemaining))枚）。")
        }
        let hours = max(1, (minutes + 30) / 60)
        return AppText.localized("次の学習カードまで約\(String(hours))時間です（残り\(String(info.learnRemaining))枚）。")
    }
    @ViewBuilder private var reviewer: some View {
        if let card = model.card {
            let resolvedFrame = ReviewerFrameStyle.resolve(reviewerFrameStyle)
            if showETA && !model.effectiveReviewDisplayMode.isFullscreen {
                ReviewETAView(engine: model.engine, cardKey: card.mutationKey)
            }
            if reviewerToolbarPosition == ReviewerToolbarPosition.top.rawValue {
                reviewStatusBar(card)
                customReviewToolbar
            }
            if effectiveAnswerPosition == .top { answerControls(card) }
            ZStack {
                ReviewerWebView(html: model.revealed ? (model.answerOverride ?? card.answer) : card.question, css: card.css,
                revealHTML: model.revealed ? nil : card.answer,
                cardID: card.id, ordinal: card.ordinal, typing: card.typing, hideAudioButtons: card.options.hideAudioButtons, typedAnswer: $model.typedAnswer,
                answer: model.revealed, media: model.engine.media,
                playTag: { model.playTag(answer: $0, index: $1) }, reveal: model.reveal,
                scheduling: card, schedulingRequest: { try await model.schedulingRequest($0, input: $1, key: card.mutationKey) },
                schedulingError: { model.schedulingFailed($0, key: card.mutationKey) },
                cardAPI: { try await model.ankiDroidCardAPI($0, request: $1, cardID: card.id, mutationKey: card.mutationKey) },
                cardScriptEvents: model.cardScriptEvents,
                scriptEventDelivered: { id in model.cardScriptEvents.removeAll { $0.id == id } },
                scriptEventError: { model.cardToastHelp = nil; model.cardToast = $0 },
                scriptDialogChanged: { model.cardDialogPresented = $0 },
                swipeHandler: { x, y in
                    // Read at the gesture: stored values that the body never shows are not kept up to date.
                    let action = ReviewGestureConfiguration.load().action(x: x, y: y, revealed: model.revealed)
                    #if DEBUG
                    lastReviewSwipe = "\(Int(x)),\(Int(y)) action=\(action.rawValue) readyAtInput=\(model.schedulerReady) busyAtInput=\(model.busy) blockedAtInput=\(model.reviewingInteractionBlocked)"
                    #endif
                    guard swipeReview, !whiteboardTakesTouches, !model.busy, !model.reviewingInteractionBlocked else { return }
                    performGesture(action)
                }, tapHandler: { x, y in
                    let action = ReviewTouchConfiguration.load().action(x: x, y: y, revealed: model.revealed)
                    #if DEBUG
                    lastReviewTap = String(format: "%.2f,%.2f", x, y) + " action=\(action.rawValue)"
                    #endif
                    guard !whiteboardTakesTouches, !model.busy, !model.reviewingInteractionBlocked, model.schedulerReady,
                          model.card?.mutationKey == card.mutationKey, Date() >= tapSuppressedUntil else { return }
                    performGesture(action)
                }, gestureBound: { ReviewTouchConfiguration.load().uses($0, drawing: whiteboard) },
                gestureHandler: { performCardGesture($0, cardKey: card.mutationKey) },
                openSpeechVoices: { model.openSpeechVoicePicker() }, scrollLink: cardScroll)
                if whiteboard {
                    WhiteboardCanvas(drawing: $drawing, pencilOnly: whiteboardPreferences.stylusOnly, eraser: eraser,
                                     penColor: whiteboardPreferences.penColor(dark: colorScheme == .dark).map(UIColor.init(whiteboardRGBA:)),
                                     penWidth: CGFloat(whiteboardPreferences.clampedStrokeWidth),
                                     toolPickerVisible: whiteboardToolPicker,
                                     penColorChanged: { color in
                                         let dark = colorScheme == .dark
                                         guard whiteboardPreferences.penColor(dark: dark) != color.whiteboardRGBA else { return }
                                         updateWhiteboard { $0.setPenColor(color.whiteboardRGBA, dark: dark) }
                                     },
                                     penWidthChanged: { width in
                                         let clamped = WhiteboardPreferences.clampWidth(Double(width))
                                         guard abs(whiteboardPreferences.clampedStrokeWidth - clamped) > 0.05 else { return }
                                         updateWhiteboard { $0.setStrokeWidth(clamped) }
                                     },
                                     userDrawingChanged: { whiteboardHistory.record(previous: $0.strokes) },
                                     eraserChanged: { eraser = $0 },
                                     fingersTapped: { fingers in
                                         guard let gesture = ReviewCardGesture.allCases.first(where: { $0.fingers == fingers }) else { return }
                                         performCardGesture(gesture, cardKey: card.mutationKey)
                                     },
                                     usesThreeFingers: ReviewTouchConfiguration.load(touchConfigurationData).uses(.threeFingerTap, drawing: true),
                                     scrolled: { cardScroll.scroll(by: $0) })
                }
            }
            .overlay(alignment: .topLeading) {
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("--uitest-audio-note"), UITestIsolation.namespace() != nil {
                    TimelineView(.periodic(from: .now, by: 0.2)) { _ in
                        Text("Native audio completion").font(.caption2).allowsHitTesting(false)
                            .accessibilityIdentifier("native-audio-completions")
                            .accessibilityValue(String(NativeAudioDiagnostics.successfulCompletions))
                    }
                }
                if ProcessInfo.processInfo.arguments.contains("--uitest-fixture") {
                    Text("swipe enabled=\(swipeReview) busy=\(model.busy) blocked=\(model.reviewingInteractionBlocked) ready=\(model.schedulerReady) pan=\(lastReviewSwipe) tap=\(lastReviewTap)")
                        .font(.caption2).foregroundStyle(.secondary).allowsHitTesting(false)
                        .accessibilityIdentifier("review-swipe-diagnostics")
                }
                #endif
            }
            // Like upstream, a flag or mark stays visible when the bar is hidden.
            .overlay(alignment: .topTrailing) {
                if !showsReviewStatusBar {
                    HStack { reviewCardMarks(card) }.font(.subheadline).padding(12).allowsHitTesting(false)
                }
            }
            .overlay(alignment: .bottom) {
                VStack(spacing: 0) {
                    if let feedback = model.answerFeedback {
                        Text(feedback).padding(.horizontal, 16).padding(.vertical, 8)
                            .background(.regularMaterial, in: Capsule()).padding()
                            .allowsHitTesting(false).accessibilityIdentifier("answer-feedback")
                    }
                    cardToast
                }
            }
            .padding(resolvedFrame == .card ? 8 : 0)
            .overlay {
                if resolvedFrame == .card {
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(Color.secondary.opacity(0.35), lineWidth: 1)
                        .padding(4)
                        .allowsHitTesting(false)
                }
            }
            if model.showingReviewVoice { ReviewVoiceBar(model: model, recorder: model.reviewVoice) }
            if effectiveAnswerPosition == .bottom { answerControls(card) }
            if reviewerToolbarPosition == ReviewerToolbarPosition.bottom.rawValue {
                customReviewToolbar
                bottomReviewBar(card)
            }
        } else if model.finished {
            let info = model.congratsInfo
            let currentDeck = model.decks.first(where: { $0.id == model.selected?.id })
            let hasBuried = (info?.haveBuried ?? false) || (currentDeck.map { buriedDecks.contains($0.id) } ?? false)
            ScrollView {
                VStack(spacing: 16) {
                    ContentUnavailableView {
                        Label(AppText.localized("このデッキの学習は終了です"), systemImage: "checkmark.circle")
                    } description: {
                        VStack(spacing: 8) {
                            if let info {
                                if info.hasNextLearn {
                                    Text(nextLearnMessage(info)).accessibilityIdentifier("finished-next-learn")
                                }
                                if info.reviewRemaining {
                                    Text(AppText.localized("今日の復習カードの上限に達しました。")).accessibilityIdentifier("finished-review-limit")
                                }
                                if info.newRemaining {
                                    Text(AppText.localized("今日の新規カードの上限に達しました。")).accessibilityIdentifier("finished-new-limit")
                                }
                                if info.haveBuried {
                                    Text(AppText.localized("今日非表示にしたカードがあります。")).accessibilityIdentifier("finished-buried-status")
                                }
                                if !info.plainDescription.isEmpty {
                                    Text(info.plainDescription).font(.footnote).foregroundStyle(.secondary)
                                        .padding(.top, 4)
                                }
                            } else {
                                Text(AppText.localized("デッキ一覧に戻って、別のデッキを選べます。"))
                            }
                        }
                    }
                    .accessibilityIdentifier("review-finished")
                    if let deck = currentDeck {
                        HStack {
                            if !deck.filtered {
                                Button(AppText.localized("カスタム学習")) { customStudy = CustomStudyRequest(deck: deck) }
                                    .accessibilityIdentifier("finished-custom-study")
                            }
                            if hasBuried {
                                Button(AppText.localized("今日非表示にしたカードを戻す")) {
                                    if info?.haveUserBuried == true, info?.haveSchedBuried == true { choosingUnbury = true }
                                    else { unbury(deck.id, mode: "ALL") }
                                }
                                .accessibilityIdentifier("finished-unbury")
                                .confirmationDialog(AppText.localized("どのカードを戻しますか？"), isPresented: $choosingUnbury, titleVisibility: .visible) {
                                    Button(AppText.localized("手動で非表示にしたカード")) { unbury(deck.id, mode: "USER_ONLY") }
                                    Button(AppText.localized("関連カードとして非表示になったカード")) { unbury(deck.id, mode: "SCHED_ONLY") }
                                    Button(AppText.localized("すべての非表示カード")) { unbury(deck.id, mode: "ALL") }
                                }
                            }
                            Button(AppText.localized("デッキオプション")) {
                                openDeckOptions(DeckOptionsTarget(id: deck.id, name: deck.fullName, filtered: deck.filtered))
                            }
                            .accessibilityIdentifier("finished-deck-options")
                        }
                        .buttonStyle(.bordered).disabled(model.busy).padding(.bottom, 40)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
            }
            .task(id: phase) {
                guard phase == .active else { return }
                while !Task.isCancelled {
                    await model.refreshCongrats()
                    try? await Task.sleep(nanoseconds: 60_000_000_000)
                }
            }
        } else { Spacer() }
    }
}


private extension ContentView {
    private var whiteboard: Bool { whiteboardPreferences.showsCanvas }
    private var whiteboardKey: String? {
        model.selected.map { model.profilePreferenceKey(WhiteboardPreferences.key(deckID: $0.id)) }
    }
    private func loadWhiteboard() {
        whiteboardPreferences = WhiteboardPreferences.load(whiteboardKey.flatMap { UserDefaults.standard.data(forKey: $0) }, legacyStylusOnly: legacyPencilOnly)
        whiteboardToolPicker = whiteboardPreferences.toolPickerVisible
        whiteboardCardKey = nil
        discardWhiteboard()
    }
    private func toggleWhiteboardToolPicker() {
        whiteboardToolPicker.toggle()
        updateWhiteboard { $0.toolPickerVisible = whiteboardToolPicker }
    }
    private func performCardGesture(_ gesture: ReviewCardGesture, cardKey: String) {
        Task {
            // With the controls hidden, a third tap brings them back instead.
            if gesture == .doubleTap, model.effectiveReviewDisplayMode.isFullscreen { try? await Task.sleep(for: .milliseconds(350)) }
            let action = ReviewTouchConfiguration.load().action(for: gesture, revealed: model.revealed, drawing: whiteboard)
            #if DEBUG
            lastReviewTap = gesture.rawValue + " action=\(action.rawValue)"
            #endif
            guard gesture != .doubleTap || !whiteboardTakesTouches, !model.busy, !model.reviewingInteractionBlocked, model.schedulerReady,
                  model.card?.mutationKey == cardKey, Date() >= tapSuppressedUntil else { return }
            performGesture(action)
        }
    }
    /// With "Apple Pencil only", fingers keep working on the card below.
    private var whiteboardTakesTouches: Bool { whiteboard && !whiteboardPreferences.stylusOnly }
    /// A new card starts without strokes, history or the eraser.
    private func discardWhiteboard() {
        eraser = false
        whiteboardHistory.clear()
        drawing = PKDrawing()
    }
    private func updateWhiteboard(_ change: (inout WhiteboardPreferences) -> Void) {
        change(&whiteboardPreferences)
        if !whiteboard { eraser = false }
        if let key = whiteboardKey { UserDefaults.standard.set(whiteboardPreferences.encoded(), forKey: key) }
    }
    private func clearWhiteboard() {
        guard !drawing.strokes.isEmpty else { return }
        whiteboardHistory.record(previous: drawing.strokes)
        drawing = PKDrawing()
    }
    private func undoWhiteboardStroke() {
        guard whiteboard else { return }
        var strokes = drawing.strokes
        guard whiteboardHistory.undo(from: &strokes) else { return }
        drawing.strokes = strokes
    }
    private func redoWhiteboardStroke() {
        guard whiteboard else { return }
        var strokes = drawing.strokes
        guard whiteboardHistory.redo(into: &strokes) else { return }
        drawing.strokes = strokes
    }
    private func isCurrentBrush(_ brush: WhiteboardBrush) -> Bool {
        whiteboardPreferences.penColor(dark: colorScheme == .dark) == brush.colorRGBA && abs(whiteboardPreferences.clampedStrokeWidth - brush.clampedWidth) < 0.05
    }
    private func brushLabel(_ offset: Int, _ brush: WhiteboardBrush) -> some View {
        Label {
            Text(AppText.localized("ブラシ \(offset + 1)") + " (\(Int(brush.clampedWidth))pt)")
        } icon: {
            // Menus draw template icons, so the colour must be part of the image.
            Image(uiImage: (UIImage(systemName: isCurrentBrush(brush) ? "checkmark.circle.fill" : "circle.fill") ?? UIImage())
                .withTintColor(UIColor(whiteboardRGBA: brush.colorRGBA), renderingMode: .alwaysOriginal))
        }
    }
    private func replaceWhiteboardBrush(_ index: Int) {
        let dark = colorScheme == .dark
        let color = whiteboardPreferences.penColor(dark: dark) ?? UIColor.systemBlue.whiteboardRGBA
        updateWhiteboard { $0.replaceBrush(at: index, colorRGBA: color, dark: dark) }
    }
    private func addCurrentWhiteboardBrush() {
        let dark = colorScheme == .dark
        let currentColor = whiteboardPreferences.penColor(dark: dark) ?? UIColor.systemBlue.whiteboardRGBA
        updateWhiteboard { $0.addBrush(colorRGBA: currentColor, width: $0.clampedStrokeWidth, dark: dark) }
    }
    private func saveWhiteboardImage() {
        let bounds = drawing.bounds
        guard !bounds.isEmpty, !bounds.isNull else { return }
        if let data = drawing.image(from: bounds.insetBy(dx: -12, dy: -12), scale: 2).pngData() {
            do {
                let url = FileManager.default.temporaryDirectory.appendingPathComponent("whiteboard-" + UUID().uuidString + ".png")
                try data.write(to: url)
                model.exportURL = url
            } catch { model.error = error.localizedDescription }
        }
    }
    /// Upstream undoes the last whiteboard stroke before undoing a review while the whiteboard is shown.
    private func unbury(_ deckID: String, mode: String) {
        model.run { try await model.engine.unburyDeck(deckID, mode: mode); try await model.reloadAfterEditing() }
    }
    /// Names what would be undone, as upstream's menu does.
    private var reviewUndoTitle: String {
        if undoesStroke { return AppText.localized("手書きを取り消す") }
        return undoStatus.undo.isEmpty ? AppText.localized("取り消す") : AppText.localized("「\(String(undoStatus.undo))」を元に戻す")
    }
    private var reviewRedoTitle: String {
        if redoesStroke { return AppText.localized("手書きをやり直す") }
        return undoStatus.redo.isEmpty ? AppText.localized("やり直す") : AppText.localized("「\(String(undoStatus.redo))」をやり直す")
    }
    private var undoesStroke: Bool { whiteboard && model.card != nil && whiteboardHistory.canUndo }
    private var redoesStroke: Bool { whiteboard && model.card != nil && whiteboardHistory.canRedo }
    private func undoStrokeOrReview() {
        if undoesStroke { undoWhiteboardStroke() } else { model.undo() }
    }
    private func redoStrokeOrReview() {
        if redoesStroke { redoWhiteboardStroke() } else { model.redo() }
    }
    func performGesture(_ action: ReviewGestureAction) {
        switch action {
        case .none: break
        case .flipOrGood, .flipOrAgain:
            if model.revealed { model.answer(action == .flipOrGood ? 2 : 0) } else { model.reveal() }
        case .showAnswer: model.reveal()
        // As upstream, an answer command first shows the answer.
        case .again, .hard, .good, .easy:
            guard model.revealed else { model.reveal(); break }
            model.answer(action == .again ? 0 : action == .hard ? 1 : action == .good ? 2 : 3)
        case .replay: model.replay()
        case .recordVoice: model.toggleReviewRecording()
        case .replayVoice: model.replayReviewVoice()
        case .saveVoice: model.saveReviewRecording()
        case .selectTTS: model.openSpeechVoicePicker()
        case .undo: undoStrokeOrReview()
        case .redo: redoStrokeOrReview()
        case .mark: model.toggleCurrentMark()
        case .edit: if let card = model.card { model.editorRequest = EditorRequest(cardID: card.id, deckID: card.deckID) }
        case .add: model.editorRequest = EditorRequest(deckID: model.selected?.id ?? "0", reviewCardID: model.card?.id)
        case .tags: openCardAction(.tags)
        case .setDue: openCardAction(.due)
        case .resetProgress: openCardAction(.reset)
        case .cardInfo: if let card = model.card { model.backendPage = BackendPageRequest(path: "card-info/" + card.id, title: AppText.localized("カード情報")) }
        case .bury: model.modifyCurrent { try await model.engine.bury([$0.id]) }
        case .buryNote: model.modifyCurrent { try await model.engine.bury([$0.noteID], note: true) }
        case .suspend: model.modifyCurrent { try await model.engine.suspend([$0.id]) }
        case .suspendNote: model.suspendCurrentNote()
        case .previousCardInfo: model.showPreviousCardInfo()
        case .deckOptions: model.openDeckOptionsForReview()
        case .browse: model.browseStudiedDeck()
        case .statistics: openStatistics()
        case .deleteNote: model.askToDeleteCurrentNote()
        case .whiteboard: updateWhiteboard { $0.toggleEnabled() }
        case .whiteboardVisibility: updateWhiteboard { $0.toggleVisible() }
        case .eraser: if whiteboard, eraser || !drawing.strokes.isEmpty { eraser.toggle() }
        case .whiteboardStylusOnly: updateWhiteboard { $0.stylusOnly.toggle() }
        case .undoWhiteboard: undoWhiteboardStroke()
        case .redoWhiteboard: redoWhiteboardStroke()
        case .clearWhiteboard: clearWhiteboard()
        case .saveWhiteboard: saveWhiteboardImage()
        case .penColor: if whiteboard { toggleWhiteboardToolPicker() }
        case .autoAdvance: model.toggleAutoAdvance()
        case .pageUp: model.scrollCardPage(down: false)
        case .pageDown: model.scrollCardPage(down: true)
        case .exitStudy: if model.selected != nil, !model.busy { model.leave() }
        case .hint: model.showTemplateHint(all: false)
        case .allHints: model.showTemplateHint(all: true)
        default:
            if action.rawValue.hasPrefix("flag"), let flag = Int(action.rawValue.dropFirst(4)) {
                model.setCurrentFlag(model.card?.flag == flag ? 0 : flag)
            } else if action.rawValue.hasPrefix("user"), let number = Int(action.rawValue.dropFirst(4)) {
                model.performTemplateAction(number)
            }
        }
    }
}

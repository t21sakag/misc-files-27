import SwiftUI
import UniformTypeIdentifiers
import PhotosUI
import ImageIO

/// Connects an editor pane with the screen around it.
@MainActor final class NoteEditorPane: ObservableObject {
    @Published var dirty = false
    var save: () -> Void = {}
    /// Saving stopped for a question or an error, so the editor stays open.
    var stay: () -> Void = {}
    /// `saved` is false when the changes were abandoned.
    var close: (_ saved: Bool) -> Void = { _ in }
}

struct NoteEditorView: View {
    @ObservedObject var model: StudyModel
    let request: EditorRequest
    /// Set when the editor is a pane of another screen, which must stay open.
    private let pane: NoteEditorPane?
    private let engine: Engine
    private let profileID: String
    @State private var choosingDeck = false
    @State private var addingOcclusion = false
    @State private var choosingTags = false
    @Environment(\.dismiss) private var dismiss
    @State private var document: NoteDocument?
    @State private var types: [NamedID] = []
    @State private var typeID = ""
    @State private var busy = false
    @State private var error: String?
    @State private var importingMedia = false
    @State private var recordingAudio = false
    @State private var choosingPhoto = false
    @State private var photo: PhotosPickerItem?
    @State private var camera = false
    @State private var pendingImage: NoteImageEditRequest?
    @State private var editingImage: NoteImageEditRequest?
    @State private var selectingImage: FieldImageSelection?
    @State private var imageSelectionError: String?
    @State private var mediaField = 0
    @State private var showDiscard = false
    @State private var dirty = false
    @State private var added = false
    @State private var sharedWarning: String?
    @State private var draftPreview = false
    @State private var copied: EditorRequest?
    @State private var isOcclusion = false
    @State private var fieldWarning: String?
    @State private var changingType: BackendPageRequest?
    @State private var changingEditorFontSize = false
    @State private var fontSizeDraft = ""
    @State private var expanded: Set<Int> = []
    @State private var preservedNewFields: [String] = []
    @State private var typeLoadGeneration = UUID()
    private var extraFieldIndices: [Int] {
        guard request.isNew, let document else { return [] }
        return NewNoteFields.unmapped(preservedNewFields, fieldCount: document.fields.count)
    }
    @AppStorage("visualNoteEditor") private var visualEditor = false
    @AppStorage("noteEditorShowToolbar") private var showEditorToolbar = true
    @AppStorage("noteEditorScrollToolbar") private var scrollEditorToolbar = true
    @AppStorage("noteEditorNewlineReplace") private var newlineReplace = true
    @AppStorage("capitalizeNoteEditor") private var capitalizeEditor = true
    @AppStorage("noteEditorFontSize") private var editorFontSize = 0
    @ScaledMetric(relativeTo: .body) private var editorReferenceSize: CGFloat = 17
    @AppStorage("closeAfterAdd") private var closeAfterAdd = false
    @AppStorage("noteEditorInlinePreview") private var inlinePreview = false
    @State private var editedOrdinal = -1
    @State private var pendingMedia: MediaInsertRequest?
    @State private var confirmingMedia: MediaInsertRequest?
    @StateObject private var editing = FieldEditingContext()
    @State private var fieldState = ""
    @State private var blockedReason: String?
    @State private var clozeType = false
    @State private var hiddenFields: Set<Int> = []
    @State private var cardNames: [String] = []
    @State private var editingCards: NamedID?
    @State private var choosingType = false
    @State private var requestedField: Int?
    @State private var formatChoices: [FieldWrapper] = []
    /// Pasted files which are still being copied into the collection.
    @State private var receivingMedia = 0
    @State private var lastReceived: Task<Void, Never>?
    @AppStorage(FieldFormatting.customKey) private var customButtonData = Data()
    init(model: StudyModel, request: EditorRequest, pane: NoteEditorPane? = nil) {
        self.model = model; self.request = request; self.pane = pane; engine = model.engine; profileID = model.currentProfileID
    }
    /// Read once, because changing the size of an open sheet would load the note again.
    @State private var opensWide = UserDefaults.standard.bool(forKey: "noteEditorInlinePreview")
    @State private var hasRoomBeside = false
    private var previewsBeside: Bool { inlinePreview && hasRoomBeside }
    var body: some View { sizedContent }
    @ViewBuilder private var sizedContent: some View {
        if opensWide { navigationStack.presentationSizing(.page) } else { navigationStack }
    }
    private var navigationStack: some View { NavigationStack { loadedContent }.dynamicTypeSize(.xLarge...) }
    private func fieldFontSize(_ current: NoteDocument, index: Int) -> CGFloat {
        let authored = current.fieldConfigs.indices.contains(index) ? current.fieldConfigs[index]["fontSize"] as? Int ?? 20 : 20
        return CGFloat(StudyTypography.editorFontSize(authored: authored, override: editorFontSize,
                                                      dynamicScale: Double(editorReferenceSize / 17)))
    }
    /// As upstream, how the editor looks is a matter of its menu, so the first field is in view when it opens.
    private var editorOptions: some View {
        Menu {
            Toggle(AppText.localized("ビジュアル編集"), isOn: $visualEditor)
            Toggle(AppText.localized("書式バーを表示"), isOn: $showEditorToolbar).accessibilityIdentifier("note-show-toolbar")
            if showEditorToolbar {
                Toggle(AppText.localized("書式バーを1行でスクロール"), isOn: $scrollEditorToolbar).accessibilityIdentifier("note-scroll-toolbar")
            }
            Toggle(AppText.localized("文頭を自動で大文字にする"), isOn: $capitalizeEditor)
            Button(AppText.localized("編集時の文字サイズ: ") + (editorFontSize > 0 ? String(editorFontSize) : AppText.localized("既定"))) {
                fontSizeDraft = editorFontSize > 0 ? String(editorFontSize) : ""
                changingEditorFontSize = true
            }
        } label: { Image(systemName: "ellipsis.circle") }
            .accessibilityLabel(AppText.localized("編集画面の設定")).accessibilityIdentifier("note-editor-options")
    }
    private var cardNamesText: Text {
        cardNames.enumerated().reduce(Text(verbatim: "")) { text, card in
            text + Text(verbatim: card.offset == 0 ? "" : ", ")
                + Text(verbatim: card.element).underline(cardNames.count > 1 && card.offset == editedOrdinal)
        }
    }
    private func changeType() {
        guard let current = document else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                if dirty { try await engine.saveNote(saveReadyDocument(current), isNew: false); dirty = false }
                changingType = BackendPageRequest(path: "change-notetype/" + current.typeID, title: AppText.localized("ノートタイプを変更"), noteIDs: [current.id])
            } catch { self.error = error.localizedDescription }
        }
    }
    private func editCards() {
        guard let current = document else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                if dirty, !request.isNew { try await engine.saveNote(saveReadyDocument(current), isNew: false); dirty = false }
                editingCards = NamedID(id: current.typeID, name: types.first(where: { $0.id == current.typeID })?.name ?? "")
            } catch { self.error = error.localizedDescription }
        }
    }
    private func reloadNote() {
        guard let current = document else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                let cards = try await engine.call("NotesService.CardsOfNote", ["nid": current.id])["cids"] as? [String] ?? []
                let updated = loadedDocumentForEditor(try await engine.noteDocument(cardID: request.cardID.flatMap { cards.contains($0) ? $0 : nil }, noteID: request.cardID.map(cards.contains) == true ? nil : current.id, typeID: nil, deckID: current.deckID))
                document = updated
                typeID = updated.typeID
                types = try await engine.noteTypes()
            try Task.checkCancellation()
                await inspectType(updated.typeID)
                expandFields(updated)
                model.refreshAfterEditing()
            } catch { self.error = error.localizedDescription }
        }
    }
    /// The note type may have other fields, cards or names now.
    private func reloadAfterEditingCards() {
        guard request.isNew else { reloadNote(); return }
        guard let current = document else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                types = try await engine.noteTypes()
                var updated = try await engine.noteDocument(cardID: nil, typeID: current.typeID, deckID: current.deckID)
                updated.fields = NewNoteFields.following(current.fields, from: current.fieldNames, to: updated.fieldNames)
                updated.tags = current.tags
                preservedNewFields = updated.fields
                document = updated
                editing.forget()
                await inspectType(updated.typeID)
                expandFields(updated)
            } catch { self.error = error.localizedDescription }
        }
    }
    private var presentationActive: Bool {
        let requests: [Any?] = [editingImage, selectingImage, copied, fieldWarning, blockedReason, changingType, editingCards, confirmingMedia, error]
        let shown = [choosingDeck, choosingTags, choosingType, importingMedia, recordingAudio, choosingPhoto, camera, showDiscard, draftPreview, changingEditorFontSize]
        return requests.contains { $0 != nil } || shown.contains(true) || !formatChoices.isEmpty
    }
    /// In the browser's split view these keys belong to the browser, as upstream.
    private var keyboardActionsEnabled: Bool { pane == nil && document != nil && !busy && !presentationActive }
    private var keyboardActions: [KeyboardAction] {
        var actions: [KeyboardAction] = [
            KeyboardAction("d", .control, AppText.localized("デッキを選択")) { choosingDeck = true },
            KeyboardAction("l", .control, AppText.localized("カードを編集"), perform: editCards),
            KeyboardAction("n", .control, AppText.localized("ノートタイプを変更")) { if request.isNew { choosingType = true } else { changeType() } },
            KeyboardAction("t", [.control, .shift], AppText.localized("タグを編集")) { choosingTags = true }
        ]
        if extraFieldIndices.isEmpty, !(request.isNew && isOcclusion) {
            actions.append(KeyboardAction(.return, .control, AppText.localized("保存")) { save() })
            // iPadOS also clicks with Control-Return, so the usual key of the iPad saves as well.
            actions.append(KeyboardAction(.return, .command, AppText.localized("保存")) { save() })
            actions.append(KeyboardAction("p", .control, AppText.localized("保存せずにプレビュー")) { draftPreview = true })
        }
        return visualEditor ? actions : actions + fieldKeyboardActions
    }
    private var visibleFields: [Int] { (document?.fields.indices).map { $0.filter { !hiddenFields.contains($0) } } ?? [] }
    /// The keys of upstream's formatting bar; they act on the field edited last.
    private var fieldKeyboardActions: [KeyboardAction] {
        let highest = FieldFormatting.highestCloze(in: document?.fields ?? [])
        func format(_ key: KeyEquivalent, _ modifiers: EventModifiers, _ title: String, _ wrapper: FieldWrapper) -> KeyboardAction {
            KeyboardAction(key, modifiers, title) { insertInEditedField(wrapper) }
        }
        var actions: [KeyboardAction] = [
            format("b", .control, AppText.localized("太字"), FieldWrapper(label: "b", prefix: "<b>", suffix: "</b>")),
            format("i", .control, AppText.localized("斜体"), FieldWrapper(label: "i", prefix: "<i>", suffix: "</i>")),
            format("u", .control, AppText.localized("下線"), FieldWrapper(label: "u", prefix: "<u>", suffix: "</u>")),
            format("r", .control, AppText.localized("水平線を挿入"), FieldWrapper(label: "hr", prefix: "<hr>", suffix: "")),
            format("m", .control, AppText.localized("数式を挿入"), FieldFormatting.math[0]),
            format("c", [.control, .shift], AppText.localized("穴埋め（新しい番号）"), FieldFormatting.cloze(highest + 1)),
            format("c", [.control, .shift, .option], AppText.localized("穴埋め（同じ番号）"), FieldFormatting.cloze(max(1, highest))),
            KeyboardAction("h", .control, AppText.localized("見出しを挿入")) { formatChoices = FieldFormatting.headings.map(FieldFormatting.heading) },
            KeyboardAction("f", .control, AppText.localized("文字サイズを変更")) { formatChoices = FieldFormatting.fontSizes.map(FieldFormatting.fontSize) }
        ]
        // The tenth button and field are reached with 0.
        for (index, item) in FieldFormatting.customButtons(customButtonData).prefix(10).enumerated() {
            actions.append(format(Self.digit(index), .control, item.label, item))
        }
        for (index, field) in visibleFields.prefix(10).enumerated() {
            let name = document?.fieldNames.indices.contains(field) == true ? document?.fieldNames[field] ?? "" : ""
            actions.append(KeyboardAction(Self.digit(index), [.control, .shift], AppText.localized("「\(String(name))」を編集")) { requestedField = field })
        }
        return actions
    }
    private static func digit(_ index: Int) -> KeyEquivalent { KeyEquivalent(Character(String((index + 1) % 10))) }
    private func insertInEditedField(_ wrapper: FieldWrapper) {
        guard let field = visibleFields.contains(editing.lastField) ? editing.lastField : visibleFields.first else { return }
        insert(wrapper, field: field)
    }
    private var editorForm: some View {
        ScrollViewReader { scroll in
            fieldsForm
                .onChange(of: requestedField) { _, field in
                    guard let field else { return }
                    requestedField = nil
                    expanded.insert(field)
                    editing.focus(field)
                    scroll.scrollTo(field, anchor: .center)
                }
        }
    }
    private var fieldsForm: some View {
            Form {
                if let current = document {
                    Section {
                        if request.isNew {
                            Picker(AppText.localized("ノートタイプ"), selection: $typeID) { ForEach(types) { Text($0.name).tag($0.id) } }
                                .accessibilityIdentifier("note-type")
                                .onChange(of: typeID) { _, next in load(type: next) }
                            if isOcclusion {
                                Text(AppText.localized("画像穴埋めのノートは、先に画像を選んで作ります。"))
                                    .font(.footnote).foregroundStyle(.secondary).accessibilityIdentifier("note-occlusion-hint")
                                Button(AppText.localized("画像を選ぶ"), systemImage: "photo") { addingOcclusion = true }.accessibilityIdentifier("note-occlusion-add")
                            }
                        } else {
                            LabeledContent(AppText.localized("ノートタイプ"), value: types.first(where: { $0.id == current.typeID })?.name ?? "")
                            if isOcclusion {
                                Button(dirty ? AppText.localized("保存して画像穴埋めのマスクを編集") : AppText.localized("画像穴埋めのマスクを編集"), systemImage: "rectangle.dashed") {
                                    busy = true
                                    Task {
                                        defer { busy = false }
                                        do {
                                            if dirty { try await engine.saveNote(saveReadyDocument(current), isNew: false); dirty = false }
                                            changingType = BackendPageRequest(path: "image-occlusion/" + current.id, title: AppText.localized("画像穴埋め"), noteIDs: [current.id])
                                        } catch { self.error = error.localizedDescription }
                                    }
                                }.accessibilityIdentifier("occlusion-edit")
                            }
                            Button(dirty ? AppText.localized("保存してノートタイプを変更") : AppText.localized("ノートタイプを変更"), action: changeType)
                        }
                        Button(action: editCards) {
                            LabeledContent { cardNamesText } label: {
                                Text(dirty && !request.isNew ? AppText.localized("保存してカードを編集") : AppText.localized("カードを編集"))
                            }
                        }.accessibilityIdentifier("note-edit-cards")
                        Button { choosingDeck = true } label: {
                            LabeledContent(AppText.localized("デッキ"), value: model.decks.first(where: { $0.id == current.deckID })?.fullName ?? current.deckID)
                        }.accessibilityIdentifier("note-deck-select")
                    }
                    ForEach(current.fields.indices.filter { !hiddenFields.contains($0) }, id: \.self) { index in
                        Section {
                            DisclosureGroup(isExpanded: Binding(get: { expanded.contains(index) }, set: { value in if value { expanded.insert(index) } else { expanded.remove(index) } })) {
                            if visualEditor {
                                RichFieldEditor(text: Binding(get: { document?.fields[index] ?? "" }, set: { document?.fields[index] = $0; dirty = true }), media: engine.media, label: "note-field-\(index)", fontName: current.fieldConfigs.indices.contains(index) ? current.fieldConfigs[index]["fontName"] as? String ?? "Arial" : "Arial", fontSize: Int(fieldFontSize(current, index: index).rounded()), rtl: current.fieldConfigs.indices.contains(index) && current.fieldConfigs[index]["rtl"] as? Bool == true, capitalize: capitalizeEditor, showToolbar: showEditorToolbar, scrollToolbar: scrollEditorToolbar,
                                                clozeType: clozeType, highestCloze: FieldFormatting.highestCloze(in: current.fields), receiveMedia: receiveMedia)
                            } else {
                            if showEditorToolbar {
                                FieldFormatBar(scrolls: scrollEditorToolbar, clozeType: clozeType, highestCloze: FieldFormatting.highestCloze(in: current.fields),
                                               identifier: "note-field-\(index)-toolbar") { insert($0, field: index) }
                            }
                            FieldTextEditor(text: Binding(get: { document?.fields.indices.contains(index) == true ? document?.fields[index] ?? "" : "" },
                                                          set: { if document?.fields.indices.contains(index) == true { document?.fields[index] = $0; dirty = true } }),
                                            field: index, editing: editing,
                                            font: UIFont(name: fieldConfig(current, index)["fontName"] as? String ?? "Arial", size: fieldFontSize(current, index: index)) ?? .systemFont(ofSize: fieldFontSize(current, index: index)),
                                            rightToLeft: fieldConfig(current, index)["rtl"] as? Bool == true, capitalize: capitalizeEditor,
                                            languageHint: FieldLanguageHint.language(fieldConfig(current, index)),
                                            minimumHeight: max(140, fieldFontSize(current, index: index) * 4.5),
                                            receiveMedia: { receiveMedia($0, type: $1, field: index) })
                            }
                            HStack {
                            Menu {
                                Button(AppText.localized("ファイルから画像・音声を追加"), systemImage: "folder") { mediaField = index; importingMedia = true }
                                Button(AppText.localized("写真ライブラリから追加"), systemImage: "photo.on.rectangle") { mediaField = index; choosingPhoto = true }.accessibilityIdentifier("note-photo-\(index)")
                                Button(AppText.localized("写真を撮影"), systemImage: "camera") { mediaField = index; camera = true }.disabled(!UIImagePickerController.isSourceTypeAvailable(.camera))
                                Button(AppText.localized("手書き"), systemImage: "pencil.tip.crop.circle") {
                                    mediaField = index
                                    pendingImage = NoteImageEditRequest(image: NoteImageRendering.blankCanvas(), field: index, initialDrawingMode: true)
                                    presentPendingImage()
                                }.accessibilityIdentifier("note-drawing-\(index)")
                                Button(AppText.localized("フィールド内の画像を編集"), systemImage: "photo.badge.arrow.down") {
                                    let html = document?.fields[index] ?? ""
                                    selectingImage = FieldImageSelection(field: index, html: html, images: FieldImageReference.extract(html))
                                }.accessibilityIdentifier("note-edit-image-\(index)")
                                Button(AppText.localized("音声を録音"), systemImage: "mic") { mediaField = index; recordingAudio = true }
                            } label: {
                                Label(AppText.localized("添付"), systemImage: "paperclip")
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                            }.buttonStyle(.borderless).accessibilityIdentifier("note-attachment-\(index)")
                            if request.isNew {
                                let kept = fieldConfig(current, index)["sticky"] as? Bool == true
                                Button { keepFieldValue(index, keep: !kept) } label: { Image(systemName: kept ? "pin.fill" : "pin").frame(minWidth: 44, minHeight: 36) }
                                    .buttonStyle(.borderless).accessibilityLabel(AppText.localized("追加時に値を保持"))
                                    .accessibilityAddTraits(kept ? .isSelected : []).accessibilityIdentifier("note-pin-\(index)")
                            }
                            }
                            if current.fieldConfigs.indices.contains(index), let description = current.fieldConfigs[index]["description"] as? String, !description.isEmpty { Text(description).font(.footnote).foregroundStyle(.secondary) }
                            if index == 0, fieldState == "DUPLICATE" {
                                Label(AppText.localized("同じ最初のフィールドを持つノートがあります。"), systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.orange)
                                    .accessibilityIdentifier("note-duplicate")
                            }
                            } label: { Text(index < current.fieldNames.count ? current.fieldNames[index] : AppText.localized("フィールド \(index + 1)")) }
                        }
                    }
                    if !extraFieldIndices.isEmpty {
                        Section(AppText.localized("このノートタイプにないフィールド")) {
                            Text(AppText.localized("保持している内容を別のフィールドに移すか、空にすると保存できます。"))
                                .font(.caption).foregroundStyle(.secondary)
                            ForEach(extraFieldIndices, id: \.self) { index in
                                VStack(alignment: .leading) {
                                    Text(AppText.localized("未割り当てのフィールド \(index + 1)"))
                                    TextEditor(text: Binding(get: { preservedNewFields[index] }, set: { preservedNewFields[index] = $0; dirty = true }))
                                        .frame(minHeight: 90).accessibilityIdentifier("note-unmapped-field-\(index)")
                                }
                            }
                        }
                    }
                    Section {
                        if let incoming = request.incomingMedia {
                            Text(incoming.name).foregroundStyle(.secondary)
                            Button(AppText.localized("受け取ったメディアを挿入")) { insertMedia(incoming.url) }
                                .accessibilityIdentifier("note-insert-received-media")
                        }
                        Button(AppText.localized("保存せずにプレビュー"), systemImage: "eye") { draftPreview = true }.accessibilityIdentifier("note-preview")
                        Toggle(AppText.localized("編集画面内にプレビューを表示"), isOn: $inlinePreview).accessibilityIdentifier("note-toggle-previewer")
                        Button(AppText.localized("このノートを複製"), systemImage: "doc.on.doc") { copied = EditorRequest(deckID: current.deckID, copiedDocument: current) }
                        if !request.isNew {
                            Button(AppText.localized("別のノートを追加"), systemImage: "plus") { copied = EditorRequest(deckID: current.deckID) }.accessibilityIdentifier("note-add-another")
                        }
                    }
                    if inlinePreview, !previewsBeside {
                        Section(AppText.localized("プレビュー")) {
                            InlineNotePreview(model: model, document: saveReadyDocument(current), editedOrdinal: editedOrdinal)
                                .frame(minHeight: 280)
                                .accessibilityIdentifier("note-inline-preview")
                        }
                    }
                    Section(AppText.localized("タグ（空白で区切る）")) {
                        Button { choosingTags = true } label: {
                            LabeledContent(AppText.localized("タグを編集"), value: current.tags.isEmpty ? AppText.localized("なし") : current.tags)
                        }.accessibilityIdentifier("note-tag-select")
                        TextField(AppText.localized("タグ"), text: Binding(get: { document?.tags ?? "" }, set: { document?.tags = $0; dirty = true }))
                            .textInputAutocapitalization(.never).autocorrectionDisabled().accessibilityIdentifier("note-tags")
                    }
                    Section { Text(AppText.localized("フィールドはHTMLを含む元の内容を編集できます。穴埋めは {{c1::内容}} の形式で入力します。"))
                        .font(.footnote).foregroundStyle(.secondary) }
                } else { ProgressView() }
                if busy { ProgressView(AppText.localized("保存中…")) }
            }.accessibilityIdentifier("note-form")
            .alert(AppText.localized("編集時の文字サイズ"), isPresented: $changingEditorFontSize) {
                TextField("1〜99", text: $fontSizeDraft).keyboardType(.numberPad)
                Button(AppText.localized("適用")) { if let size = Int(fontSizeDraft), (1...99).contains(size) { editorFontSize = size } }
                    .disabled(Int(fontSizeDraft).map { !(1...99).contains($0) } ?? true)
                Button(AppText.localized("既定に戻す")) { editorFontSize = 0 }
                Button(AppText.localized("キャンセル"), role: .cancel) {}
            }
    }
    private var navigationContent: some View {
        SidePreviewLayout(shown: inlinePreview, storageKey: "noteEditorPaneWeight") { editorForm } preview: {
            if let document {
                InlineNotePreview(model: model, document: saveReadyDocument(document), editedOrdinal: editedOrdinal)
            }
        }
            .onGeometryChange(for: Bool.self) { $0.size.width >= SidePreview.minimumWidth } action: { hasRoomBeside = $0 }
            .disabled(busy || model.busy)
            .safeAreaInset(edge: .top) {
                VStack {
                    if added { Text(AppText.localized("ノートを追加しました")).foregroundStyle(.green).padding(8).accessibilityIdentifier("note-added") }
                    if let sharedWarning { Text(sharedWarning).foregroundStyle(.orange).padding(8) }
                }
            }
            .studyThemeSurface().navigationTitle(request.isNew ? AppText.localized("ノートを追加") : AppText.localized("ノートを編集"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(request.isNew ? AppText.localized("閉じる") : AppText.localized("キャンセル")) { if dirty { showDiscard = true } else { finish() } }.disabled(busy).accessibilityIdentifier("note-close") }
                ToolbarItem(placement: .topBarTrailing) { editorOptions }
                ToolbarItem(placement: .confirmationAction) { Button(AppText.localized("保存")) { save() }.disabled(document == nil || busy || receivingMedia > 0 || !extraFieldIndices.isEmpty || (request.isNew && isOcclusion)).accessibilityIdentifier("note-save") }
            }
            .interactiveDismissDisabled(dirty || busy)
            .confirmationDialog(AppText.localized("変更を破棄しますか？"), isPresented: $showDiscard) { Button(AppText.localized("破棄"), role: .destructive) { dirty = false; finish() } }
            .alert(AppText.localized("このまま保存しますか？"), isPresented: Binding(get: { fieldWarning != nil }, set: { if !$0 { fieldWarning = nil } })) {
                Button(AppText.localized("保存")) { fieldWarning = nil; save(force: true) }
                Button(AppText.localized("キャンセル"), role: .cancel) { fieldWarning = nil }
            } message: { Text(fieldWarning ?? "") }
            .alert(AppText.localized("ノートを追加できません"), isPresented: Binding(get: { blockedReason != nil }, set: { if !$0 { blockedReason = nil } })) {
                Button(AppText.localized("閉じる"), role: .cancel) { blockedReason = nil }
            } message: { Text(blockedReason ?? "") }
            .onChange(of: dirty) { _, value in pane?.dirty = value }
            .onAppear { pane?.save = { save() } }
            .task(id: (document?.typeID ?? "") + "\u{1F}" + (document?.fields.first ?? "")) {
                guard let current = document else { return }
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled else { return }
                let state = (try? await engine.checkNoteDocument(saveReadyDocument(current))) ?? ""
                if !Task.isCancelled { fieldState = state }
            }
    }
    private var schemaContent: some View {
        navigationContent
            .sheet(isPresented: $choosingDeck) {
                DeckSelectionView(model: model, currentID: document?.deckID, engine: engine, profileID: profileID) { id in
                    guard let id, document?.deckID != id else { return }
                    document?.deckID = id
                    if !request.isNew { dirty = true }
                }
            }
            .sheet(isPresented: $choosingTags) {
                let currentTags = (document?.tags ?? "").split(whereSeparator: \.isWhitespace).map(String.init)
                TagSelectionView(model: model, dialogType: .editTags, noteIDs: [], extraCheckedTags: currentTags, engine: engine, profileID: profileID) { checked, _ in
                    let joined = checked.joined(separator: " ")
                    guard document?.tags != joined else { return }
                    document?.tags = joined
                    dirty = true
                }
            }
            .sheet(isPresented: $addingOcclusion) { ImageOcclusionEntryView(model: model, deckID: document?.deckID) }
            .sheet(item: $changingType, onDismiss: reloadNote) { BackendPageView(model: model, request: $0) }
            .sheet(item: $editingCards, onDismiss: reloadAfterEditingCards) { type in
                NoteTypeEditorView(model: model, type: type, openTemplate: max(0, editedOrdinal), note: request.isNew ? nil : document).presentationSizing(.page)
            }
            .sheet(isPresented: $choosingType) {
                NavigationStack {
                    List(types) { type in
                        Button { typeID = type.id; choosingType = false } label: {
                            HStack { Text(type.name).foregroundStyle(.primary); Spacer(); if type.id == typeID { Image(systemName: "checkmark") } }
                                .contentShape(Rectangle())
                        }.accessibilityIdentifier("note-type-" + type.id)
                    }
                    .studyThemeSurface().navigationTitle(AppText.localized("ノートタイプ"))
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button(AppText.localized("キャンセル")) { choosingType = false } } }
                }
            }
            .confirmationDialog(AppText.localized("書式を選択"), isPresented: Binding(get: { !formatChoices.isEmpty }, set: { if !$0, !formatChoices.isEmpty { formatChoices = [] } })) {
                ForEach(formatChoices) { item in Button(item.label) { insertInEditedField(item) } }
            }
            .keyboardActions(keyboardActions, enabled: keyboardActionsEnabled)
    }
    private var mediaContent: some View {
        schemaContent
            .photosPicker(isPresented: $choosingPhoto, selection: $photo, matching: .images)
            .onChange(of: photo) { _, item in
                guard let item else { return }
                let field = mediaField
                busy = true
                Task {
                    defer { busy = false }
                    do {
                        guard let data = try await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else { throw EngineError(message: AppText.localized("画像を読み込めませんでした。")) }
                        // Keep the original file unless it is edited. Formats other
                        // devices cannot show are converted; animations are not edited.
                        // The library lists several formats for one photo, so the data itself says what it is.
                        let source = CGImageSourceCreateWithData(data as CFData, nil)
                        let actual = source.flatMap(CGImageSourceGetType).flatMap { UTType($0 as String)?.preferredFilenameExtension }
                        let ext = actual.flatMap { ["jpg", "jpeg", "png", "gif", "webp"].contains($0.lowercased()) ? $0 : nil }
                        if let ext, let source, CGImageSourceGetCount(source) > 1 {
                            try await insertImageData(data, extension: ext, field: field)
                        } else {
                            pendingImage = NoteImageEditRequest(image: image, field: field, originalData: ext == nil ? nil : data, originalExtension: ext)
                            presentPendingImage()
                        }
                    } catch { self.error = error.localizedDescription }
                    photo = nil
                }
            }
            .onChange(of: choosingPhoto) { _, presented in if !presented { presentPendingImage() } }
            .sheet(isPresented: $camera, onDismiss: presentPendingImage) {
                CameraCaptureView { image in pendingImage = NoteImageEditRequest(image: image, field: mediaField) }
            }
            .sheet(item: $selectingImage, onDismiss: presentPendingImage) { selection in
                NavigationStack {
                    List(selection.images) { image in
                        Button(image.source) { openFieldImage(image, selection: selection) }.accessibilityIdentifier("field-image-\(image.id)")
                    }
                    .overlay { if selection.images.isEmpty { ContentUnavailableView(AppText.localized("編集できる画像がありません"), systemImage: "photo") } }
                    .studyThemeSurface().navigationTitle(AppText.localized("画像を選択"))
                    .alert(AppText.localized("画像を開けませんでした"), isPresented: Binding(get: { imageSelectionError != nil }, set: { if !$0 { imageSelectionError = nil } })) {
                        Button(AppText.localized("閉じる"), role: .cancel) { imageSelectionError = nil }
                    } message: { Text(imageSelectionError ?? "") }
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button(AppText.localized("キャンセル")) { selectingImage = nil } } }
                }
            }
            .sheet(item: $editingImage) { request in
                NoteImageEditorView(request: request) { image, changed in
                    if !changed, let data = request.originalData, let ext = request.originalExtension {
                        try await insertImageData(data, extension: ext, field: request.field, replacing: request)
                    } else { try await insertPhoto(image, field: request.field, replacing: request) }
                }
            }
            .sheet(isPresented: $draftPreview) {
                if let document { DraftNotePreviewView(model: model, document: saveReadyDocument(document), editedOrdinal: editedOrdinal) }
            }
            .sheet(item: $copied) { NoteEditorView(model: model, request: $0) }
            .sheet(isPresented: $recordingAudio) {
                AudioRecorderView { url in
                    let name = try await engine.addMedia(url)
                    insertContent("[sound:\(name)]", field: mediaField)
                }
            }
            .onChange(of: importingMedia) { _, presented in if !presented { presentPendingImage(); presentPendingMedia() } }
            .fileImporter(isPresented: $importingMedia, allowedContentTypes: [.image, .audio, .movie, .data]) { result in
                switch result {
                case .failure(let failure): error = failure.localizedDescription
                case .success(let url): chooseMedia(url)
                }
            }
            .sheet(item: $confirmingMedia) { request in MediaInsertConfirmationView(request: request) { insertMedia(request.url, field: request.field) } }
    }
    private var loadedContent: some View {
        mediaContent
            .alert(AppText.localized("処理できませんでした"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button(AppText.localized("閉じる"), role: .cancel) { error = nil }
            } message: { Text(error ?? "") }
            .onChange(of: visualEditor) { _, isVisual in
                guard newlineReplace, var current = document else { return }
                current.fields = current.fields.map {
                    isVisual
                        ? NoteFieldNewlineCoding.toHTML($0, replaceNewlines: true)
                        : NoteFieldNewlineCoding.fromHTML($0, replaceNewlines: true)
                }
                document = current
                editing.forget()
            }
            .task {
                guard document == nil else { return }
                busy = true
                defer { busy = false }
                do {
                    types = try await engine.noteTypes()
                    var loaded = keptFieldsForEditor(try await engine.incomingNoteDocument(request))
                    try Task.checkCancellation()
                    if let source = request.copiedDocument { loaded.fields = source.fields; loaded.tags = source.tags; dirty = true }
                    if let draft = request.initialDraft, request.isNew {
                        for (index, value) in draft.fields.enumerated() where loaded.fields.indices.contains(index) { loaded.fields[index] = value }
                        if let tags = draft.tags { loaded.tags = tags }
                        dirty = draft.fields.contains(where: { !$0.isEmpty }) || draft.tags != nil
                    }
                    typeID = loaded.typeID
                    loaded = loadedDocumentForEditor(loaded)
                    document = loaded
                    preservedNewFields = loaded.fields
                    await inspectType(loaded.typeID)
                    editedOrdinal = (try? await engine.previewOrdinal(cardID: request.cardID, typeID: loaded.typeID)) ?? -1
                    expandFields(loaded)
                    if let file = request.incomingMedia, request.isNew {
                        try await prepareMedia(file.url, field: 0)
                    }
                } catch { self.error = error.localizedDescription }
            }
    }
    private func load(type: String) {
        guard request.isNew, type != document?.typeID else { return }
        let generation = UUID()
        typeLoadGeneration = generation
        busy = true
        Task {
            defer { if typeLoadGeneration == generation { busy = false } }
            do {
                let deck = try await engine.defaultDeck(forType: type) ?? document?.deckID ?? request.deckID
                var replacement = keptFieldsForEditor(try await engine.noteDocument(cardID: nil, typeID: type, deckID: deck))
                guard typeLoadGeneration == generation else { return }
                let retained = NewNoteFields.retaining(document?.fields ?? [], in: preservedNewFields)
                if let previous = document { replacement.tags = previous.tags }
                replacement.fields = NewNoteFields.applying(retained, to: replacement.fields)
                preservedNewFields = retained
                document = replacement
                editing.forget()
                await inspectType(type)
                expandFields(replacement)
                // As upstream, another type or deck alone is nothing to lose in a new note.
            } catch {
                if typeLoadGeneration == generation {
                    typeID = document?.typeID ?? typeID
                    self.error = error.localizedDescription
                }
            }
        }
    }
    private func expandFields(_ document: NoteDocument) {
        expanded = Set(document.fields.indices.filter { !document.fieldConfigs.indices.contains($0) || document.fieldConfigs[$0]["collapsed"] as? Bool != true })
    }
    private func fieldConfig(_ current: NoteDocument, _ index: Int) -> [String: Any] {
        current.fieldConfigs.indices.contains(index) ? current.fieldConfigs[index] : [:]
    }
    private func finish(saved: Bool = false) { if let pane { pane.dirty = false; pane.close(saved) } else { dismiss() } }
    private func inspectType(_ id: String) async {
        let occlusion = await engine.occlusionFields(typeID: id)
        isOcclusion = occlusion != nil
        // The masks and the picture have their own editor; their text is not meant to be typed.
        hiddenFields = occlusion.map { Set([$0.occlusions, $0.image]) } ?? []
        let schema = try? await engine.noteType(id)
        clozeType = (schema?["config"] as? [String: Any])?["kind"] as? String == "KIND_CLOZE"
        cardNames = (schema?["templates"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }
    }
    /// Wraps the selection, or inserts at the cursor or end of a field which was not edited yet.
    private func insert(_ wrapper: FieldWrapper, field: Int) { edit(field) { FieldFormatting.apply(wrapper, to: $0, selection: $1) } }
    private func edit(_ field: Int, change: (String, NSRange) -> (text: String, selection: NSRange)) {
        guard let current = document, current.fields.indices.contains(field) else { return }
        let end = NSRange(location: (current.fields[field] as NSString).length, length: 0)
        let result = change(current.fields[field], visualEditor ? end : editing.selections[field] ?? end)
        document?.fields[field] = result.text; dirty = true
        editing.replaced(with: result.text, selection: result.selection, field: field)
    }
    private func insertContent(_ content: String, field: Int) { edit(field) { FieldFormatting.replace(content, in: $0, selection: $1) } }
    /// Kept values are stored as HTML, so line breaks must be converted for a new note too.
    private func keptFieldsForEditor(_ source: NoteDocument) -> NoteDocument {
        guard request.isNew, !visualEditor, newlineReplace else { return source }
        var updated = source
        updated.fields = updated.fields.map { NoteFieldNewlineCoding.fromHTML($0, replaceNewlines: true) }
        return updated
    }
    private func loadedDocumentForEditor(_ source: NoteDocument) -> NoteDocument {
        guard !request.isNew && request.initialDraft == nil && !visualEditor && newlineReplace else { return source }
        var updated = source
        updated.fields = updated.fields.map { NoteFieldNewlineCoding.fromHTML($0, replaceNewlines: true) }
        return updated
    }
    private func saveReadyDocument(_ source: NoteDocument) -> NoteDocument {
        guard !visualEditor && newlineReplace else { return source }
        var updated = source
        updated.fields = updated.fields.map { NoteFieldNewlineCoding.toHTML($0, replaceNewlines: true) }
        return updated
    }
    private func keepFieldValue(_ index: Int, keep: Bool) {
        guard !busy, let target = document?.typeID else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                try await engine.keepFieldValue(typeID: target, field: index, keep: keep)
                guard document?.typeID == target, document?.fieldConfigs.indices.contains(index) == true else { return }
                document?.fieldConfigs[index]["sticky"] = keep
            } catch { self.error = error.localizedDescription }
        }
    }
    private func save(force: Bool = false) {
        guard let currentDocument = document, !busy, receivingMedia == 0, extraFieldIndices.isEmpty else { pane?.stay(); return }
        let document = saveReadyDocument(currentDocument)
        busy = true
        Task {
            defer { busy = false }
            do {
                if !force {
                    let state = try await engine.checkNoteDocument(document)
                    let warnings = ["EMPTY": AppText.localized("最初のフィールドが空です。"), "DUPLICATE": AppText.localized("同じ最初のフィールドを持つノートがあります。"), "MISSING_CLOZE": AppText.localized("穴埋めの指定がありません。"), "NOTETYPE_NOT_CLOZE": AppText.localized("このノートタイプでは穴埋めを生成できません。"), "FIELD_NOT_CLOZE": AppText.localized("穴埋めのフィルターを設定していないフィールドに穴埋めがあります。")]
                    // As upstream: a duplicate is only marked, a note without a cloze
                    // may be added after confirmation, other states cannot create cards.
                    if state != "DUPLICATE", let warning = warnings[state] {
                        if request.isNew && state != "MISSING_CLOZE" { blockedReason = warning } else { fieldWarning = warning }
                        pane?.stay()
                        return
                    }
                }
                try await engine.saveNote(document, isNew: request.isNew)
                if let receipt = request.sharedReceipt {
                    let accepted = await receipt.accept()
                    if !accepted { sharedWarning = AppText.localized("ノートは保存済みですが、共有の受信トレイに元の内容が残っています。") }
                }
                dirty = false
                model.refreshAfterEditing()
                if request.isNew && !closeAfterAdd {
                    var next = keptFieldsForEditor(try await engine.noteDocument(cardID: nil, typeID: document.typeID, deckID: document.deckID))
                    editing.forget()
                    next.tags = document.tags
                    self.document = next
                    preservedNewFields = next.fields
                    expandFields(next)
                    added = true
                } else { finish(saved: true) }
            } catch { self.error = error.localizedDescription; pane?.stay() }
        }
    }
    private func openFieldImage(_ reference: FieldImageReference, selection: FieldImageSelection) {
        do {
            let root = engine.media.standardizedFileURL.resolvingSymlinksInPath()
            let url = root.appendingPathComponent(reference.source).standardizedFileURL.resolvingSymlinksInPath()
            guard url.deletingLastPathComponent() == root else { throw EngineError(message: AppText.localized("画像の場所を確認できませんでした。")) }
            let data = try Data(contentsOf: url)
            guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) == 1,
                  let image = UIImage(data: data) else { throw EngineError(message: AppText.localized("この画像形式は編集できません。")) }
            pendingImage = NoteImageEditRequest(image: image, field: selection.field, originalData: data,
                originalExtension: url.pathExtension, originalField: selection.html, replacementRange: reference.range)
            selectingImage = nil
        } catch { imageSelectionError = error.localizedDescription }
    }
    private func presentPendingImage() {
        guard !camera, !choosingPhoto, !importingMedia, selectingImage == nil, editingImage == nil, let pendingImage else { return }
        self.pendingImage = nil
        editingImage = pendingImage
    }
    private func insertPhoto(_ image: UIImage, field: Int, replacing request: NoteImageEditRequest? = nil) async throws {
        guard document?.fields.indices.contains(field) == true else { throw EngineError(message: AppText.localized("画像の挿入先が見つかりません。")) }
        busy = true
        defer { busy = false }
        let preferences = try await engine.preferences()
        // JPEG has no transparency, so an edited PNG or WebP picture stays lossless.
        let transparent = ["png", "webp"].contains(request?.originalExtension?.lowercased() ?? "")
        let asPNG = transparent || (preferences["editing"] as? [String: Any])?["pasteImagesAsPng"] as? Bool ?? false
        guard let data = asPNG ? image.pngData() : image.jpegData(compressionQuality: 0.95) else { throw EngineError(message: AppText.localized("写真を変換できませんでした。")) }
        try await insertImageData(data, extension: asPNG ? "png" : "jpg", field: field, replacing: request)
    }
    private func insertImageData(_ data: Data, extension ext: String, field: Int, replacing request: NoteImageEditRequest? = nil) async throws {
        guard document?.fields.indices.contains(field) == true else { throw EngineError(message: AppText.localized("画像の挿入先が見つかりません。")) }
        busy = true
        defer { busy = false }
        if let original = request?.originalField, document?.fields[field] != original {
            throw EngineError(message: AppText.localized("フィールドが変更されています。画像を選び直してください。"))
        }
        let name = try await storeImage(data, extension: ext)
        let escaped = name.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "\"", with: "&quot;").replacingOccurrences(of: "<", with: "&lt;")
        if let original = request?.originalField, let range = request?.replacementRange {
            guard document?.fields.indices.contains(field) == true, document?.fields[field] == original else { throw EngineError(message: AppText.localized("フィールドが変更されています。画像を選び直してください。")) }
            document?.fields[field] = (original as NSString).replacingCharacters(in: range, with: escaped)
            dirty = true
        } else { insertContent("<img src=\"\(escaped)\">", field: field) }
    }
    /// The keyboard stays open, so only saving waits for the file.
    private func receiveMedia(_ provider: NSItemProvider, type: String, field: Int) {
        receivingMedia += 1
        ShareProviderFile.start(provider, type: type) { result in
            Task { @MainActor in
                // Several files keep their order.
                let previous = lastReceived
                lastReceived = Task {
                    await previous?.value
                    defer { receivingMedia -= 1 }
                    do {
                        let received = try result.get()
                        let content = try await storeReceived(received.file)
                        withExtendedLifetime(received) {}
                        insertContent(content, field: field)
                    } catch { self.error = error.localizedDescription }
                }
            }
        }
    }
    /// The visual editor hands over the contents, because its page cannot reach the collection.
    private func receiveMedia(_ data: Data?, type: String, name: String) async -> String? {
        receivingMedia += 1
        defer { receivingMedia -= 1 }
        do {
            try FieldMedia.requireAllowedSize(data?.count ?? .max)
            let type = UTType(mimeType: type)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("paste-" + UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: url) }
            try data?.write(to: url)
            return try await storeReceived(SharedIncomingFile(url: url, name: name, typeIdentifier: type?.identifier, preferredExtension: type?.preferredFilenameExtension))
        } catch { self.error = error.localizedDescription; return nil }
    }
    private func storeReceived(_ received: SharedIncomingFile) async throws -> String {
        try FieldMedia.requireAllowedSize(try received.url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0)
        let file = try await IncomingImportStager.shared.copy(received.url, name: received.name, typeIdentifier: received.typeIdentifier)
        defer { withExtendedLifetime(file) {} }
        guard [.image, .audio, .video].contains(file.kind) else { throw EngineError(message: AppText.localized("対応していない取り込みファイルです。")) }
        let asPNG = try await (engine.preferences()["editing"] as? [String: Any])?["pasteImagesAsPng"] as? Bool ?? false
        if file.kind == .image, let picture = try FieldMedia.converted(file.url, asPNG: asPNG) {
            return FieldMedia.content(try await storeImage(picture.data, extension: picture.ext), kind: .image)
        }
        return FieldMedia.content(try await engine.addMedia(file.url), kind: file.kind)
    }
    private func storeImage(_ data: Data, extension ext: String) async throws -> String {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("photo-" + UUID().uuidString + "." + ext)
        defer { try? FileManager.default.removeItem(at: url) }
        try data.write(to: url)
        return try await engine.addMedia(url)
    }
    /// Recordings and films can be played before they are inserted. Pictures open the image editor.
    private func chooseMedia(_ url: URL) {
        let type = UTType(filenameExtension: url.pathExtension.lowercased())
        guard type?.conforms(to: .audiovisualContent) == true else { insertMedia(url); return }
        pendingMedia = MediaInsertRequest(url: url, field: mediaField)
        presentPendingMedia()
    }
    private func presentPendingMedia() {
        guard !importingMedia, let request = pendingMedia else { return }
        pendingMedia = nil; confirmingMedia = request
    }
    private func insertMedia(_ url: URL, field target: Int? = nil) {
        let field = target ?? mediaField
        busy = true
        Task {
            defer { busy = false }
            do {
                try await prepareMedia(url, field: field)
            } catch { self.error = error.localizedDescription }
        }
    }
    private func prepareMedia(_ url: URL, field: Int) async throws {
        guard document?.fields.indices.contains(field) == true else {
            throw EngineError(message: AppText.localized("画像の挿入先が見つかりません。"))
        }
        let type = UTType(filenameExtension: url.pathExtension.lowercased())
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        if type?.conforms(to: .image) == true, MediaImagePreparation.canRasterize(url) {
            let data = try BoundedImageFile.read(url, maximumBytes: MediaImagePreparation.maximumEditableFileBytes)
            if let image = UIImage(data: data) {
                pendingImage = NoteImageEditRequest(image: image, field: field, originalData: data, originalExtension: url.pathExtension)
                presentPendingImage()
                return
            }
        }
        let name = try await engine.addMedia(url)
        let encoded = name.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "\"", with: "&quot;").replacingOccurrences(of: "<", with: "&lt;")
        let content: String
        if type?.conforms(to: .image) == true { content = "<img src=\"\(encoded)\">" }
        else if type?.conforms(to: .movie) == true { content = "<video controls src=\"\(encoded)\"></video>" }
        else { content = "[sound:\(name)]" }
        insertContent(content, field: field)
    }
}

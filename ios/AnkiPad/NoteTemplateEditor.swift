import SwiftUI

/// What the page of one card asks its note type to do. The note type shows the questions.
struct NoteTemplateActions {
    let editStyling: () -> Void
    /// Not offered for cloze notes, whose cards follow from the text.
    let addCard: (() -> Void)?
    let removeCard: () -> Void
}

/// The fields of the note type and the special ones, for the keyboard.
struct TemplateFieldPicker: View {
    let fields: [String]
    let special: [String]
    let samples: [String: String]
    let choose: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                Section(AppText.localized("フィールド")) { ForEach(fields, id: \.self, content: row) }
                Section(AppText.localized("特殊フィールド")) { ForEach(special, id: \.self, content: row) }
            }
            .studyThemeSurface().navigationTitle(AppText.localized("フィールドを挿入")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(AppText.localized("キャンセル")) { dismiss() } } }
        }
    }
    private func row(_ name: String) -> some View {
        Button { dismiss(); choose(name) } label: {
            VStack(alignment: .leading) {
                Text(name)
                if let sample = samples[name], !sample.isEmpty { Text(sample).font(.caption).foregroundStyle(.secondary) }
            }
        }.accessibilityIdentifier("template-field-" + name)
    }
}

struct NoteTemplateEditor: View {
    @ObservedObject var model: StudyModel
    @Binding var schema: [String: Any]
    let ordinal: Int
    let noteTypeKindIsCloze: Bool
    let canSave: Bool
    let actions: NoteTemplateActions
    /// The note from which the editor was opened. The preview shows it, as upstream.
    let note: NoteDocument?
    let save: () -> Void
    private let engine: Engine
    private let profileID: String
    @State private var choosingDeck = false
    @State private var preview = false
    /// In the order of the text views; the last one edited receives inserted fields.
    private static let sources = ["qFormat", "aFormat", "qFormatBrowser", "aFormatBrowser"]
    @StateObject private var editing = FieldEditingContext()
    @State private var discardingBrowser = false
    @State private var error: String?
    @State private var restoreBrowser = false
    @State private var requestedSource: Int?
    @State private var editingBrowserAppearance = false
    @State private var draftQFormatBrowser = ""
    @State private var draftAFormatBrowser = ""
    @State private var samples: [String: String] = [:]
    @AppStorage("templateSidePreview") private var sidePreview = true
    @State private var insertingField = false
    @State private var requestedName = false
    @FocusState private var namingCard: Bool
    private var templates: [[String: Any]] { schema["templates"] as? [[String: Any]] ?? [] }
    private var fieldNames: [String] { (schema["fields"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String } }
    /// Empty for the moment between removing this card and leaving its page.
    private var template: [String: Any] { templates.indices.contains(ordinal) ? templates[ordinal] : [:] }
    init(model: StudyModel, schema: Binding<[String: Any]>, ordinal: Int, noteTypeKindIsCloze: Bool, canSave: Bool, actions: NoteTemplateActions, note: NoteDocument? = nil, save: @escaping () -> Void) {
        self.canSave = canSave; self.actions = actions; self.note = note; self.save = save
        self.model = model; _schema = schema; self.ordinal = ordinal; self.noteTypeKindIsCloze = noteTypeKindIsCloze
        engine = model.engine; profileID = model.currentProfileID
    }
    var body: some View {
        SidePreviewLayout(shown: sidePreview, storageKey: "cardTemplateEditorPaneWeight") { form } preview: {
            InlineTemplatePreview(model: model, schema: schema, ordinal: ordinal, note: note)
        }
        .studyThemeSurface().navigationTitle(AppText.localized("カードテンプレート"))
        // A large title does not follow one of two panes: the text moved under it.
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Toggle(isOn: $sidePreview) { Label(AppText.localized("編集欄の横にプレビューを表示"), systemImage: "rectangle.split.2x1") }
                    .accessibilityIdentifier("template-side-preview-toggle")
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(AppText.localized("保存"), action: save).disabled(!canSave).accessibilityIdentifier("template-save")
            }
        }
        .keyboardActions(keyboardActions, enabled: !choosingDeck && !preview && !restoreBrowser && !editingBrowserAppearance && !insertingField && error == nil)
    }
    /// Upstream's keys. Styling has its own place on the page before this one.
    private var keyboardActions: [KeyboardAction] {
        var actions: [KeyboardAction] = [
            KeyboardAction("p", .control, AppText.localized("プレビュー")) { preview = true },
            KeyboardAction("1", .control, AppText.localized("表面のテンプレート")) { requestedSource = 0 },
            KeyboardAction("2", .control, AppText.localized("裏面のテンプレート")) { requestedSource = 1 },
            KeyboardAction("b", .control, AppText.localized("ブラウザー表示を個別に編集"), perform: editBrowserAppearance),
            KeyboardAction("m", .control, AppText.localized("Markdownとしてコピー"), perform: copyMarkdown),
            KeyboardAction("3", .control, AppText.localized("スタイル（CSS）")) { self.actions.editStyling() },
            KeyboardAction("i", .control, AppText.localized("フィールドを挿入")) { insertingField = true },
            KeyboardAction("d", .control, AppText.localized("カードテンプレートを削除"), perform: self.actions.removeCard)
        ]
        if let addCard = self.actions.addCard { actions.append(KeyboardAction("n", .control, AppText.localized("テンプレートを追加"), perform: addCard)) }
        if canSave { actions.append(KeyboardAction("s", .control, AppText.localized("保存")) { save() }) }
        if !noteTypeKindIsCloze {
            actions.append(KeyboardAction("o", .control, AppText.localized("生成するカードのデッキ")) { choosingDeck = true })
            actions.append(KeyboardAction("r", .control, AppText.localized("カード名")) { requestedName = true })
        }
        return actions
    }
    private func copyMarkdown() {
        let config = template["config"] as? [String: Any] ?? [:]
        let css = (schema["config"] as? [String: Any])?["css"] as? String ?? ""
        UIPasteboard.general.string = "## Front\n```html\n" + (config["qFormat"] as? String ?? "") + "\n```\n## Back\n```html\n" + (config["aFormat"] as? String ?? "") + "\n```\n## Styling\n```css\n" + css + "\n```"
    }
    private func editBrowserAppearance() {
        draftQFormatBrowser = text("qFormatBrowser").wrappedValue
        draftAFormatBrowser = text("aFormatBrowser").wrappedValue
        editingBrowserAppearance = true
    }
    private var form: some View {
        ScrollViewReader { scroll in
            sourceForm.onChange(of: requestedSource) { _, source in
                guard let source else { return }
                requestedSource = nil
                editing.focus(source)
                scroll.scrollTo(Self.sources[source], anchor: .center)
            }
            .onChange(of: requestedName) { _, requested in
                guard requested else { return }
                requestedName = false
                scroll.scrollTo("name", anchor: .center)
                Task { namingCard = true }
            }
        }
    }
    private var sourceForm: some View {
        Form {
            // Cloze cards are named by their number.
            if !noteTypeKindIsCloze { Section(AppText.localized("名前")) { TextField(AppText.localized("カード名"), text: text("name", config: false)).focused($namingCard).accessibilityIdentifier("template-name").id("name") } }
            Section(AppText.localized("表面のテンプレート")) { templateSource("qFormat", identifier: "template-front", minimumHeight: 200).id("qFormat") }
            Section(AppText.localized("裏面のテンプレート")) { templateSource("aFormat", identifier: "template-back", minimumHeight: 200).id("aFormat") }
            if !noteTypeKindIsCloze { // As upstream, cloze cards have no deck override.
            Section(AppText.localized("デッキの上書き")) {
                Button { choosingDeck = true } label: {
                    let id = text("targetDeckId", fallback: "0").wrappedValue
                    LabeledContent(AppText.localized("生成するカードのデッキ"), value: id == "0" ? AppText.localized("指定なし") : model.decks.first(where: { $0.id == id })?.fullName ?? id)
                }.accessibilityIdentifier("template-deck-select")
            }
            }
            DisclosureGroup(AppText.localized("ブラウザー表示のテンプレート")) {
                Text(AppText.localized("表面")).font(.caption)
                templateSource("qFormatBrowser", identifier: "template-browser-front", minimumHeight: 100)
                Text(AppText.localized("裏面")).font(.caption)
                templateSource("aFormatBrowser", identifier: "template-browser-back", minimumHeight: 100)
                Button(AppText.localized("ブラウザー表示を個別に編集"), action: editBrowserAppearance).accessibilityIdentifier("template-browser-appearance-open")
            }
            Section {
                Menu {
                    ForEach(fieldNames, id: \.self) { name in
                        Menu(name) {
                            Button(AppText.localized("通常")) { insert("{{" + name + "}}") }
                            Button(AppText.localized("穴埋め")) { insert("{{cloze:" + name + "}}") }
                            Button(AppText.localized("解答を入力")) { insert("{{type:" + name + "}}") }
                        }
                    }
                    Menu(AppText.localized("特殊フィールド")) {
                        if lastTemplate.hasPrefix("a") { Button(AppText.localized("表面の内容（FrontSide）")) { insert("{{FrontSide}}") } }
                        ForEach(NoteTypeDraft.specialFields, id: \.self) { name in
                            // Menus show the second text below the name.
                            Button { insert("{{" + name + "}}") } label: { Text(name); if let sample = samples[name], !sample.isEmpty { Text(sample) } }
                        }
                    }
                } label: {
                    Label(AppText.localized("フィールドを挿入"), systemImage: "text.badge.plus").frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.accessibilityIdentifier("template-insert-field")
                Button(AppText.localized("Markdownとしてコピー"), systemImage: "doc.on.doc", action: copyMarkdown)
                Button(AppText.localized("ブラウザー表示を既定に戻す")) { restoreBrowser = true }
                Button(AppText.localized("プレビュー"), systemImage: "eye") { preview = true }.accessibilityIdentifier("template-preview")
                Text(AppText.localized("{{フィールド名}}、{{FrontSide}}、{{cloze:フィールド名}}、{{type:フィールド名}} などのAnkiテンプレートを使えます。"))
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .accessibilityIdentifier("template-form")
        .task {
            guard let typeID = schema["id"] as? String, let stored = NoteTypeDraft.storedOrdinal(template) else { return }
            samples = (try? await engine.specialFieldSamples(typeID: typeID, ordinal: stored, typeName: schema["name"] as? String ?? "", templateName: template["name"] as? String ?? "")) ?? [:]
        }
        .sheet(isPresented: $choosingDeck) {
            let id = text("targetDeckId", fallback: "0").wrappedValue
            DeckSelectionView(model: model, currentID: id == "0" ? nil : id, noneLabel: AppText.localized("指定なし"), engine: engine, profileID: profileID) { selected in
                text("targetDeckId", fallback: "0").wrappedValue = selected ?? "0"
            }
        }
        .sheet(isPresented: $insertingField) {
            TemplateFieldPicker(fields: fieldNames, special: (lastTemplate.hasPrefix("a") ? ["FrontSide"] : []) + NoteTypeDraft.specialFields, samples: samples) { insert("{{" + $0 + "}}") }
        }
        .confirmationDialog(AppText.localized("ブラウザー表示のテンプレートをリセットしますか？"), isPresented: $restoreBrowser) {
            Button(AppText.localized("既定に戻す"), role: .destructive) { text("qFormatBrowser").wrappedValue = ""; text("aFormatBrowser").wrappedValue = "" }
        }
        .sheet(isPresented: $editingBrowserAppearance) {
            NavigationStack {
                Form {
                    Section(AppText.localized("表面")) {
                        CodeTextEditor(text: $draftQFormatBrowser, identifier: "template-browser-question")
                    }
                    Section(AppText.localized("裏面")) {
                        CodeTextEditor(text: $draftAFormatBrowser, identifier: "template-browser-answer")
                    }
                    Section {
                        Button(AppText.localized("既定に戻す"), role: .destructive) {
                            draftQFormatBrowser = ""
                            draftAFormatBrowser = ""
                        }.accessibilityIdentifier("template-browser-restore")
                    }
                }
                .studyThemeSurface().navigationTitle(AppText.localized("ブラウザー表示のテンプレート"))
                .interactiveDismissDisabled(browserDraftChanged)
                .confirmationDialog(AppText.localized("変更を破棄しますか？"), isPresented: $discardingBrowser, titleVisibility: .visible) {
                    Button(AppText.localized("破棄"), role: .destructive) { editingBrowserAppearance = false }
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(AppText.localized("キャンセル")) { if browserDraftChanged { discardingBrowser = true } else { editingBrowserAppearance = false } }
                            .accessibilityIdentifier("template-browser-cancel")
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(AppText.localized("適用")) {
                            text("qFormatBrowser").wrappedValue = draftQFormatBrowser
                            text("aFormatBrowser").wrappedValue = draftAFormatBrowser
                            editingBrowserAppearance = false
                        }.accessibilityIdentifier("template-browser-confirm")
                    }
                }
            }
        }
        .sheet(isPresented: $preview) { NoteTemplatePreviewView(model: model, typeID: schema["id"] as? String ?? "0", ordinal: ordinal, document: note, draft: schema) }
        .alert(AppText.localized("保存できませんでした"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button(AppText.localized("閉じる"), role: .cancel) { error = nil }
        } message: { Text(error ?? "") }
    }
    private var browserDraftChanged: Bool {
        draftQFormatBrowser != text("qFormatBrowser").wrappedValue || draftAFormatBrowser != text("aFormatBrowser").wrappedValue
    }
    private var lastTemplate: String { Self.sources[editing.lastField] }
    private func templateSource(_ key: String, identifier: String, minimumHeight: CGFloat) -> some View {
        CodeTextEditor(text: text(key), field: Self.sources.firstIndex(of: key) ?? 0, shared: editing, identifier: identifier, minimumHeight: minimumHeight)
    }
    /// Inserts at the cursor of the side edited last, replacing a selection. The cursor then follows the inserted text.
    private func insert(_ value: String) {
        let field = editing.lastField, target = text(Self.sources[field])
        let content = target.wrappedValue as NSString
        var range = editing.selections[field] ?? NSRange(location: content.length, length: 0)
        if NSMaxRange(range) > content.length { range = NSRange(location: content.length, length: 0) }
        let updated = content.replacingCharacters(in: range, with: value)
        target.wrappedValue = updated
        editing.replaced(with: updated, selection: NSRange(location: range.location + (value as NSString).length, length: 0), field: field)
    }
    private func text(_ key: String, config: Bool = true, fallback: String = "") -> Binding<String> {
        Binding(get: { (config ? template["config"] as? [String: Any] ?? [:] : template)[key] as? String ?? fallback }, set: { updated in
            var array = schema["templates"] as? [[String: Any]] ?? []
            guard array.indices.contains(ordinal) else { return }
            if config { var data = array[ordinal]["config"] as? [String: Any] ?? [:]; data[key] = updated; array[ordinal]["config"] = data }
            else { array[ordinal][key] = updated }
            schema["templates"] = array
        })
    }
}

/// Reads `dismiss` on its own, as the preview is also a part of the page of a card.
private struct PreviewCloseButton: View {
    let closing: () -> Void
    @Environment(\.dismiss) private var dismiss
    var body: some View { Button(AppText.localized("閉じる")) { closing(); dismiss() } }
}

struct NoteTemplatePreviewView: View {
    @ObservedObject var model: StudyModel
    let typeID: String
    let ordinal: Int
    var document: NoteDocument? = nil
    var draft: [String: Any]? = nil
    /// Changes whenever `draft` should be drawn again.
    var revision = ""
    var embedded = false
    @State private var rendered: TemplatePreview?
    @State private var answer = false
    @State private var error: String?
    @State private var typed = ""
    @State private var audio = CardAudio()
    @State private var listingVoices = false
    /// Editing the note updates the shown side instead of returning to the question.
    private var renderKey: String {
        guard let document else { return typeID + ":" + String(ordinal) + ":" + revision }
        return ([document.typeID, String(ordinal), revision, document.tags] + document.fields).joined(separator: "\u{1F}")
    }
    private var previewContent: some View {
        VStack {
            if let rendered {
                Picker(AppText.localized("表示する面"), selection: $answer) { Text(AppText.localized("表面")).tag(false); Text(AppText.localized("裏面")).tag(true) }.pickerStyle(.segmented).padding()
                ReviewerWebView(html: TypedAnswerMarkup.replace(in: answer ? rendered.answer : rendered.question, with: "<span id=typeans>........</span>"), css: rendered.css,
                    cardID: "preview", ordinal: ordinal, typing: nil, hideAudioButtons: false, typedAnswer: $typed, answer: answer, media: model.engine.media,
                    playTag: { isAnswer, index in
                        let tags = isAnswer ? rendered.answerAV : rendered.questionAV
                        if tags.indices.contains(index) { audio.play([tags[index]], media: model.engine.media) }
                    }, reveal: { answer = true }, scheduling: nil,
                    schedulingRequest: { _, _ in throw EngineError(message: AppText.localized("プレビューではスケジュールを変更できません。")) }, schedulingError: { _ in },
                    openSpeechVoices: { listingVoices = true })
            } else if let error { Text(error).padding() }
            else { ProgressView() }
        }
        .onDisappear { audio.stop() }
        .sheet(isPresented: $listingVoices) { SpeechVoiceListView(model: model) }
        .task(id: renderKey) {
            do {
                let result = try await model.engine.templatePreview(typeID: typeID, ordinal: ordinal, document: document, draft: draft)
                guard !Task.isCancelled else { return }
                error = nil; rendered = result
            } catch {
                // Say what is wrong instead of leaving the card of an earlier version.
                guard !Task.isCancelled else { return }
                rendered = nil; self.error = error.localizedDescription
            }
        }
    }
    var body: some View {
        if embedded {
            previewContent
        } else {
            NavigationStack {
                previewContent
                    .studyThemeSurface().navigationTitle(AppText.localized("プレビュー"))
                    .toolbar { ToolbarItem(placement: .confirmationAction) { PreviewCloseButton { audio.stop() } } }
            }
        }
    }
}

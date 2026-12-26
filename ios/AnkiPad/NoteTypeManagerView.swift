import SwiftUI

struct NoteTypeManagerView: View {
    @ObservedObject var model: StudyModel
    @Environment(\.dismiss) private var dismiss
    @State private var types: [NamedID] = []
    @State private var selected: NamedID?
    @State private var deleting: [NamedID] = []
    @State private var deletingNotes = 0
    @State private var deletingForcesSync = false
    @State private var query = ""
    @State private var selection: Set<String> = []
    @State private var editMode = EditMode.inactive
    @State private var adding = false
    @State private var naming = false
    @State private var copying: NamedID?
    @State private var name = ""
    @State private var kind = "KIND_BASIC"
    @State private var error: String?
    @State private var busy = false
    var body: some View {
        NavigationStack {
            List(selection: $selection) {
                ForEach(shownTypes) { type in
                    Group {
                        // While selecting, a tap on the name must select the row.
                        if editMode == .active { Text(type.name) }
                        else { Button(type.name) { selected = type }.foregroundStyle(.primary) }
                    }
                        .contextMenu {
                            Button(AppText.localized("複製")) { copying = type; name = type.name + AppText.localized(" コピー"); naming = true }
                            Button(AppText.localized("削除"), role: .destructive) { confirmDeletion([type]) }
                        }
                }
                if busy { ProgressView() }
            }
            .searchable(text: $query, prompt: AppText.localized("名前で検索"))
            .environment(\.editMode, $editMode)
            .studyThemeSurface().navigationTitle(AppText.localized("ノートタイプ"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(AppText.localized("閉じる")) { dismiss(); model.refreshAfterEditing() } }
                ToolbarItemGroup(placement: .primaryAction) {
                    if editMode == .active {
                        Button(AppText.localized("削除"), systemImage: "trash", role: .destructive) { confirmDeletion(types.filter { selection.contains($0.id) }) }
                            .disabled(busy || selection.isEmpty).accessibilityIdentifier("notetype-delete-selected")
                    }
                    Button(editMode == .active ? AppText.localized("選択を終了") : AppText.localized("選択")) {
                        selection = []; editMode = editMode == .active ? .inactive : .active
                    }.accessibilityIdentifier("notetype-select")
                    Button { name = ""; adding = true } label: { Image(systemName: "plus") }.disabled(busy).accessibilityIdentifier("notetype-add")
                }
            }
            // Wide enough for a template and its preview next to each other.
            .sheet(item: $selected, onDismiss: reload) { type in NoteTypeEditorView(model: model, type: type).presentationSizing(.page) }
            .sheet(isPresented: $adding) {
                NavigationStack {
                    Form {
                        TextField(AppText.localized("名前"), text: $name).accessibilityIdentifier("notetype-name")
                        Picker(AppText.localized("種類"), selection: $kind) {
                            Text(AppText.localized("基本")).tag("KIND_BASIC")
                            Text(AppText.localized("基本（裏表）")).tag("KIND_BASIC_AND_REVERSED")
                            Text(AppText.localized("基本（裏表を任意に選択）")).tag("KIND_BASIC_OPTIONAL_REVERSED")
                            Text(AppText.localized("基本（解答を入力）")).tag("KIND_BASIC_TYPING")
                            Text(AppText.localized("穴埋め")).tag("KIND_CLOZE")
                            Text(AppText.localized("画像穴埋め")).tag("KIND_IMAGE_OCCLUSION")
                        }
                    }.studyThemeSurface().navigationTitle(AppText.localized("ノートタイプを追加"))
                    .alert(AppText.localized("作成できませんでした"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                        Button(AppText.localized("閉じる"), role: .cancel) { error = nil }
                    } message: { Text(error ?? "") }
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button(AppText.localized("キャンセル")) { adding = false } }
                        ToolbarItem(placement: .confirmationAction) { Button(AppText.localized("追加")) {
                            run { try checkName(); try await model.engine.addStockNoteType(name: name, kind: kind); adding = false; types = try await model.engine.noteTypes() }
                        }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || busy).accessibilityIdentifier("notetype-create") }
                    }
                }
            }
            .alert(AppText.localized("ノートタイプを複製"), isPresented: $naming) {
                TextField(AppText.localized("名前"), text: $name)
                if let copying { Button(AppText.localized("複製")) { run { try checkName(); try await model.engine.copyNoteType(copying.id, name: name); types = try await model.engine.noteTypes() } } }
                Button(AppText.localized("キャンセル"), role: .cancel) {}
            }
            .confirmationDialog(AppText.localized("ノートタイプと関連するすべてのノートを削除しますか？"), isPresented: Binding(get: { !deleting.isEmpty }, set: { if !$0 { deleting = [] } }), titleVisibility: .visible) {
                let targets = deleting
                Button(AppText.localized("削除"), role: .destructive) {
                    run {
                        for type in targets { try await model.engine.deleteNoteType(type.id) }
                        types = try await model.engine.noteTypes(); selection = []; editMode = .inactive
                    }
                }.accessibilityIdentifier("notetype-delete-confirm")
                Button(AppText.localized("キャンセル"), role: .cancel) {}
            } message: {
                Text(deleting.map(\.name).joined(separator: "、") + "\n" + AppText.localized("削除されるノート: \(deletingNotes)件")
                    + (deletingForcesSync ? "\n" + NoteTypeEditorView.oneWaySyncNotice : ""))
            }
            .alert(AppText.localized("処理できませんでした"), isPresented: Binding(get: { error != nil && !adding }, set: { if !$0 { error = nil } })) {
                Button(AppText.localized("閉じる"), role: .cancel) { error = nil }
            } message: { Text(error ?? "") }
            .task { reload() }
        }
    }
    private func reload() { run { types = try await model.engine.noteTypes() } }
    private var shownTypes: [NamedID] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return term.isEmpty ? types : types.filter { $0.name.localizedStandardContains(term) }
    }
    private func checkName() throws {
        if types.contains(where: { NoteTypeDraft.normalized($0.name) == NoteTypeDraft.normalized(name) }) {
            throw EngineError(message: AppText.localized("同じ名前のノートタイプがあります。別の名前を入力してください。"))
        }
    }
    private func confirmDeletion(_ targets: [NamedID]) {
        guard !targets.isEmpty else { return }
        guard targets.count < types.count else { error = AppText.localized("最後のノートタイプは削除できません。"); return }
        run {
            var notes = 0
            for type in targets { notes += try await model.engine.noteCount(typeID: type.id) }
            deletingNotes = notes
            deletingForcesSync = try await model.engine.schemaChangeForcesOneWaySync()
            deleting = targets
        }
    }
    private func run(_ operation: @escaping () async throws -> Void) {
        guard !busy else { return }
        busy = true
        Task { defer { busy = false }; do { try await operation() } catch { self.error = error.localizedDescription } }
    }
}

struct NoteTypeEditorView: View {
    @ObservedObject var model: StudyModel
    let type: NamedID
    private let note: NoteDocument?
    private enum Page: Hashable { case field(Int), card(Int) }
    /// Pages are closed from here. A page of this stack which reads `dismiss` itself is drawn again and again
    /// while it opens: from a note the page of a card once took 222 seconds to appear (51843890248).
    @State private var path: [Page]
    @Environment(\.dismiss) private var dismiss
    static var oneWaySyncNotice: String { AppText.localized("次回の同期では、この端末かAnkiWebのどちらかの内容で全体を置き換える必要があります。") }
    @State private var schema: [String: Any] = [:]
    @State private var original: [String: Any] = [:]
    @State private var otherNames: [String] = []
    @StateObject private var styling = FieldEditingContext()
    /// Waits until the page of a card is gone.
    @State private var editingStyling = false
    @State private var cardPageShown = false
    @State private var removingTemplate: Int?
    @State private var removingFields = IndexSet()
    @State private var removingCards = 0
    @State private var addingTemplate: [String: Any]?
    @State private var addingCards = 0
    @State private var confirmingStructure = false
    @State private var loaded = false
    @State private var busy = false
    @State private var dirty = false
    @State private var discarding = false
    @State private var addingField = false
    @State private var confirmingRestore = false
    @State private var choosingStock = false
    @State private var fieldName = ""
    @State private var error: String?
    /// `openTemplate` shows this card right away, when the editor belongs to a note.
    init(model: StudyModel, type: NamedID, openTemplate: Int? = nil, note: NoteDocument? = nil) {
        self.model = model; self.type = type; self.note = note
        _path = State(initialValue: openTemplate.map { [.card($0)] } ?? [])
    }
    private var fields: [[String: Any]] { schema["fields"] as? [[String: Any]] ?? [] }
    private var templates: [[String: Any]] { schema["templates"] as? [[String: Any]] ?? [] }
    private var cloze: Bool { (schema["config"] as? [String: Any])?["kind"] as? String == "KIND_CLOZE" }
    var body: some View {
        NavigationStack(path: $path) {
            ScrollViewReader { scroll in
            Form {
                if loaded {
                    Section(AppText.localized("名前")) { TextField(AppText.localized("名前"), text: text("name")).accessibilityIdentifier("notetype-edit-name") }
                    Section {
                        ForEach(fields.indices, id: \.self) { index in
                            NavigationLink(fields[index]["name"] as? String ?? AppText.localized("フィールド"), value: Page.field(index))
                        }
                        .onMove { source, destination in var result = fields; result.move(fromOffsets: source, toOffset: destination); schema["fields"] = result; dirty = true }
                        .onDelete { offsets in
                            if offsets.contains(where: { ((fields[$0]["config"] as? [String: Any])?["preventDeletion"] as? Bool) == true }) { error = AppText.localized("削除から保護されたフィールドがあります。"); return }
                            // A field which was only just added has no values to lose.
                            if offsets.contains(where: { NoteTypeDraft.storedOrdinal(fields[$0]) != nil }) { removingFields = offsets } else { removeFields(offsets) }
                        }
                        Button(AppText.localized("フィールドを追加")) { fieldName = ""; addingField = true }
                    } header: { Text(AppText.localized("フィールド")) } footer: { Text(AppText.localized("削除して保存すると、すべての関連ノートからそのフィールドの値が削除されます。保存前にバックアップを作成します。")) }
                    Section(AppText.localized("カードテンプレート")) {
                        ForEach(templates.indices, id: \.self) { index in
                            NavigationLink(templates[index]["name"] as? String ?? AppText.localized("カード"), value: Page.card(index))
                        }
                        .onMove { source, destination in var result = templates; result.move(fromOffsets: source, toOffset: destination); schema["templates"] = result; dirty = true }
                        .onDelete { offsets in if let index = offsets.first { requestTemplateRemoval(index) } }
                        if !cloze {
                            addTemplateControl
                        }
                    }
                    Section(AppText.localized("スタイル（CSS）")) {
                        CodeTextEditor(text: configText("css"), shared: styling, identifier: "notetype-css", minimumHeight: 180).id("css")
                    }
                    Section {
                        Button(AppText.localized("ノートタイプを既定に戻す"), role: .destructive) {
                            if StockNoteType.recorded(in: schema) == nil { choosingStock = true } else { confirmingRestore = true }
                        }.accessibilityIdentifier("notetype-restore")
                    } footer: { Text(AppText.localized("テンプレートとスタイルを標準の内容に戻します。バックアップを保存してから実行します。")) }
                    Section(AppText.localized("並べ替えに使うフィールド")) {
                        Picker(AppText.localized("フィールド"), selection: sortField) {
                            ForEach(fields.indices, id: \.self) { index in Text(fields[index]["name"] as? String ?? "").tag(index) }
                        }
                    }
                } else { ProgressView() }
            }
            .accessibilityIdentifier("notetype-form")
            .disabled(busy)
            .navigationDestination(for: Page.self) { page in
                switch page {
                case .field(let index): if fields.indices.contains(index) { NoteFieldEditor(value: element("fields", index)) }
                case .card(let index):
                    // Cloze notes have more cards than templates.
                    if loaded { templateEditor(cloze ? 0 : index) } else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity).studyThemeSurface() }
                }
            }
            .keyboardActions([KeyboardAction("s", .control, AppText.localized("保存"), perform: save),
                              KeyboardAction("3", .control, AppText.localized("スタイル（CSS）")) { editingStyling = true }], enabled: canSave && !cardOpen)
            .onChange(of: editingStyling && !cardPageShown, initial: true) { _, ready in
                guard ready else { return }
                editingStyling = false
                styling.focus(0)
                scroll.scrollTo("css", anchor: .center)
            }
            .studyThemeSurface().navigationTitle(AppText.localized("ノートタイプを編集"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(AppText.localized("キャンセル")) { if dirty { discarding = true } else { dismiss() } } }
                ToolbarItem(placement: .topBarTrailing) { EditButton() }
                ToolbarItem(placement: .confirmationAction) {
                    Button(AppText.localized("保存")) { save() }.disabled(!canSave).accessibilityIdentifier("notetype-save")
                }
            }
            .confirmationDialog(AppText.localized("このフィールドを削除しますか？"), isPresented: Binding(get: { !removingFields.isEmpty }, set: { if !$0 { removingFields = IndexSet() } }), titleVisibility: .visible) {
                let targets = removingFields
                Button(AppText.localized("削除"), role: .destructive) { removeFields(targets) }.accessibilityIdentifier("notetype-field-delete-confirm")
                Button(AppText.localized("キャンセル"), role: .cancel) {}
            } message: { Text(AppText.localized("保存すると、このノートタイプのすべてのノートから、このフィールドの内容が消えます。")) }
            .confirmationDialog(AppText.localized("変更を破棄しますか？"), isPresented: $discarding) { Button(AppText.localized("破棄"), role: .destructive) { dismiss() } }
            .confirmationDialog(AppText.localized("このノートタイプを既定に戻しますか？"), isPresented: $confirmingRestore, titleVisibility: .visible) {
                Button(AppText.localized("既定に戻す"), role: .destructive) { restore(nil) }.accessibilityIdentifier("notetype-restore-confirm")
                Button(AppText.localized("キャンセル"), role: .cancel) {}
            } message: { Text(AppText.localized("追加したカードテンプレートと、編集したテンプレート・スタイルの変更は失われます。")) }
            .confirmationDialog(AppText.localized("どの標準ノートタイプに戻しますか？"), isPresented: $choosingStock, titleVisibility: .visible) {
                ForEach(StockNoteType.allCases.filter { cloze == [.cloze, .occlusion].contains($0) }) { kind in
                    Button(kind.title, role: .destructive) { restore(kind) }.accessibilityIdentifier("notetype-restore-" + kind.rawValue)
                }
                Button(AppText.localized("キャンセル"), role: .cancel) {}
            } message: { Text(AppText.localized("追加したカードテンプレートと、編集したテンプレート・スタイルの変更は失われます。")) }
            .alert(AppText.localized("フィールドを追加"), isPresented: $addingField) {
                TextField(AppText.localized("フィールド名"), text: $fieldName)
                Button(AppText.localized("追加")) {
                    var result = fields
                    result.append(["name": fieldName, "config": ["fontName": "Arial", "fontSize": 20]])
                    schema["fields"] = result; dirty = true
                }.disabled(fieldName.isEmpty)
                Button(AppText.localized("キャンセル"), role: .cancel) {}
            }
            }
        }
        // Not on the first page, which the page of a card covers.
        .interactiveDismissDisabled(dirty || busy)
        .task {
            guard !loaded else { return }
            do {
                schema = try await model.engine.noteType(type.id); original = schema
                otherNames = try await model.engine.noteTypes().filter { $0.id != type.id }.map(\.name)
                loaded = true
            } catch { self.error = error.localizedDescription }
        }
        // These also belong to the page of one card.
        .confirmationDialog(AppText.localized("このカードテンプレートを削除しますか？"), isPresented: Binding(get: { removingTemplate != nil }, set: { if !$0 { removingTemplate = nil } }), titleVisibility: .visible) {
            let target = removingTemplate
            Button(AppText.localized("削除"), role: .destructive) {
                guard let target, templates.indices.contains(target) else { return }
                var result = templates; result.remove(at: target); schema["templates"] = result; dirty = true
                path.removeAll()
            }.accessibilityIdentifier("notetype-template-delete-confirm")
            Button(AppText.localized("キャンセル"), role: .cancel) {}
        } message: { Text(AppText.localized("保存すると、\(removingCards)枚のカードと学習状況が削除されます。")) }
        .alert(AppText.localized("カードテンプレートを追加しますか？"), isPresented: Binding(get: { addingTemplate != nil }, set: { if !$0 { addingTemplate = nil } })) {
            Button(AppText.localized("追加")) {
                if let addingTemplate { schema["templates"] = templates + [addingTemplate]; dirty = true }
                addingTemplate = nil
            }.accessibilityIdentifier("notetype-template-add-confirm")
            Button(AppText.localized("キャンセル"), role: .cancel) { addingTemplate = nil }
        } message: { Text(AppText.localized("保存すると、\(addingCards)枚のカードが作られます。")) }
        .confirmationDialog(AppText.localized("フィールドまたはカードの構成を変更しますか？"), isPresented: $confirmingStructure, titleVisibility: .visible) {
            Button(AppText.localized("保存")) { write() }.accessibilityIdentifier("notetype-structure-confirm")
            Button(AppText.localized("キャンセル"), role: .cancel) {}
        } message: { Text(Self.oneWaySyncNotice) }
        .alert(AppText.localized("保存できませんでした"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button(AppText.localized("閉じる"), role: .cancel) { error = nil }
        } message: { Text(error ?? "") }
    }
    private var cardOpen: Bool { cardPageShown || path.contains { if case .card = $0 { true } else { false } } }
    private var canSave: Bool { loaded && !busy && !fields.isEmpty && !templates.isEmpty }
    private func templateEditor(_ index: Int) -> some View {
        NoteTemplateEditor(model: model, schema: Binding(get: { schema }, set: { schema = $0; dirty = true }), ordinal: index, noteTypeKindIsCloze: cloze, canSave: canSave, actions: NoteTemplateActions(
            editStyling: { editingStyling = true; path.removeAll() }, addCard: cloze ? nil : { prepareTemplate(copying: index) }, removeCard: { requestTemplateRemoval(index) }), note: note, save: save)
            .onAppear { cardPageShown = true }.onDisappear { cardPageShown = false }
    }
    /// A new card type copies an existing one, and says how many cards it makes first.
    private var addTemplateControl: some View {
        Group {
            if templates.count > 1 {
                Menu {
                    ForEach(templates.indices, id: \.self) { index in
                        Button(AppText.localized("「\(String(templates[index]["name"] as? String ?? ""))」をもとに追加")) { prepareTemplate(copying: index) }
                    }
                } label: { Text(AppText.localized("テンプレートを追加")).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()) }
            } else { Button(AppText.localized("テンプレートを追加")) { prepareTemplate(copying: 0) } }
        }
        .accessibilityIdentifier("notetype-template-add")
    }
    private func prepareTemplate(copying index: Int) {
        let template = NoteTypeDraft.newTemplate(copying: index, of: templates) { AppText.localized("カード \($0)") }
        busy = true
        Task {
            defer { busy = false }
            do { addingCards = try await model.engine.cardsCreated(typeID: type.id, template: template); addingTemplate = template }
            catch { self.error = error.localizedDescription }
        }
    }
    /// Upstream refuses to leave a note without any card, and counts the affected cards first.
    private func removeFields(_ offsets: IndexSet) {
        guard offsets.allSatisfy(fields.indices.contains) else { return }
        var result = fields; result.remove(atOffsets: offsets); schema["fields"] = result; dirty = true
    }
    private func requestTemplateRemoval(_ index: Int) {
        guard templates.indices.contains(index) else { return }
        guard templates.count > 1 else { error = AppText.localized("ノートタイプには少なくとも1つのカードテンプレートが必要です。"); return }
        let kept = Set(templates.enumerated().filter { $0.offset != index }.compactMap { NoteTypeDraft.storedOrdinal($0.element) })
        let removed = NoteTypeDraft.elements(original, "templates").compactMap(NoteTypeDraft.storedOrdinal).filter { !kept.contains($0) }
        let current = NoteTypeDraft.storedOrdinal(templates[index]).map { [$0] } ?? []
        busy = true
        Task {
            defer { busy = false }
            do {
                if !current.isEmpty, try await model.engine.cardTemplateUse(typeID: type.id, removing: removed).orphanedNotes > 0 {
                    error = AppText.localized("このカードを削除すると、カードが1枚もないノートができます。先に別のカードテンプレートを追加するか、ノートを削除してください。"); return
                }
                removingCards = try await model.engine.cardTemplateUse(typeID: type.id, removing: current).cards
                removingTemplate = index
            } catch { self.error = error.localizedDescription }
        }
    }
    private func save() {
        if let problem = NoteTypeDraft.problem(in: schema, otherTypeNames: otherNames) {
            switch problem {
            case .emptyTypeName: error = AppText.localized("ノートタイプの名前を入力してください。")
            case .usedTypeName: error = AppText.localized("同じ名前のノートタイプがあります。別の名前を入力してください。")
            case .emptyFieldName: error = AppText.localized("フィールドの名前を入力してください。")
            case .usedFieldName(let name): error = AppText.localized("フィールド「\(String(name))」が重複しています。")
            case .emptyCardName: error = AppText.localized("カードテンプレートの名前を入力してください。")
            case .usedCardName(let name): error = AppText.localized("カードテンプレート「\(String(name))」が重複しています。")
            }
            return
        }
        guard NoteTypeDraft.changesStructure(from: original, to: schema) else { write(); return }
        busy = true
        Task {
            var confirm = true
            do { confirm = try await model.engine.schemaChangeForcesOneWaySync() } catch { self.error = error.localizedDescription; busy = false; return }
            busy = false
            if confirm { confirmingStructure = true } else { write() }
        }
    }
    private func write() {
        busy = true
        Task {
            defer { busy = false }
            do { try await model.engine.saveNoteType(schema); dirty = false; model.refreshAfterEditing(); dismiss() }
            catch { self.error = error.localizedDescription }
        }
    }
    private func restore(_ kind: StockNoteType?) {
        busy = true
        Task {
            defer { busy = false }
            do {
                try await model.engine.restoreNoteTypeToStock(type.id, kind: kind?.rawValue)
                schema = try await model.engine.noteType(type.id); original = schema; dirty = false
                model.refreshAfterEditing()
            } catch { self.error = error.localizedDescription }
        }
    }
    private func text(_ key: String) -> Binding<String> { Binding(get: { schema[key] as? String ?? "" }, set: { schema[key] = $0; dirty = true }) }
    private func configText(_ key: String) -> Binding<String> {
        Binding(get: { (schema["config"] as? [String: Any])?[key] as? String ?? "" }, set: { value in var config = schema["config"] as? [String: Any] ?? [:]; config[key] = value; schema["config"] = config; dirty = true })
    }
    private var sortField: Binding<Int> {
        Binding(get: { (schema["config"] as? [String: Any])?["sortFieldIdx"] as? Int ?? 0 }, set: { value in var config = schema["config"] as? [String: Any] ?? [:]; config["sortFieldIdx"] = value; schema["config"] = config; dirty = true })
    }
    private func element(_ key: String, _ index: Int) -> Binding<[String: Any]> {
        Binding(get: { (schema[key] as? [[String: Any]] ?? [])[index] }, set: { value in var array = schema[key] as? [[String: Any]] ?? []; guard array.indices.contains(index) else { return }; array[index] = value; schema[key] = array; dirty = true })
    }
}

struct NoteFieldEditor: View {
    @Binding var value: [String: Any]
    private var selectedLanguage: Binding<String> {
        Binding(
            get: { FieldLanguageHint.language(value["config"] as? [String: Any] ?? [:]) ?? "" },
            set: { value["config"] = FieldLanguageHint.setting($0.isEmpty ? nil : $0, in: value["config"] as? [String: Any] ?? [:]) }
        )
    }
    var body: some View {
        Form {
            TextField(AppText.localized("フィールド名"), text: text("name", config: false))
            TextField(AppText.localized("編集画面のフォント"), text: text("fontName"))
            NavigationLink {
                FieldKeyboardLanguageSearchView(selection: selectedLanguage, languages: keyboardLanguages)
            } label: {
                LabeledContent(AppText.localized("キーボードの言語")) {
                    Text(selectedLanguage.wrappedValue.isEmpty
                         ? AppText.localized("指定なし")
                         : (AppText.locale.localizedString(forIdentifier: selectedLanguage.wrappedValue) ?? selectedLanguage.wrappedValue))
                        .foregroundStyle(.secondary)
                }
            }.accessibilityIdentifier("field-keyboard-language")
            Stepper(AppText.localized("編集画面の文字サイズ: \(size.wrappedValue)"), value: size, in: 8...100)
            Toggle(AppText.localized("右から左に入力"), isOn: boolean("rtl"))
            Toggle(AppText.localized("追加時に値を保持"), isOn: boolean("sticky"))
            Toggle(AppText.localized("プレーンテキスト"), isOn: boolean("plainText"))
            Toggle(AppText.localized("初期状態で折りたたむ"), isOn: boolean("collapsed"))
            Toggle(AppText.localized("検索対象から除外"), isOn: boolean("excludeFromSearch"))
            Toggle(AppText.localized("削除から保護"), isOn: boolean("preventDeletion"))
            TextField(AppText.localized("説明"), text: text("description"), axis: .vertical)
        }.studyThemeSurface().navigationTitle(AppText.localized("フィールド"))
    }
    /// Keyboards enabled on this iPad, a language chosen on another device, and common locales.
    private var keyboardLanguages: [String] {
        let installed = UITextInputMode.activeInputModes.compactMap(\.primaryLanguage).filter { $0 != "emoji" && $0 != "dictation" }
        let current = FieldLanguageHint.language(value["config"] as? [String: Any] ?? [:]).map { [$0] } ?? []
        let common = ["ar", "bg", "ca", "cs", "da", "de", "el", "en", "en-GB", "en-US", "es", "et", "fa", "fi", "fr", "he", "hi", "hr", "hu", "id", "it", "ja", "ko", "lt", "lv", "ms", "nb", "nl", "pl", "pt-BR", "pt-PT", "ro", "ru", "sk", "sl", "sr", "sv", "th", "tr", "uk", "vi", "zh-Hans", "zh-Hant"]
        return Array(Set(installed + current + common)).sorted()
    }
    private func text(_ key: String, config: Bool = true) -> Binding<String> {
        Binding(get: { (config ? value["config"] as? [String: Any] ?? [:] : value)[key] as? String ?? "" }, set: { updated in
            if config { var data = value["config"] as? [String: Any] ?? [:]; data[key] = updated; value["config"] = data }
            else { value[key] = updated }
        })
    }
    private func boolean(_ key: String) -> Binding<Bool> {
        Binding(get: { (value["config"] as? [String: Any])?[key] as? Bool ?? false }, set: { updated in var data = value["config"] as? [String: Any] ?? [:]; data[key] = updated; value["config"] = data })
    }
    private var size: Binding<Int> {
        Binding(get: { (value["config"] as? [String: Any])?["fontSize"] as? Int ?? 20 }, set: { updated in var data = value["config"] as? [String: Any] ?? [:]; data["fontSize"] = updated; value["config"] = data })
    }
}

private struct FieldKeyboardLanguageSearchView: View {
    @Binding var selection: String
    let languages: [String]
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    private var filtered: [String] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return languages }
        return languages.filter { code in
            let display = AppText.locale.localizedString(forIdentifier: code) ?? code
            return display.localizedCaseInsensitiveContains(trimmed) || code.localizedCaseInsensitiveContains(trimmed)
        }
    }
    var body: some View {
        List {
            if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button {
                    selection = ""
                    dismiss()
                } label: {
                    HStack {
                        Text(AppText.localized("指定なし")).foregroundStyle(.primary)
                        Spacer()
                        if selection.isEmpty { Image(systemName: "checkmark") }
                    }.frame(maxWidth: .infinity).contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("field-keyboard-language-none")
            }
            ForEach(filtered, id: \.self) { code in
                Button {
                    selection = code
                    dismiss()
                } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(AppText.locale.localizedString(forIdentifier: code) ?? code).foregroundStyle(.primary)
                            Text(code).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if selection == code { Image(systemName: "checkmark") }
                    }.frame(maxWidth: .infinity).contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("field-keyboard-language-" + code)
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: AppText.localized("言語を検索"))
        .studyThemeSurface()
        .navigationTitle(AppText.localized("キーボードの言語"))
    }
}

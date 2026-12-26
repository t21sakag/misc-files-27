import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// The field which commands act on, with its cursor.
@MainActor final class FieldEditingContext: ObservableObject {
    weak var active: FieldTextView?
    private(set) var selections: [Int: NSRange] = [:]
    @Published var lastField = 0
    private var views: [Int: Weak] = [:]
    private var awaited: Int?
    private struct Weak { weak var view: FieldTextView? }
    func appeared(_ view: FieldTextView) {
        views[view.field] = Weak(view: view)
        guard awaited == view.field else { return }
        // The list adds the field while it draws itself. The cursor's field is published, which must wait until that is over (51856691844).
        Task { [weak self, weak view] in
            guard let self, let view, awaited == view.field else { return }
            focus(view.field)
        }
    }
    /// A field which is not on screen yet receives the cursor as soon as it appears.
    func focus(_ field: Int) {
        guard let view = views[field]?.view, view.window != nil else { awaited = field; return }
        awaited = nil
        view.becomeFirstResponder()
    }
    func focused(_ field: Int, view: FieldTextView) { active = view; awaited = nil; if lastField != field { lastField = field } }
    func selected(_ range: NSRange, field: Int) { selections[field] = range }
    func forget() { selections = [:] }
    /// Shows an edit which was made outside the text view and moves the cursor.
    /// Both happen at once, so typing continues in the right place even when
    /// it arrives before SwiftUI's next update.
    func replaced(with text: String, selection range: NSRange, field: Int) {
        if let active, active.field == field, range.location + range.length <= (text as NSString).length {
            if active.text != text { active.text = text }
            active.selectedRange = range
        }
        selections[field] = range
    }
}

final class FieldTextView: UITextView {
    var field = 0
    var languageHint: String?
    var appeared: (FieldTextView) -> Void = { _ in }
    var shortcuts: [KeyboardAction] = []
    var receiveMedia: ((NSItemProvider, String) -> Void)?
    /// Control keys also belong to Japanese conversion while it is running.
    override var keyCommands: [UIKeyCommand]? {
        (super.keyCommands ?? []) + (markedTextRange == nil ? shortcuts.map { $0.priorityCommand(#selector(performShortcut(_:))) } : [])
    }
    @objc private func performShortcut(_ command: UIKeyCommand) { shortcuts.first { $0.matches(command) }?.run(from: "field") }
    override func layoutSubviews() {
        super.layoutSubviews()
        if isFirstResponder { KeyboardClick.turnOff(for: self, shortcuts: shortcuts) }
    }
    @discardableResult override func becomeFirstResponder() -> Bool {
        defer { if isFirstResponder { KeyboardClick.turnOff(for: self, shortcuts: shortcuts) } }
        return super.becomeFirstResponder()
    }
    @discardableResult override func resignFirstResponder() -> Bool {
        KeyboardClick.restore(after: self)
        return super.resignFirstResponder()
    }
    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        if newWindow == nil { KeyboardClick.restore(after: self) }
    }
    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        KeyboardClick.pressed(presses, in: self, shortcuts: shortcuts)
        super.pressesBegan(presses, with: event)
    }
    /// Set only when everything on the pasteboard is a picture, a sound or a film.
    private var pasteboardMedia: [(NSItemProvider, String)]? {
        let providers = UIPasteboard.general.itemProviders
        let media = providers.compactMap { provider in ShareProviderFile.mediaType(provider).map { (provider, $0) } }
        return media.isEmpty || media.count < providers.count ? nil : media
    }
    /// A plain text view offers to paste text only, whatever its paste configuration accepts.
    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if action == #selector(performShortcut(_:)) { return true }
        if action == #selector(paste(_:)), isEditable, receiveMedia != nil, pasteboardMedia != nil { return true }
        return super.canPerformAction(action, withSender: sender)
    }
    override func paste(_ sender: Any?) {
        guard let receiveMedia, let media = pasteboardMedia else { super.paste(sender); return }
        for (provider, type) in media { receiveMedia(provider, type) }
    }
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { appeared(self) }
    }
    /// iPadOS asks for this when editing starts; the user can still switch keyboards.
    override var textInputMode: UITextInputMode? {
        let modes = UITextInputMode.activeInputModes
        if let languageHint, let match = FieldLanguageHint.match(languageHint, in: modes.compactMap(\.primaryLanguage)) {
            return modes.first { $0.primaryLanguage == match }
        }
        return super.textInputMode
    }
}

struct FieldTextEditor: UIViewRepresentable {
    @Binding var text: String
    let field: Int
    let editing: FieldEditingContext
    var font: UIFont
    var rightToLeft = false
    var capitalize = true
    var languageHint: String?
    var minimumHeight: CGFloat = 140
    var identifier: String?
    /// Templates and styling must keep their straight quotes and double hyphens.
    var code = false
    /// Takes a pasted or dropped picture, sound or film with the type to load. It must start loading at once.
    var receiveMedia: ((NSItemProvider, String) -> Void)?
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> FieldTextView {
        let view = FieldTextView()
        view.delegate = context.coordinator
        view.backgroundColor = .clear
        view.isEditable = true
        view.alwaysBounceVertical = false
        view.accessibilityIdentifier = identifier ?? "note-field-\(field)"
        view.autocorrectionType = .no
        if code {
            view.smartQuotesType = .no
            view.smartDashesType = .no
            view.smartInsertDeleteType = .no
            view.spellCheckingType = .no
        }
        if receiveMedia != nil {
            let text = NSString.readableTypeIdentifiersForItemProvider + NSAttributedString.readableTypeIdentifiersForItemProvider
            view.pasteConfiguration = UIPasteConfiguration(acceptableTypeIdentifiers: text + [UTType.image, .audio, .movie].map(\.identifier))
            view.pasteDelegate = context.coordinator
            view.textDropDelegate = context.coordinator
        }
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.text = text
        configure(view)
        view.appeared = { [weak editing] in editing?.appeared($0) }
        return view
    }
    func updateUIView(_ view: FieldTextView, context: Context) {
        context.coordinator.parent = self
        view.shortcuts = context.environment.fieldShortcuts
        view.receiveMedia = receiveMedia
        // Replacing text during Japanese conversion would cancel it.
        if view.markedTextRange == nil, view.text != text { view.text = text }
        configure(view)
    }
    /// Grows with the text, then scrolls inside the field. The whole row takes taps.
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: FieldTextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
        let height = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        return CGSize(width: width, height: max(minimumHeight, min(600, height)))
    }
    private func configure(_ view: FieldTextView) {
        view.field = field
        view.languageHint = languageHint
        if view.font != font { view.font = font }
        if view.textColor != .label { view.textColor = .label }
        let capitalization: UITextAutocapitalizationType = capitalize ? .sentences : .none
        if view.autocapitalizationType != capitalization { view.autocapitalizationType = capitalization }
        // Setting these again lays the text out again, even without a change.
        let direction: UISemanticContentAttribute = rightToLeft ? .forceRightToLeft : .forceLeftToRight
        if view.semanticContentAttribute != direction { view.semanticContentAttribute = direction }
        let alignment: NSTextAlignment = rightToLeft ? .right : .left
        if view.textAlignment != alignment { view.textAlignment = alignment }
    }
    @MainActor final class Coordinator: NSObject, UITextViewDelegate, UITextPasteDelegate, UITextDropDelegate {
        var parent: FieldTextEditor
        /// Used for a drop, and for pasting text together with files.
        func textPasteConfigurationSupporting(_ textPasteConfigurationSupporting: UITextPasteConfigurationSupporting, transform item: UITextPasteItem) {
            guard let receive = parent.receiveMedia, let type = ShareProviderFile.mediaType(item.itemProvider) else { item.setDefaultResult(); return }
            item.setNoResult()
            receive(item.itemProvider, type)
        }
        /// A dropped file goes where it was let go. It is loaded later, so the place is kept as the cursor.
        func textDroppableView(_ textDroppableView: UIView & UITextDroppable, willPerformDrop drop: UITextDropRequest) {
            guard parent.receiveMedia != nil, let view = textDroppableView as? FieldTextView,
                  drop.dropSession.items.contains(where: { ShareProviderFile.mediaType($0.itemProvider) != nil }) else { return }
            let place = NSRange(location: view.offset(from: view.beginningOfDocument, to: drop.dropPosition), length: 0)
            view.selectedRange = place
            parent.editing.selected(place, field: parent.field)
        }
        init(_ parent: FieldTextEditor) { self.parent = parent }
        func textViewDidBeginEditing(_ textView: UITextView) {
            if let view = textView as? FieldTextView { parent.editing.focused(parent.field, view: view) }
        }
        func textViewDidChange(_ textView: UITextView) { if parent.text != textView.text { parent.text = textView.text } }
        func textViewDidChangeSelection(_ textView: UITextView) {
            if textView.isFirstResponder { parent.editing.selected(textView.selectedRange, field: parent.field) }
        }
    }
}

/// Plain monospaced source: card templates and their styling.
struct CodeTextEditor: View {
    @Binding var text: String
    var field = 0
    var shared: FieldEditingContext?
    let identifier: String
    var minimumHeight: CGFloat = 140
    @StateObject private var own = FieldEditingContext()
    var body: some View {
        FieldTextEditor(text: $text, field: field, editing: shared ?? own,
                        font: .monospacedSystemFont(ofSize: UIFont.preferredFont(forTextStyle: .body).pointSize, weight: .regular),
                        capitalize: false, minimumHeight: minimumHeight, identifier: identifier, code: true)
    }
}

/// AnkiDroid's note editor toolbar: the same inserts work in the text and visual editors.
struct FieldFormatBar: View {
    let scrolls: Bool
    let clozeType: Bool
    let highestCloze: Int
    let identifier: String
    let apply: (FieldWrapper) -> Void
    var leading: AnyView? = nil
    @AppStorage(FieldFormatting.customKey) private var customData = Data()
    @State private var addingButton = false
    @State private var changing: FieldWrapper?
    @State private var removing: FieldWrapper?
    @State private var label = ""
    @State private var prefix = ""
    @State private var suffix = ""
    @ViewBuilder private var buttons: some View {
        if let leading { leading } else {
            button(AppText.localized("太字"), "bold", FieldWrapper(label: "b", prefix: "<b>", suffix: "</b>"))
            button(AppText.localized("斜体"), "italic", FieldWrapper(label: "i", prefix: "<i>", suffix: "</i>"))
            button(AppText.localized("下線"), "underline", FieldWrapper(label: "u", prefix: "<u>", suffix: "</u>"))
        }
        if clozeType {
            button(AppText.localized("穴埋め（新しい番号）"), "curlybraces", FieldFormatting.cloze(highestCloze + 1), suffix: "new-cloze")
            button(AppText.localized("穴埋め（同じ番号）"), "curlybraces.square", FieldFormatting.cloze(max(1, highestCloze)), suffix: "same-cloze")
        }
        Menu { ForEach(FieldFormatting.math) { item in Button(item.label) { apply(item) } } } label: { icon("function") }
            .accessibilityLabel(AppText.localized("数式を挿入")).accessibilityIdentifier(identifier + "-math")
        button(AppText.localized("水平線を挿入"), "minus", FieldWrapper(label: "hr", prefix: "<hr>", suffix: ""))
        Menu { ForEach(FieldFormatting.headings, id: \.self) { tag in Button(tag.uppercased()) { apply(FieldFormatting.heading(tag)) } } } label: { icon("textformat.size.larger") }
            .accessibilityLabel(AppText.localized("見出しを挿入"))
        Menu { ForEach(FieldFormatting.fontSizes, id: \.self) { size in Button(size) { apply(FieldFormatting.fontSize(size)) } } } label: { icon("textformat.size") }
            .accessibilityLabel(AppText.localized("文字サイズを変更"))
        ForEach(FieldFormatting.customButtons(customData)) { item in
            Button { apply(item) } label: { Text(item.label).lineLimit(1).frame(minWidth: 32, minHeight: 36) }
                .contextMenu {
                    Button(AppText.localized("ボタンを編集")) { changing = item; label = item.label; prefix = item.prefix; suffix = item.suffix; addingButton = true }
                    Button(AppText.localized("ボタンを削除"), role: .destructive) { removing = item }
                }
        }
        Button { changing = nil; label = ""; prefix = ""; suffix = ""; addingButton = true } label: { icon("plus.square.dashed") }
            .accessibilityLabel(AppText.localized("ボタンを追加")).accessibilityIdentifier(identifier + "-add-button")
    }
    var body: some View {
        Group {
            if scrolls { ScrollView(.horizontal) { HStack { buttons } } }
            else { LazyVGrid(columns: [GridItem(.adaptive(minimum: 40), spacing: 4)], spacing: 4) { buttons } }
        }
        .buttonStyle(.borderless).accessibilityIdentifier(identifier)
        .alert(changing == nil ? AppText.localized("ボタンを追加") : AppText.localized("ボタンを編集"), isPresented: $addingButton) {
            TextField(AppText.localized("ボタンの文字"), text: $label)
            TextField(AppText.localized("選択範囲の前に入れる文字"), text: $prefix).textInputAutocapitalization(.never).autocorrectionDisabled()
            TextField(AppText.localized("選択範囲の後に入れる文字"), text: $suffix).textInputAutocapitalization(.never).autocorrectionDisabled()
            Button(changing == nil ? AppText.localized("追加") : AppText.localized("保存")) {
                customData = FieldFormatting.encoded(FieldFormatting.storing(label: label, prefix: prefix, suffix: suffix, replacing: changing?.id, in: FieldFormatting.customButtons(customData)))
            }
            Button(AppText.localized("キャンセル"), role: .cancel) {}
        }
        .alert(AppText.localized("このボタンを削除しますか？"), isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })) {
            Button(AppText.localized("削除"), role: .destructive) {
                customData = FieldFormatting.encoded(FieldFormatting.customButtons(customData).filter { $0.id != removing?.id }); removing = nil
            }
            Button(AppText.localized("キャンセル"), role: .cancel) { removing = nil }
        }
    }
    private func icon(_ name: String) -> some View { Image(systemName: name).frame(minWidth: 32, minHeight: 36) }
    private func button(_ label: String, _ symbol: String, _ wrapper: FieldWrapper, suffix: String? = nil) -> some View {
        Button { apply(wrapper) } label: { icon(symbol) }.accessibilityLabel(label).accessibilityIdentifier(identifier + "-" + (suffix ?? wrapper.label))
    }
}

import SwiftUI

struct DraftNotePreviewView: View {
    @ObservedObject var model: StudyModel
    let document: NoteDocument
    /// The card being edited. Cloze notes start at their first number, as upstream.
    var editedOrdinal = 0
    @Environment(\.dismiss) private var dismiss
    @State private var choices: [PreviewChoice] = []
    @State private var ordinal = 0
    @State private var error: String?
    var body: some View {
        NavigationStack {
            VStack {
                if choices.count > 1 {
                    Picker(AppText.localized("カード"), selection: $ordinal) { ForEach(choices) { Text($0.name).tag($0.ordinal) } }
                        .accessibilityIdentifier("note-preview-card")
                }
                if !choices.isEmpty {
                    NoteTemplatePreviewView(model: model, typeID: document.typeID, ordinal: ordinal, document: document, embedded: true)
                } else if let error { Text(error).foregroundStyle(.red).padding() }
                else { ProgressView(AppText.localized("プレビューするカードテンプレートを読み込んでいます。")) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .studyThemeSurface().navigationTitle(AppText.localized("カードのプレビュー"))
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(AppText.localized("閉じる")) { dismiss() }.accessibilityIdentifier("note-preview-close") } }
            .task {
                do {
                    let found = try await model.engine.previewChoices(document)
                    ordinal = PreviewChoice.start(found, edited: editedOrdinal)
                    choices = found
                } catch { self.error = error.localizedDescription }
            }
        }
    }
}

struct PreviewChoice: Identifiable, Equatable {
    let ordinal: Int
    let name: String
    var id: Int { ordinal }
    static func start(_ choices: [Self], edited: Int) -> Int {
        choices.contains { $0.ordinal == edited } ? edited : choices.first?.ordinal ?? 0
    }
}
extension Engine {
    /// The card type of the edited card; cloze notes always start at their first number.
    func previewOrdinal(cardID: String?, typeID: String) throws -> Int {
        guard let cardID, (try noteType(typeID)["config"] as? [String: Any])?["kind"] as? String != "KIND_CLOZE" else { return -1 }
        return try call("CardsService.GetCard", ["cid": cardID])["templateIdx"] as? Int ?? 0
    }
    /// The cards this unsaved note would have: cloze numbers, or the card types.
    func previewChoices(_ document: NoteDocument) throws -> [PreviewChoice] {
        let schema = try noteType(document.typeID)
        guard (schema["config"] as? [String: Any])?["kind"] as? String == "KIND_CLOZE" else {
            return (schema["templates"] as? [[String: Any]] ?? []).enumerated().map { PreviewChoice(ordinal: $0.offset, name: $0.element["name"] as? String ?? AppText.localized("カード")) }
        }
        var note = document.raw
        note["fields"] = document.fields
        let numbers = try call("NotesService.ClozeNumbersInNote", note)["numbers"] as? [Int] ?? []
        let sorted = Array(Set(numbers.filter { $0 > 0 })).sorted()
        return (sorted.isEmpty ? [1] : sorted).map { PreviewChoice(ordinal: $0 - 1, name: AppText.localized("穴埋め c\($0)")) }
    }
}
/// Follows the editor without rebuilding the page for every keystroke.
struct InlineNotePreview: View {
    @ObservedObject var model: StudyModel
    let document: NoteDocument
    var editedOrdinal = 0
    @State private var choices: [PreviewChoice] = []
    @State private var ordinal = 0
    @State private var shown: NoteDocument?
    private var content: String { document.typeID + "\u{1E}" + document.fields.joined(separator: "\u{1F}") + "\u{1E}" + document.tags }
    var body: some View {
        VStack {
            if choices.count > 1 {
                Picker(AppText.localized("カード"), selection: $ordinal) { ForEach(choices) { Text($0.name).tag($0.ordinal) } }
                    .accessibilityIdentifier("note-inline-preview-card")
            }
            if let shown {
                NoteTemplatePreviewView(model: model, typeID: shown.typeID, ordinal: ordinal, document: shown, embedded: true)
            } else { ProgressView() }
        }
        .task(id: content) {
            if shown != nil { try? await Task.sleep(for: .milliseconds(400)) }
            guard !Task.isCancelled else { return }
            let next = (try? await model.engine.previewChoices(document)) ?? []
            guard !Task.isCancelled else { return }
            choices = next
            ordinal = PreviewChoice.start(next, edited: shown == nil ? editedOrdinal : ordinal)
            shown = document
        }
    }
}

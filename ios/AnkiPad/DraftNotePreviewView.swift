import SwiftUI

struct DraftNotePreviewView: View {
    @ObservedObject var model: StudyModel
    let document: NoteDocument
    @Environment(\.dismiss) private var dismiss
    @State private var templates: [String] = []
    @State private var ordinals: [Int] = []
    @State private var ordinal = 0
    @State private var selected = false
    @State private var error: String?
    var body: some View {
        NavigationStack {
            List {
                ForEach(templates.indices, id: \.self) { index in
                    Button(templates[index]) { ordinal = ordinals[index]; selected = true }
                }
                if templates.isEmpty { Text(AppText.localized("プレビューするカードテンプレートを読み込んでいます。")) }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .studyThemeSurface().navigationTitle(AppText.localized("カードのプレビュー"))
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(AppText.localized("閉じる")) { dismiss() } } }
            .sheet(isPresented: $selected) { NoteTemplatePreviewView(model: model, typeID: document.typeID, ordinal: ordinal, document: document) }
            .task {
                do {
                    let choices = try await model.engine.previewChoices(document)
                    ordinals = choices.map(\.ordinal); templates = choices.map(\.name)
                } catch { self.error = error.localizedDescription }
            }
        }
    }
}

struct PreviewChoice: Identifiable, Equatable {
    let ordinal: Int
    let name: String
    var id: Int { ordinal }
}
extension Engine {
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
            if !next.contains(where: { $0.ordinal == ordinal }) { ordinal = next.first?.ordinal ?? 0 }
            shown = document
        }
    }
}

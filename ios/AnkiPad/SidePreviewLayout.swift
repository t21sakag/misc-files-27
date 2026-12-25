import SwiftUI

/// Room for an editor and a preview next to each other.
enum SidePreview { static let minimumWidth: CGFloat = 680 }

/// Keeps the editor in place and adds a preview beside it, when there is room.
struct SidePreviewLayout<Editor: View, Preview: View>: View {
    let shown: Bool
    @ViewBuilder let editor: Editor
    @ViewBuilder let preview: Preview
    @State private var width: CGFloat = 0
    var body: some View {
        HStack(spacing: 0) {
            editor
            if shown, width >= SidePreview.minimumWidth {
                Divider()
                preview.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

/// Follows unsaved templates and styling without drawing for every keystroke.
struct InlineTemplatePreview: View {
    @ObservedObject var model: StudyModel
    let schema: [String: Any]
    let ordinal: Int
    @State private var shown: (key: String, schema: [String: Any])?
    private var key: String {
        let templates = schema["templates"] as? [[String: Any]] ?? []
        let config = templates.indices.contains(ordinal) ? templates[ordinal]["config"] as? [String: Any] ?? [:] : [:]
        return [config["qFormat"], config["aFormat"], (schema["config"] as? [String: Any])?["css"]].map { $0 as? String ?? "" }.joined(separator: "\u{1F}")
    }
    var body: some View {
        Group {
            if let shown {
                NoteTemplatePreviewView(model: model, typeID: shown.schema["id"] as? String ?? "0", ordinal: ordinal, draft: shown.schema, revision: shown.key, embedded: true)
            } else { ProgressView() }
        }
        .task(id: key) {
            if shown != nil { try? await Task.sleep(for: .milliseconds(400)) }
            if !Task.isCancelled { shown = (key, schema) }
        }
    }
}

import SwiftUI

/// Room for an editor and a preview next to each other.
enum SidePreview { static let minimumWidth: CGFloat = 680 }

/// Two panes with a divider which can be dragged. The first one stays in place when the second one appears.
struct ResizablePanes<First: View, Second: View>: View {
    private let shown: Bool
    private let first: First
    private let second: Second
    @AppStorage private var share: Double
    @State private var width: CGFloat = 0
    /// Only while the divider is moving.
    @State private var moving: Double?
    @Environment(\.layoutDirection) private var direction
    /// The width is kept separately for each screen.
    init(shown: Bool, storageKey: String, @ViewBuilder first: () -> First, @ViewBuilder second: () -> Second) {
        self.shown = shown; self.first = first(); self.second = second()
        _share = AppStorage(wrappedValue: 0.5, storageKey)
    }
    private var current: Double { PaneShare.clamped(moving ?? share, width: width) }
    var body: some View {
        HStack(spacing: 0) {
            first.frame(width: shown && width > 0 ? width * CGFloat(current) : nil)
            if shown {
                divider.zIndex(1)
                second.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
    private var divider: some View {
        Divider().overlay {
            Capsule().fill(moving == nil ? Color.secondary : Color.accentColor).frame(width: 5, height: 44)
                .frame(width: 24).frame(maxHeight: .infinity).contentShape(Rectangle()).hoverEffect(.highlight)
                .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
                    .onChanged { moving = PaneShare.dragged(from: share, by: $0.translation.width, width: width, rightToLeft: direction == .rightToLeft) }
                    .onEnded { _ in share = current; moving = nil })
                .accessibilityElement().accessibilityLabel(AppText.localized("分割の幅")).accessibilityValue(Text(current, format: .percent.precision(.fractionLength(0))))
                .accessibilityAdjustableAction { change in
                    let step = change == .increment ? 0.1 : change == .decrement ? -0.1 : 0
                    share = PaneShare.clamped(current + step, width: width)
                }
                .accessibilityIdentifier("pane-divider")
        }
    }
}

/// Keeps the editor in place and adds a preview beside it, when there is room.
struct SidePreviewLayout<Editor: View, Preview: View>: View {
    let shown: Bool
    let storageKey: String
    @ViewBuilder let editor: Editor
    @ViewBuilder let preview: Preview
    @State private var width: CGFloat = 0
    var body: some View {
        ResizablePanes(shown: shown && width >= SidePreview.minimumWidth, storageKey: storageKey) { editor } second: { preview }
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

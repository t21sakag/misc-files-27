import SwiftUI

/// Room for an editor and a preview next to each other.
enum SidePreview { static let minimumWidth: CGFloat = 680 }

/// Divides the width it is given. A pane whose width came from the measured width of both kept a sheet laying itself out
/// for ever while it opened (51890546732), so nothing measured takes part here.
private struct PaneLayout: Layout {
    var share: Double
    static var layoutProperties: LayoutProperties {
        var properties = LayoutProperties()
        // Makes the divider a vertical line.
        properties.stackOrientation = .horizontal
        return properties
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let first = subviews.first else { return .zero }
        guard subviews.count == 3 else { return first.sizeThatFits(proposal) }
        return CGSize(width: proposal.width ?? SidePreview.minimumWidth, height: proposal.height ?? first.sizeThatFits(proposal).height)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 3 else {
            subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
            return
        }
        let line = subviews[1].sizeThatFits(ProposedViewSize(width: nil, height: bounds.height)).width
        let widths = PaneShare.widths(share, total: bounds.width, divider: line)
        var x = bounds.minX
        for (view, width) in zip(subviews, [CGFloat(widths.first), line, CGFloat(widths.second)]) {
            view.place(at: CGPoint(x: x, y: bounds.minY), proposal: ProposedViewSize(width: width, height: bounds.height))
            x += width
        }
    }
}

/// Two panes with a divider which can be dragged. The first one stays in place when the second one appears.
struct ResizablePanes<First: View, Second: View>: View {
    private let shown: Bool
    private let first: First
    private let second: Second
    @AppStorage private var share: Double
    /// Only for moving the divider and for its spoken value.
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
        PaneLayout(share: moving ?? share) {
            first
            if shown {
                divider.zIndex(1)
                // One pane even while its content has not been loaded.
                ZStack { second }.frame(maxWidth: .infinity, maxHeight: .infinity)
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
    @State private var hasRoom = false
    var body: some View {
        ResizablePanes(shown: shown && hasRoom, storageKey: storageKey) { editor } second: { preview }
            .onGeometryChange(for: Bool.self) { $0.size.width >= SidePreview.minimumWidth } action: { hasRoom = $0 }
    }
}

/// Follows unsaved templates and styling without drawing for every keystroke.
struct InlineTemplatePreview: View {
    @ObservedObject var model: StudyModel
    let schema: [String: Any]
    let ordinal: Int
    var note: NoteDocument?
    @State private var shown: (key: String, schema: [String: Any])?
    private var key: String {
        let templates = schema["templates"] as? [[String: Any]] ?? []
        let config = templates.indices.contains(ordinal) ? templates[ordinal]["config"] as? [String: Any] ?? [:] : [:]
        return [config["qFormat"], config["aFormat"], (schema["config"] as? [String: Any])?["css"]].map { $0 as? String ?? "" }.joined(separator: "\u{1F}")
    }
    var body: some View {
        Group {
            if let shown {
                NoteTemplatePreviewView(model: model, typeID: shown.schema["id"] as? String ?? "0", ordinal: ordinal, document: note, draft: shown.schema, revision: shown.key, embedded: true)
            } else { ProgressView() }
        }
        .task(id: key) {
            if shown != nil { try? await Task.sleep(for: .milliseconds(400)) }
            if !Task.isCancelled { shown = (key, schema) }
        }
    }
}

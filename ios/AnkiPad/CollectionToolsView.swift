import SwiftUI
import WebKit

/// Lists cards whose templates no longer produce a question and deletes them on request.
struct EmptyCardsView: View {
    @ObservedObject var model: StudyModel
    /// Opens a note from the report. The caller owns the browser presentation.
    let openNote: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var report: EmptyCardsReport?
    @State private var keepNotes = true
    @State private var removed: Int?
    @State private var busy = false
    @State private var error: String?
    var body: some View {
        NavigationStack {
            List {
                if busy { ProgressView(AppText.localized("処理中…")) }
                if let removed { Text(AppText.localized("\(removed)枚のカードを削除しました。")).accessibilityIdentifier("empty-cards-result") }
                else if let report {
                    if report.isEmpty { Text(AppText.localized("空のカードはありません。")).accessibilityIdentifier("empty-cards-none") }
                    else {
                        Section {
                            Toggle(AppText.localized("有効なカードのないノートを残す"), isOn: $keepNotes).accessibilityIdentifier("empty-cards-keep-notes")
                            Button(AppText.localized("空のカードを削除"), role: .destructive) { remove(report) }.accessibilityIdentifier("empty-cards-delete")
                        } footer: { Text(AppText.localized("バックアップを保存してから削除します。削除は取り消せます。")) }
                        Section(AppText.localized("結果")) {
                            ForEach(Array(report.lines.enumerated()), id: \.offset) { _, line in
                                if let noteID = line.noteID {
                                    Button(line.text) { dismiss(); openNote(noteID) }.accessibilityIdentifier("empty-cards-note-" + noteID)
                                } else { Text(line.text).font(.headline) }
                            }
                        }
                    }
                }
            }
            .disabled(busy).accessibilityIdentifier("empty-cards-list")
            .studyThemeSurface().navigationTitle(AppText.localized("空のカード"))
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(AppText.localized("閉じる")) { dismiss() }.disabled(busy).accessibilityIdentifier("empty-cards-close") } }
            .interactiveDismissDisabled(busy)
            .alert(AppText.localized("処理できませんでした"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button(AppText.localized("閉じる"), role: .cancel) { error = nil }
            } message: { Text(error ?? "") }
            .task { run { report = try await model.engine.emptyCards() } }
        }
    }
    private func remove(_ report: EmptyCardsReport) {
        run { removed = try await model.engine.removeEmptyCards(report, preservingNotes: keepNotes) }
    }
    private func run(_ operation: @escaping () async throws -> Void) {
        guard !busy else { return }
        busy = true
        Task { defer { busy = false }; do { try await operation() } catch { self.error = error.localizedDescription } }
    }
}

/// Stock kinds offered when an older note type did not record where it came from.
enum StockNoteType: String, CaseIterable, Identifiable {
    case basic = "KIND_BASIC", reversed = "KIND_BASIC_AND_REVERSED", optionalReversed = "KIND_BASIC_OPTIONAL_REVERSED"
    case typing = "KIND_BASIC_TYPING", cloze = "KIND_CLOZE", occlusion = "KIND_IMAGE_OCCLUSION"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .basic: AppText.localized("基本")
        case .reversed: AppText.localized("基本（裏表）")
        case .optionalReversed: AppText.localized("基本（裏表を任意に選択）")
        case .typing: AppText.localized("基本（解答を入力）")
        case .cloze: AppText.localized("穴埋め")
        case .occlusion: AppText.localized("画像穴埋め")
        }
    }
    /// `nil` when the note type did not store its origin.
    static func recorded(in noteType: [String: Any]) -> StockNoteType? {
        let value = (noteType["config"] as? [String: Any])?["originalStockKind"] as? String ?? ""
        return allCases.first { "ORIGINAL_STOCK_" + $0.rawValue == value }
    }
}

/// Prints a finished page to a paginated A4 PDF.
@MainActor enum PagePDF {
    private final class Renderer: UIPrintPageRenderer {
        static let page = CGRect(x: 0, y: 0, width: 595.2, height: 841.8)
        override var paperRect: CGRect { Self.page }
        override var printableRect: CGRect { Self.page.insetBy(dx: 28, dy: 28) }
    }
    static func write(_ view: WKWebView, name: String) throws -> URL {
        let renderer = Renderer()
        renderer.addPrintFormatter(view.viewPrintFormatter(), startingAtPageAt: 0)
        let data = NSMutableData()
        UIGraphicsBeginPDFContextToData(data, Renderer.page, nil)
        renderer.prepare(forDrawingPages: NSRange(location: 0, length: renderer.numberOfPages))
        for page in 0..<renderer.numberOfPages {
            UIGraphicsBeginPDFPage()
            renderer.drawPage(at: page, in: Renderer.page)
        }
        UIGraphicsEndPDFContext()
        guard renderer.numberOfPages > 0 else { throw EngineError(message: AppText.localized("PDFを作成できませんでした。")) }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("export", isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(name)
        try data.write(to: url, options: .atomic)
        return url
    }
}

extension StudyModel {
    /// Waits for the presenting sheet to finish closing before the browser opens.
    func openBrowser(search: String) {
        browserSearch = search
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.showingBrowser = true }
    }
}

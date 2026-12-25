import SwiftUI

/// Takes the place of a plain message when the collection cannot be opened, as in upstream.
/// Nothing here deletes the present file, and nothing happens without a choice.
struct CollectionRecoveryView: View {
    @ObservedObject var model: StudyModel
    let problem: String
    private enum Choice { case restore(CollectionBackup), download, create }
    @State private var backups: [CollectionBackup] = []
    @State private var choice: Choice?
    @State private var error: String?
    @State private var busy = false
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(AppText.localized("コレクションを開けませんでした。ファイルが壊れているか、空き容量が足りない可能性があります。")).accessibilityIdentifier("recovery-message")
                    Text(problem).font(.footnote.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
                    Button(AppText.localized("もう一度開く"), systemImage: "arrow.clockwise") { retry() }.accessibilityIdentifier("recovery-retry")
                } footer: { Text(AppText.localized("下の方法を選んでも、今のファイルは消さずに残します。画像と音声もそのまま使います。")) }
                Section(AppText.localized("保存済みバックアップ")) {
                    if backups.isEmpty { Text(AppText.localized("保存済みバックアップはありません。")).foregroundStyle(.secondary) }
                    ForEach(backups) { backup in
                        Button { choice = .restore(backup) } label: {
                            LabeledContent(backup.date.formatted(), value: ByteCountFormatter.string(fromByteCount: backup.size, countStyle: .file))
                        }.accessibilityIdentifier("recovery-backup-" + backup.id)
                    }
                }
                Section(AppText.localized("その他の方法")) {
                    if model.account != nil {
                        Button(AppText.localized("AnkiWebから取得し直す"), systemImage: "arrow.down.circle") { choice = .download }.accessibilityIdentifier("recovery-download")
                    }
                    ShareLink(item: model.engine.root.appendingPathComponent("collection.anki2")) { Label(AppText.localized("今のファイルを書き出す"), systemImage: "square.and.arrow.up") }
                    Button(AppText.localized("空のコレクションで始める"), systemImage: "plus.square", role: .destructive) { choice = .create }.accessibilityIdentifier("recovery-create")
                }
                if busy { ProgressView(AppText.localized("処理中…")) }
            }
            .disabled(busy)
            .accessibilityIdentifier("recovery-form").studyThemeSurface().navigationTitle(AppText.localized("コレクションの復旧"))
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(AppText.localized("閉じる")) { model.openProblem = nil }.disabled(busy).accessibilityIdentifier("recovery-close") } }
            .interactiveDismissDisabled()
            .alert(title, isPresented: Binding(get: { choice != nil }, set: { if !$0, choice != nil { choice = nil } })) {
                Button(action, role: .destructive) { if let choice { perform(choice) } }
                Button(AppText.localized("キャンセル"), role: .cancel) {}
            } message: { Text(message) }
            .task { backups = (try? await model.engine.backups()) ?? [] }
        }
        .alert(AppText.localized("処理できませんでした"), isPresented: Binding(get: { error != nil }, set: { if !$0, error != nil { error = nil } })) {
            Button(AppText.localized("閉じる"), role: .cancel) {}
        } message: { Text(error ?? "") }
    }
    private var title: String {
        switch choice {
        case .restore: AppText.localized("このバックアップに戻しますか？")
        case .download: AppText.localized("AnkiWebから取得し直しますか？")
        default: AppText.localized("空のコレクションで始めますか？")
        }
    }
    private var action: String {
        switch choice {
        case .restore: AppText.localized("復元")
        case .download: AppText.localized("取得する")
        default: AppText.localized("始める")
        }
    }
    private var message: String {
        switch choice {
        case .restore(let backup): AppText.localized("\(String(backup.date.formatted()))より後の変更は含まれません。")
        case .download: AppText.localized("最後の同期より後の変更は含まれません。")
        default: AppText.localized("カードと学習履歴は空になります。")
        }
    }
    private func retry() {
        run {
            if let problem = await model.engine.openProblem() { throw EngineError(message: problem) }
            finish()
        }
    }
    private func perform(_ choice: Choice) {
        run {
            switch choice {
            case .restore(let backup): try await model.engine.restoreCollection(backup.url); finish()
            case .create: try await model.engine.replaceBrokenWithNewCollection(); finish()
            case .download:
                // An empty collection can only be filled from the server, never the other way round.
                try await model.engine.replaceBrokenWithNewCollection()
                model.openProblem = nil
                model.synchronize()
            }
        }
    }
    private func finish() { model.openProblem = nil; model.refresh() }
    private func run(_ operation: @escaping () async throws -> Void) {
        guard !busy, !model.busy else { return }
        busy = true
        Task { defer { busy = false }; do { try await operation() } catch { self.error = error.localizedDescription } }
    }
}

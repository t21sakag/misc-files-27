import AVKit
import SwiftUI

/// A chosen recording or film, before it becomes part of the note.
struct MediaInsertRequest: Identifiable {
    let id = UUID()
    let url: URL
    let field: Int
}

/// Lets the chosen file be played first, as upstream's media screen does.
struct MediaInsertConfirmationView: View {
    let request: MediaInsertRequest
    let insert: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var player: AVPlayer?
    @State private var access = false
    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Text(request.url.lastPathComponent).font(.headline).multilineTextAlignment(.center)
                    .accessibilityIdentifier("media-insert-name")
                if let player { VideoPlayer(player: player).frame(maxHeight: 360) }
                Text(AppText.localized("再生できない形式のファイルも挿入できます。")).font(.footnote).foregroundStyle(.secondary)
            }
            .padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .studyThemeSurface().navigationTitle(AppText.localized("メディアを挿入"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(AppText.localized("キャンセル")) { dismiss() }.accessibilityIdentifier("media-insert-cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(AppText.localized("挿入")) { insert(); dismiss() }.accessibilityIdentifier("media-insert-confirm")
                }
            }
        }
        .onAppear {
            guard player == nil else { return }
            access = request.url.startAccessingSecurityScopedResource()
            player = AVPlayer(url: request.url)
        }
        .onDisappear {
            player?.pause(); player = nil
            if access { request.url.stopAccessingSecurityScopedResource(); access = false }
        }
    }
}

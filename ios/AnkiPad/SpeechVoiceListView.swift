import SwiftUI
import UIKit

/// The voices a {{tts-voices:}} link lists. Tapping one copies the name for a template.
struct SpeechVoiceListView: View {
    @ObservedObject var model: StudyModel
    @Environment(\.dismiss) private var dismiss
    @State private var voices: [InstalledSpeechVoice] = []
    @State private var query = ""
    @State private var copied: String?
    private var shown: [InstalledSpeechVoice] {
        voices.filter { query.isEmpty || $0.name.localizedStandardContains(query) || $0.language.localizedStandardContains(query) }
            .sorted { ($0.language, $0.name, $0.id) < ($1.language, $1.name, $1.id) }
    }
    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(shown, id: \.id) { voice in
                        Button {
                            UIPasteboard.general.string = voice.id
                            copied = voice.id
                        } label: {
                            HStack {
                                Text(voice.name + " · " + voice.language)
                                Spacer()
                                Image(systemName: copied == voice.id ? "checkmark" : "doc.on.doc").foregroundStyle(.secondary).accessibilityHidden(true)
                            }.contentShape(Rectangle())
                        }
                        .accessibilityValue(copied == voice.id ? AppText.localized("コピーしました") : "")
                        .accessibilityIdentifier("speech-list-" + voice.id)
                    }
                } footer: { Text(AppText.localized("タップすると、テンプレートで使う音声名をコピーします。")) }
            }
            .searchable(text: $query, prompt: AppText.localized("音声・言語を検索"))
            .accessibilityIdentifier("speech-voice-list")
            .studyThemeSurface().navigationTitle(AppText.localized("利用できる音声"))
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(AppText.localized("閉じる")) { dismiss() }.accessibilityIdentifier("speech-list-close") } }
        }
        .task { voices = model.installedSpeechVoices }
    }
}

import SwiftUI
import UIKit

/// The voices a {{tts-voices:}} link lists. Tapping one plays the sample; its button copies the name for a template.
struct SpeechVoiceListView: View {
    @ObservedObject var model: StudyModel
    @Environment(\.dismiss) private var dismiss
    @State private var voices: [InstalledSpeechVoice] = []
    @State private var query = ""
    @State private var copied: String?
    @State private var sample = AppText.localized("これは音声の見本です。")
    @State private var audio = CardAudio()
    private var shown: [InstalledSpeechVoice] {
        voices.filter { query.isEmpty || $0.name.localizedStandardContains(query) || $0.language.localizedStandardContains(query) }
            .sorted { ($0.language, $0.name, $0.id) < ($1.language, $1.name, $1.id) }
    }
    var body: some View {
        NavigationStack {
            List {
                Section(AppText.localized("読み上げる文")) {
                    TextField(AppText.localized("読み上げる文"), text: $sample).accessibilityIdentifier("speech-list-sample")
                }
                Section {
                    ForEach(shown, id: \.id) { voice in
                        HStack {
                            Button { play(voice) } label: {
                                HStack { Text(voice.name + " · " + voice.language); Spacer() }.contentShape(Rectangle())
                            }.accessibilityIdentifier("speech-list-" + voice.id)
                            Button {
                                UIPasteboard.general.string = voice.id
                                copied = voice.id
                            } label: { Image(systemName: copied == voice.id ? "checkmark" : "doc.on.doc").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle()) }
                                .accessibilityLabel(AppText.localized("音声名をコピー"))
                                .accessibilityValue(copied == voice.id ? AppText.localized("コピーしました") : "")
                                .accessibilityIdentifier("speech-list-copy-" + voice.id)
                        }.buttonStyle(.borderless)
                    }
                } footer: { Text(AppText.localized("タップすると見本を読み上げます。右のボタンは、テンプレートで使う音声名をコピーします。")) }
            }
            .searchable(text: $query, prompt: AppText.localized("音声・言語を検索"))
            .accessibilityIdentifier("speech-voice-list")
            .studyThemeSurface().navigationTitle(AppText.localized("利用できる音声"))
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(AppText.localized("閉じる")) { dismiss() }.accessibilityIdentifier("speech-list-close") } }
        }
        .task { voices = model.installedSpeechVoices }
        .onDisappear { audio.stop() }
    }
    private func play(_ voice: InstalledSpeechVoice) {
        let tag: [String: Any] = ["fieldText": sample, "lang": voice.language, "voices": [voice.id], "speed": 1.0]
        audio.play([["tts": tag]], media: model.engine.media, voices: model.speechVoiceCache)
    }
}

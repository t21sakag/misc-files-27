import SwiftUI
import UIKit

struct ReviewSpeechVoiceView: View {
    @ObservedObject var model: StudyModel
    let request: ReviewSpeechRequest
    @State private var choice: ReviewSpeechChoice
    @State private var query = ""
    @State private var error: String?
    @State private var confirmingResetAll = false
    @State private var statusMessage: String?
    @State private var statusTask: Task<Void, Never>?
    @FocusState private var searchFocused: Bool
    init(model: StudyModel, request: ReviewSpeechRequest) {
        self.model = model; self.request = request
        _choice = State(initialValue: ReviewSpeechPreferences.load(profileID: request.profileID, scope: request.context.scope) ?? .system)
    }
    private var voices: [InstalledSpeechVoice] {
        request.voices.filter { query.isEmpty || $0.name.localizedStandardContains(query) || $0.language.localizedStandardContains(query) }
            .sorted { ($0.language, $0.name, $0.id) < ($1.language, $1.name, $1.id) }
    }
    private func showStatus(_ message: String) {
        statusTask?.cancel()
        statusMessage = message
        UIAccessibility.post(notification: .announcement, argument: message)
        statusTask = Task {
            do { try await Task.sleep(nanoseconds: 2_500_000_000) }
            catch { return }
            statusMessage = nil
        }
    }
    private func copyTemplateVoiceName(_ voice: InstalledSpeechVoice) {
        UIPasteboard.general.string = voice.id
        showStatus(AppText.localized("テンプレート用の音声名をコピーしました。"))
    }
    private func row(_ value: ReviewSpeechChoice, title: String, id: String, copyVoice: InstalledSpeechVoice? = nil) -> some View {
        HStack {
            Button { searchFocused = false; model.audio.stop(); choice = value } label: {
                Text(title).foregroundStyle(.primary)
                    .frame(maxWidth: .infinity, minHeight: copyVoice == nil ? nil : 44, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.borderless).accessibilityIdentifier("speech-choice-" + id).accessibilityValue(choice == value ? AppText.localized("選択中") : "")
            // Outside the button, so choosing a row does not change what the button contains.
            // The button's value already says that the row is chosen.
            Image(systemName: "checkmark").foregroundStyle(.tint).opacity(value == choice ? 1 : 0).accessibilityHidden(true)
            if let copyVoice {
                Button { copyTemplateVoiceName(copyVoice) } label: {
                    Image(systemName: "doc.on.doc").foregroundStyle(.secondary)
                        .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(AppText.localized("テンプレート用の名前をコピー"))
                .accessibilityIdentifier("speech-copy-voice-" + copyVoice.id)
            }
        }
        .contextMenu {
            if let copyVoice {
                Button(AppText.localized("テンプレート用の名前をコピー"), systemImage: "doc.on.doc") {
                    copyTemplateVoiceName(copyVoice)
                }
            }
        }
    }
    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField(AppText.localized("音声・言語を検索"), text: $query)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .focused($searchFocused).submitLabel(.done).onSubmit { searchFocused = false }
                        .accessibilityIdentifier("speech-search")
                }
                Section {
                    row(.system, title: AppText.localized("システムの音声"), id: "system")
                    row(.off, title: AppText.localized("自動読み上げをしない"), id: "off")
                    Button(AppText.localized("読み上げ言語をリセット"), role: .destructive) {
                        confirmingResetAll = true
                    }.accessibilityIdentifier("speech-reset-all")
                    if let statusMessage {
                        Text(statusMessage).font(.footnote).foregroundStyle(.secondary)
                            .accessibilityIdentifier("speech-status-message")
                    }
                } footer: {
                    Text(request.context.scope.side == .question
                         ? AppText.localized("このデッキの表面の音声を設定します。カードが指定した言語を優先します。")
                         : AppText.localized("このデッキの裏面の音声を設定します。カードが指定した言語を優先します。"))
                }
                Section(AppText.localized("利用できる音声")) {
                    ForEach(voices, id: \.id) { voice in
                        row(ReviewSpeechChoice(mode: .voice, voiceID: voice.id), title: voice.name + " · " + voice.language, id: voice.id, copyVoice: voice)
                            .listRowInsets(EdgeInsets(top: 5, leading: 20, bottom: 5, trailing: 8))
                    }
                }
            }
            .accessibilityIdentifier("speech-voices-list")
            .studyThemeSurface().navigationTitle(AppText.localized("読み上げ音声"))
            .safeAreaInset(edge: .bottom) {
                    TimelineView(.periodic(from: .now, by: 0.2)) { _ in
                        VStack {
                            Button(model.audio.isPlaying ? AppText.localized("試聴を停止") : AppText.localized("試聴"), systemImage: model.audio.isPlaying ? "stop.circle" : "play.circle") {
                                do {
                                    if model.audio.isPlaying { model.audio.stop() }
                                    else { try model.previewSpeechChoice(request, choice: choice) }
                                } catch { self.error = error.localizedDescription }
                            }.disabled(choice.mode == .off).accessibilityIdentifier("speech-preview")
                                .accessibilityValue(model.audio.isPlaying ? AppText.localized("再生中") : AppText.localized("停止中"))
                            #if DEBUG
                            if UITestIsolation.namespace() != nil, ProcessInfo.processInfo.arguments.contains("--uitest-speech-choice") {
                                Text("Native speech completions")
                                    .accessibilityIdentifier("native-speech-completions")
                                    .accessibilityValue(String(NativeAudioDiagnostics.successfulSpeechCompletions))
                                Text("Last completed native voice")
                                    .accessibilityIdentifier("native-speech-completed-voice")
                                    .accessibilityValue(NativeAudioDiagnostics.lastCompletedSpeechVoiceID)
                            }
                            #endif
                        }
                    }.padding().frame(maxWidth: .infinity).background(.bar)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(AppText.localized("キャンセル")) { model.speechRequest = nil }.accessibilityIdentifier("speech-cancel") }
                ToolbarItem(placement: .confirmationAction) { Button(AppText.localized("適用")) {
                    do { try model.applySpeechChoice(request, choice: choice) } catch { self.error = error.localizedDescription }
                }.accessibilityIdentifier("speech-apply") }
            }
            .alert(AppText.localized("音声を設定できませんでした"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button(AppText.localized("閉じる"), role: .cancel) { error = nil }
            } message: { Text(error ?? "") }
            .confirmationDialog(AppText.localized("すべてのデッキの読み上げ言語をリセットしますか？"), isPresented: $confirmingResetAll, titleVisibility: .visible) {
                Button(AppText.localized("すべてリセット"), role: .destructive) {
                    ReviewSpeechPreferences.resetChoices(profileID: request.profileID)
                    choice = .system
                    showStatus(AppText.localized("すべてのデッキの読み上げ言語をリセットしました。"))
                }.accessibilityIdentifier("speech-reset-all-confirm")
                Button(AppText.localized("キャンセル"), role: .cancel) {}
            } message: {
                Text(AppText.localized("この操作は現在のカードだけでなく、すべてのデッキと表面・裏面の音声設定を消去します。キャンセルで元に戻すことはできません。"))
            }
            .onDisappear { statusTask?.cancel() }
        }
    }
}

#!/usr/bin/env bash
set -euo pipefail
ankipad_swiftc=${1:-swiftc}
mkdir -p build/local-swift
# Foundation on Linux has no String.LocalizationValue, so only the lookup is replaced there.
app_text=ios/AnkiPad/AppText.swift
if [[ $(uname) != Darwin ]]; then
  app_text=build/local-swift/AppText.swift
  printf 'enum AppText { static func localized(_ value: String) -> String { value } }\n' > "$app_text"
fi
"$ankipad_swiftc" -swift-version 5 -parse-as-library ios/AnkiPad/BrowserForgetOptions.swift tests/browser_forget_options_smoke.swift -o build/local-swift/browser-forget-options-smoke
build/local-swift/browser-forget-options-smoke
"$ankipad_swiftc" -swift-version 5 -parse-as-library ios/AnkiPad/BrowserSearchRequest.swift ios/AnkiPad/BrowserSearchHistory.swift tests/browser_search_history_smoke.swift -o build/local-swift/browser-search-history-smoke
build/local-swift/browser-search-history-smoke
"$ankipad_swiftc" -swift-version 5 -parse-as-library ios/AnkiPad/BrowserSearchRequest.swift ios/AnkiPad/BrowserSearchPosition.swift tests/browser_search_position_smoke.swift -o build/local-swift/browser-search-position-smoke
build/local-swift/browser-search-position-smoke
"$ankipad_swiftc" -swift-version 5 -parse-as-library ios/AnkiPad/CardScriptSpeechLanguage.swift tests/card_script_language_smoke.swift -o build/local-swift/card-script-language-smoke
"$ankipad_swiftc" -swift-version 5 -parse-as-library ios/AnkiPad/CardRecognitionSession.swift tests/card_recognition_session_smoke.swift -o build/local-swift/card-recognition-session-smoke
build/local-swift/card-recognition-session-smoke
build/local-swift/card-script-language-smoke
python3 scripts/check-swift-syntax.py --swiftc "$ankipad_swiftc"
"$ankipad_swiftc" -swift-version 5 -parse-as-library "$app_text" ios/AnkiPad/SyncDecision.swift tests/sync_decision_smoke.swift -o build/local-swift/sync-decision-smoke
"$ankipad_swiftc" -swift-version 5 -parse-as-library ios/AnkiPad/SyncActivityStore.swift tests/sync_activity_smoke.swift -o build/local-swift/sync-activity-smoke
build/local-swift/sync-activity-smoke
build/local-swift/sync-decision-smoke
"$ankipad_swiftc" -swift-version 5 -parse-as-library "$app_text" ios/AnkiPad/ProfileRegistry.swift tests/profile_registry_smoke.swift -o build/local-swift/profile-registry-smoke
build/local-swift/profile-registry-smoke
"$ankipad_swiftc" -swift-version 5 -parse-as-library ios/AnkiPad/FieldImageReferences.swift tests/field_image_references_smoke.swift -o build/local-swift/field-image-references-smoke
build/local-swift/field-image-references-smoke
"$ankipad_swiftc" -swift-version 5 -parse-as-library "$app_text" ios/AnkiPad/ReviewGestureConfiguration.swift ios/AnkiPad/ReviewKeyboardConfiguration.swift ios/AnkiPad/ReviewGamepadConfiguration.swift ios/AnkiPad/ReviewTouchConfiguration.swift ios/AnkiPad/ReviewToolbarConfiguration.swift tests/gesture_configuration_smoke.swift -o build/local-swift/gesture-configuration-smoke
build/local-swift/gesture-configuration-smoke
"$ankipad_swiftc" -swift-version 5 -parse-as-library "$app_text" ios/AnkiPad/ReviewReminderConfiguration.swift tests/reminder_configuration_smoke.swift -o build/local-swift/reminder-configuration-smoke
build/local-swift/reminder-configuration-smoke

"$ankipad_swiftc" -swift-version 5 -parse-as-library ios/AnkiPad/AutomaticSyncPolicy.swift tests/automatic_sync_policy_smoke.swift -o build/local-swift/automatic-sync-policy-smoke
build/local-swift/automatic-sync-policy-smoke

"$ankipad_swiftc" -swift-version 5 -parse-as-library ios/AnkiPad/BackupExport.swift tests/backup_export_smoke.swift -o build/local-swift/backup-export-smoke
build/local-swift/backup-export-smoke

"$ankipad_swiftc" -DDEBUG -swift-version 5 -parse-as-library ios/AnkiPad/UITestIsolation.swift tests/ui_test_isolation_smoke.swift -o build/local-swift/ui-test-isolation-smoke
build/local-swift/ui-test-isolation-smoke

"$ankipad_swiftc" -swift-version 5 -parse-as-library ios/AnkiPad/WhiteboardPreferences.swift tests/whiteboard_preferences_smoke.swift -o build/local-swift/whiteboard-preferences-smoke
build/local-swift/whiteboard-preferences-smoke

"$ankipad_swiftc" -swift-version 5 -parse-as-library ios/AnkiPad/FieldFormatting.swift tests/field_formatting_smoke.swift -o build/local-swift/field-formatting-smoke
build/local-swift/field-formatting-smoke

if [ -n "${ANKIPAD_ENGINE:-}" ]; then
  python3 tests/occlusion_fields_engine_smoke.py "$ANKIPAD_ENGINE" build/occlusion-fields.json
  "$ankipad_swiftc" -swift-version 5 -parse-as-library ios/AnkiPad/ShortcutNoteEngine.swift ios/AnkiPad/DeckSelectionEngine.swift tests/shortcut_note_driver.swift -o build/local-swift/shortcut-note-driver
  python3 tests/shortcut_note_engine_smoke.py "$ANKIPAD_ENGINE" build/local-swift/shortcut-note-driver
  "$ankipad_swiftc" -swift-version 5 -parse-as-library ios/AnkiPad/OcclusionFields.swift tests/occlusion_fields_smoke.swift -o build/local-swift/occlusion-fields-smoke
  build/local-swift/occlusion-fields-smoke build/occlusion-fields.json
  if [[ $(uname) != Darwin ]]; then
    # The app's own engine code, with stand-ins only for what needs an Apple system.
    printf 'enum AppText { static func localized(_ value: String) -> String { value }; static var backendLanguages: [String] { ["en"] } }\n' > build/local-swift/EngineAppText.swift
    "$ankipad_swiftc" -swift-version 5 -parse-as-library -import-objc-header ios/AnkiPad/Bridge.h build/local-swift/EngineAppText.swift tests/apple-stubs/Linux.swift \
      ios/AnkiPad/{Engine,MaintenanceEngine,BackupExport,ExportConfiguration,BrokenCollection,AutomaticSyncPolicy,ReviewOptions,SyncDecision,TemplateMediaRendering,TemplateNodeText,TypedAnswer,FieldFormatting,DeckTree}.swift \
      tests/collection_recovery_engine_smoke.swift "$ANKIPAD_ENGINE" -Xlinker -rpath -Xlinker "$(cd "$(dirname "$ANKIPAD_ENGINE")" && pwd)" -o build/local-swift/collection-recovery-smoke
    build/local-swift/collection-recovery-smoke
  fi
fi

"$ankipad_swiftc" -swift-version 5 -parse-as-library ios/AnkiPad/NoteTypeDraft.swift tests/note_type_draft_smoke.swift -o build/local-swift/note-type-draft-smoke
build/local-swift/note-type-draft-smoke

"$ankipad_swiftc" -swift-version 5 -parse-as-library ios/AnkiPad/ExportConfiguration.swift tests/export_configuration_smoke.swift -o build/local-swift/export-configuration-smoke
build/local-swift/export-configuration-smoke

"$ankipad_swiftc" -swift-version 5 -parse-as-library ios/AnkiPad/SharedDeckPolicy.swift tests/shared_deck_policy_smoke.swift -o build/local-swift/shared-deck-policy-smoke
build/local-swift/shared-deck-policy-smoke

"$ankipad_swiftc" -swift-version 5 -parse-as-library ios/AnkiPad/DueDateInput.swift tests/due_date_input_smoke.swift -o build/local-swift/due-date-input-smoke
build/local-swift/due-date-input-smoke

"$ankipad_swiftc" -swift-version 5 -parse-as-library ios/AnkiPad/DeckTree.swift tests/deck_tree_smoke.swift -o build/local-swift/deck-tree-smoke
build/local-swift/deck-tree-smoke

"$ankipad_swiftc" -swift-version 5 -parse-as-library ios/AnkiPad/TagSelectionState.swift tests/tag_selection_smoke.swift -o build/local-swift/tag-selection-smoke
build/local-swift/tag-selection-smoke

"$ankipad_swiftc" -swift-version 5 -parse-as-library ios/AnkiPad/BackupReminder.swift tests/backup_reminder_smoke.swift -o build/local-swift/backup-reminder-smoke
build/local-swift/backup-reminder-smoke

"$ankipad_swiftc" -swift-version 5 -parse-as-library ios/AnkiPad/PaneShare.swift tests/pane_share_smoke.swift -o build/local-swift/pane-share-smoke
build/local-swift/pane-share-smoke

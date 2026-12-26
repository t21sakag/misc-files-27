"""Exercise exact native selections through the real independent-batch planner."""
import json
from pathlib import Path
import re
import subprocess
import sys
import tempfile

root = Path(__file__).resolve().parents[1]
workflow = (root / '.github/workflows/ipa.yml').read_text()
mode_choices = re.search(r'^      mode:\n.*?^        options: \[([^\n]+)\]$', workflow, re.M | re.S)[1]
assert {value.strip() for value in mode_choices.split(',')} == {'configuration', 'compile', 'ui', 'ipa', 'full'}
expected = {
    'native-share-browser-scan-repair': {
        'BrowserSearchFiltersFlowTests/testNormalBrowserReopenStartsFreshAndKeepsRecentSearchAvailable',
        'ShareExtensionFlowTests/testSafariSharePersistsUntilExplicitNoteSaveAndDoesNotReopenAfterCancel',
    },
    'native-swipe-preflight-repair': {
        'ReviewerFlowTests/testSwipeCanRevealAndAnswerThenUndo',
        'ReminderFlowTests/testReminderNativeSchedulePersistsReplacesAndCancels',
    },
    'native-timebox-forget-repair': {
        'TimeboxFlowTests/testTimeboxReportsRealElapsedMinuteAndCanContinueOrFinish',
        'BrowserForgetFlowTests/testNoteResetExpandsOnlySelectedNoteAndUndoRestoresBothCards',
    },
    'native-preflight-photo-audio-repair': {
        'NotificationAuthorizationFlowTests/testActualNotificationAuthorizationAndScheduleReplacement',
        'ShareExtensionFlowTests/testPhotoShareSurvivesConfirmationCancelAndRelaunchBeforeSavingMedia',
        'AudioFlowTests/testReviewRecordingReferenceComparisonAndTemporaryCleanup',
        'AnswerLayoutFlowTests/testAnswerLayoutPersistsWithTopLargeButtonsAndHiddenMode',
    },
    'native-alerts-keyboard-repair': {
        'BrowserFilterInputFlowTests/testNativeDeckSwitchAfterLeavingEditMode',
        'AdaptiveReviewFlowTests/testAdaptiveLongContentKeepsReadableMinimumAndNativeButtons',
        'AutomaticSyncTests/testAutomaticSyncPushesChangesInBackground',
    },
    'native-switch-launch-repair': {
        'ConditionalReminderFlowTests/testConditionalDueThresholdCreatesDatedRequestsAndPreservesLegacyRepeatingMode',
        'MotionFlowTests/testMotionSettingPersistsCancelsAndControlsNativePresentation',
        'AutomaticSyncTests/testAutomaticSyncCanBeDisabledPersistently',
        'MediaFlowTests/testPhotoEditsAndDrawingPersistWhenReeditingNote',
    },
    'native-full-regression-repair': {
        'BrowserForgetFlowTests/testNoteResetExpandsOnlySelectedNoteAndUndoRestoresBothCards',
        'ShareExtensionFlowTests/testSafariSharePersistsUntilExplicitNoteSaveAndDoesNotReopenAfterCancel',
        'AutomaticSyncTests/testAutomaticSyncDefersUntilRevealedReviewIsClosed',
        'MotionFlowTests/testMotionSettingPersistsCancelsAndControlsNativePresentation',
        'ConditionalReminderFlowTests/testConditionalDueThresholdCreatesDatedRequestsAndPreservesLegacyRepeatingMode',
    },
    'native-preflight-account-repair': {
        'NotificationAuthorizationFlowTests/testActualNotificationAuthorizationAndScheduleReplacement',
        'ReminderFlowTests/testReminderNativeSchedulePersistsReplacesAndCancels',
        'AutomaticSyncTests/testAutomaticSyncCanBeDisabledPersistently',
        'AutomaticSyncTests/testAutomaticSyncDefersUntilRevealedReviewIsClosed',
    },
    'native-search-completion-m4-followup': {
        'BrowserSearchHistoryFlowTests/testCommittedSearchHistoryReuseCancelAndRelaunch',
        'ThemeFlowTests/testDayAndNightThemeChoicesPersistAndStyleNativeAndCardSurfaces',
        'MediaFlowTests/testImageOcclusionMaskCopyPersistsAndDiscardPreservesSavedMasks',
        'ReviewHeaderFlowTests/testReviewTitleAndEstimatePersistAndCanBeHidden',
    },
    'native-search-completion-m4-repair': {
        'BrowserSearchIdentityFlowTests/testStructuredHistoryResolvesRenamedDeckIDAfterRelaunch',
        'BrowserSearchHistoryFlowTests/testCommittedSearchHistoryReuseCancelAndRelaunch',
        'StudyFlowTests/testFullSyncWithLocalDataRequiresTypedUploadConfirmation',
        'AdaptiveReviewFlowTests/testAuthoredTextAndReplayControlsBalanceAfterReveal',
        'TypographyFlowTests/testCardTextGrowsWithoutChangingImageWidth',
        'TemplateReadingFlowTests/testNestedTemplateHierarchyAndModeControlsSurviveRevealAndRotation',
        'AnswerLayoutFlowTests/testAnswerLayoutPersistsWithTopLargeButtonsAndHiddenMode',
        'CardExternalLaunchFlowTests/testCardAppLinkIsDeniedByDefaultAndOpensAfterSavedPermission',
        'IncomingFlowTests/testNewNoteTypeSwitchRetainsExtraFieldAndBlocksPrematureSave',
        'MediaFlowTests/testImageOcclusionMaskCopyPersistsAndDiscardPreservesSavedMasks',
        'ThemeFlowTests/testDayAndNightThemeChoicesPersistAndStyleNativeAndCardSurfaces',
    },
    'native-search-completion-deck-selection': {'DeckSelectionFlowTests/testSearchCreateChildCancelAndPersistNoteDestination', 'BrowserSearchIdentityFlowTests/testMissingHistoryDeckShowsErrorWithoutBroadeningCurrentSearch'},
    'native-deck-selection': {'DeckSelectionFlowTests/testSearchCreateChildCancelAndPersistNoteDestination'},
    'native-widget': {'WidgetGalleryFlowTests/testHomeGalleryAddsSummaryWithActualSharedCountsAndOpensApp'},
    'native-notification': {'NotificationAuthorizationFlowTests/testActualNotificationAuthorizationAndScheduleReplacement'},
}
expected['native-consumers'] = expected['native-widget'] | expected['native-notification']
expected['native-sync'] = {'StudyFlowTests/testFullSyncWithLocalDataRequiresTypedUploadConfirmation'}
expected['native-failures'] = expected['native-notification'] | expected['native-sync']
expected['native-widgets'] = {'WidgetGalleryFlowTests/testSummaryConfigurationSelectsFixedProfileAndKeepsLiveCount', 'WidgetGalleryFlowTests/testDeckListWidgetSelectsDeckAndOpensItsReview', 'WidgetGalleryFlowTests/testAddNoteWidgetOpensEmptyDraftAndCancelKeepsDueCount', 'WidgetGalleryFlowTests/testAnalysisWidgetShowsStoredDeckCountsAndOpensReview', 'WidgetGalleryFlowTests/testFixedSummarySurvivesActiveProfileSwitchAndOpensItsOwnProfile'}

expected['native-fields'] = {'BrowserFieldSearchFlowTests/testNamedFieldTextSearchCancelExactAndLiteralStar', 'BrowserFieldSearchFlowTests/testNamedFieldEmptyNonemptyExistsAndCurrentQueryIntersection'}

expected['native-history'] = {'BrowserSearchHistoryFlowTests/testCommittedSearchHistoryReuseCancelAndRelaunch'}
expected['native-search-completion-selection'] = {'BrowserSearchFiltersFlowTests/testSavedSearchSelectionReplacesGraphicalFiltersAndCommitsPendingRemoval', 'BrowserSearchFiltersFlowTests/testSavedSearchManagementDeletesOnlySelectedCaseSensitiveNameAfterRelaunch', 'BrowserSearchFiltersFlowTests/testSavedSearchAndFilteredDeckUseCompleteResolvedRequest'}
expected['native-search-completion-literal'] = {'BrowserSearchFiltersFlowTests/testSavedSearchManagementDeletesOnlySelectedCaseSensitiveNameAfterRelaunch', 'BrowserSearchFiltersFlowTests/testSavedSearchAndFilteredDeckUseCompleteResolvedRequest', 'BrowserSearchHistoryFlowTests/testSavingRecentSearchWithoutSelectingPreservesCurrentQueryAndPersists'}
expected['native-search-completion-final'] = {'BrowserFilterInputFlowTests/testLaterNativeDeckSwitchAfterLeavingEditMode', 'BrowserSearchIdentityFlowTests/testStructuredHistoryResolvesRenamedDeckIDAfterRelaunch'}
expected['native-search-completion-context'] = {'BrowserFilterInputFlowTests/testNativeDeckSwitchAfterLeavingEditMode', 'BrowserFilterInputFlowTests/testLaterNativeDeckSwitchAfterLeavingEditMode', 'BrowserSearchHistoryFlowTests/testSavingRecentSearchWithoutSelectingPreservesCurrentQueryAndPersists', 'BrowserFilterInputFlowTests/testLaterNativeDeckSwitchAfterReplacingText'}
expected['native-filter-context'] = {'BrowserFilterInputFlowTests/testLaterNativeDeckSwitchAfterReplacingText', 'BrowserFilterInputFlowTests/testLaterNativeDeckSwitchAfterLeavingEditMode', 'BrowserFilterInputFlowTests/testNativeDeckSwitchAfterLeavingEditMode'}
expected['native-filter-input'] = {'BrowserFilterInputFlowTests/testNativeDeckSwitchAfterTypingText', 'BrowserFilterInputFlowTests/testNativeDeckSwitchWithoutTextEditing', 'BrowserFilterInputFlowTests/testNativeDeckSwitchAfterReplacingText'}
expected['native-search-completion'] = {
    'BrowserSearchHistoryFlowTests/testDeletingOneRecentSearchPreservesQueryCardsAndOtherEntryAfterRelaunch',
    'BrowserSearchIdentityFlowTests/testStructuredHistoryResolvesRenamedDeckIDAfterRelaunch',
    'BrowserSearchIdentityFlowTests/testMissingHistoryDeckShowsErrorWithoutBroadeningCurrentSearch',
    'BrowserSearchFiltersFlowTests/testSavedSearchAndFilteredDeckUseCompleteResolvedRequest',
    'BrowserSearchFiltersFlowTests/testSavedSearchDuplicateNamePreservesOriginalQueryAfterRelaunch',
}
expected['native-search-completion-repair'] = {'BrowserSearchFiltersFlowTests/testSavedSearchAndFilteredDeckUseCompleteResolvedRequest', 'BrowserSearchIdentityFlowTests/testStructuredHistoryResolvesRenamedDeckIDAfterRelaunch'}
expected['native-search-identities'] = {
    'BrowserSearchIdentityFlowTests/testStructuredHistoryResolvesRenamedDeckIDAfterRelaunch',
    'BrowserSearchIdentityFlowTests/testMissingHistoryDeckShowsErrorWithoutBroadeningCurrentSearch',
}
expected['native-history-editing'] = {'BrowserSearchHistoryFlowTests/testDeletingOneRecentSearchPreservesQueryCardsAndOtherEntryAfterRelaunch', 'BrowserSearchHistoryFlowTests/testClearingRecentSearchesCanCancelAndPersistsWithoutChangingCards'}

expected['native-searches'] = expected['native-history'] | expected['native-fields'] | {
    'BrowserToolsFlowTests/testFlagNameCancelEmptySaveAndRelaunchKeepNumericSearch',
    'BrowserToolsFlowTests/testBrowserSearchOptionsCancelSaveAndDefaultRespectExplicitSearch',
}
expected['native-search-state'] = expected['native-history'] | {
    'BrowserSearchFiltersFlowTests/testStructuredFilterORCancelFieldIntersectionAndClear',
    'BrowserSearchFiltersFlowTests/testStructuredFiltersSurviveRawTypingAndFilterOnlyFieldAND',
    'BrowserSearchFiltersFlowTests/testQuickFilterPreservesOtherCategoryAndTypedHistoryAfterRelaunch',
    'BrowserSearchFiltersFlowTests/testSavedSearchAndFilteredDeckUseCompleteResolvedRequest',
}

expected['native-browser-opening'] = {
    'BrowserSearchFiltersFlowTests/testNormalBrowserReopenStartsFreshAndKeepsRecentSearchAvailable',
    'BrowserToolsFlowTests/testBrowserSearchOptionsCancelSaveAndDefaultRespectExplicitSearch',
}
expected['native-search-repair'] = {
    'BrowserSearchFiltersFlowTests/testStructuredFilterORCancelFieldIntersectionAndClear',
    'BrowserSearchFiltersFlowTests/testQuickFilterPreservesOtherCategoryAndTypedHistoryAfterRelaunch',
    'BrowserSearchFiltersFlowTests/testNormalBrowserReopenStartsFreshAndKeepsRecentSearchAvailable',
}
expected['native-template-reading'] = {'TemplateReadingFlowTests/testNestedTemplateHierarchyAndModeControlsSurviveRevealAndRotation', 'AdaptiveReviewFlowTests/testPlainAnswerRevealKeepsQuestionDocumentPositionAndFont', 'AdaptiveReviewFlowTests/testAuthoredTextAndReplayControlsBalanceAfterReveal', 'AdaptiveReviewFlowTests/testAdaptiveReviewRefitsMediaAndKeepsInputAcrossRotation', 'TypingFocusFlowTests/testTypedAnswerAutoFocusCanBeDisabledAndManualInputStillWorks'}
expected['native-browser-reset'] = {'BrowserForgetFlowTests/testCardResetCancelOptionsPersistAndUndoLeavesSiblingReviewed', 'BrowserForgetFlowTests/testNoteResetExpandsOnlySelectedNoteAndUndoRestoresBothCards'}
expected['native-review-reveal'] = {
    'AdaptiveReviewFlowTests/testPlainAnswerRevealKeepsQuestionDocumentPositionAndFont',
    'AdaptiveReviewFlowTests/testVocabularyExamplesRemainSecondaryWithMalformedImportedHTML',
    'AdaptiveReviewFlowTests/testAuthoredTextAndReplayControlsBalanceAfterReveal',
    'TypingFocusFlowTests/testTypedAnswerAutoFocusCanBeDisabledAndManualInputStillWorks',
    'AdaptiveReviewFlowTests/testAdaptiveReviewRefitsMediaAndKeepsInputAcrossRotation',
}
expected['native-review-examples'] = {
    'AdaptiveReviewFlowTests/testVocabularyExamplesRemainSecondaryWithMalformedImportedHTML',
    'AdaptiveReviewFlowTests/testAuthoredTextAndReplayControlsBalanceAfterReveal',
    'AdaptiveReviewFlowTests/testAdaptiveReviewRefitsMediaAndKeepsInputAcrossRotation',
    'AdaptiveReviewFlowTests/testAdaptiveLongContentKeepsReadableMinimumAndNativeButtons',
    'TypingFocusFlowTests/testTypedAnswerAutoFocusCanBeDisabledAndManualInputStillWorks',
}
expected['native-review-balance'] = {
    'AdaptiveReviewFlowTests/testAuthoredTextAndReplayControlsBalanceAfterReveal',
    'AutomaticSyncTests/testAutomaticSyncDefersUntilRevealedReviewIsClosed',
    'AdaptiveReviewFlowTests/testAdaptiveReviewRefitsMediaAndKeepsInputAcrossRotation',
    'TypingFocusFlowTests/testTypedAnswerAutoFocusCanBeDisabledAndManualInputStillWorks',
    'AdaptiveReviewFlowTests/testAdaptiveLongContentKeepsReadableMinimumAndNativeButtons',
}
expected['native-adaptive-review'] = {
    'AdaptiveReviewFlowTests/testAdaptiveReviewRefitsMediaAndKeepsInputAcrossRotation',
    'AdaptiveReviewFlowTests/testAdaptiveLongContentKeepsReadableMinimumAndNativeButtons',
    'TypographyFlowTests/testCardTextGrowsWithoutChangingImageWidth',
    'CardAppearanceFlowTests/testImageOnlyZoomAndVerticalCenterSurviveRelaunch',
    'TypingFocusFlowTests/testTypedAnswerAutoFocusCanBeDisabledAndManualInputStillWorks',
}
expected['native-typography'] = {
    'TypographyFlowTests/testReadableNativeBrowserAndEditorInBothOrientations',
    'TypographyFlowTests/testCardTextGrowsWithoutChangingImageWidth',
    'TypographyFlowTests/testVisualEditorLargerTextPreservesOriginalHTML',
    'BrowserAppearanceFlowTests/testBrowserFontAndSoundNamesPersistAfterRelaunch',
    'CardAppearanceFlowTests/testImageOnlyZoomAndVerticalCenterSurviveRelaunch',
    'TypingFocusFlowTests/testTypedAnswerAutoFocusCanBeDisabledAndManualInputStillWorks',
}
expected['native-remaining-recheck'] = {
    'WhiteboardFlowTests/testSeveralFingersScrollTheCardAndRunWhiteboardActions',
    'WhiteboardFlowTests/testOneDragOfTheEraserIsUndoneAndRedoneAtOnce',
    'StudyEntryFlowTests/testBrowserOpensAtTheStudiedCardAndUndoWaitsForAnAnswer',
    'StudyEntryFlowTests/testOcclusionStartsFromTheNoteEditorAndTemplatesShowTheOpenedNote',
    'StudyEntryFlowTests/testEachProfileKeepsItsOwnSettings',
    'ReviewerFlowTests/testWhiteboardUndoesStrokesAndKeepsPerDeckVisibility',
    'BrowserSplitEditorFlowTests/testUnsavedSplitEditorChangeAsksBeforeOpeningAnotherNote',
}
expected['native-remaining-gaps'] = {
    'WhiteboardFlowTests/testSeveralFingersScrollTheCardAndRunWhiteboardActions',
    'WhiteboardFlowTests/testOneDragOfTheEraserIsUndoneAndRedoneAtOnce',
    'StudyEntryFlowTests/testBrowserOpensAtTheStudiedCardAndUndoWaitsForAnAnswer',
    'StudyEntryFlowTests/testStatisticsShowTheChosenDeck',
    'StudyEntryFlowTests/testCheckKeyAsksBeforeCheckingTheDatabase',
    'StudyEntryFlowTests/testOcclusionStartsFromTheNoteEditorAndTemplatesShowTheOpenedNote',
    'StudyEntryFlowTests/testEachProfileKeepsItsOwnSettings',
    'ReviewerFlowTests/testWhiteboardUndoesStrokesAndKeepsPerDeckVisibility',
    'CardGestureFlowTests/testDoubleTapAndTwoFingerTapRunTheirActions',
    'ParityDetailFlowTests/testStudyActionMovesFromMenuToTopBar',
    'KeyboardShortcutFlowTests/testDeckListAndBrowserKeys',
    'ReviewerFlowTests/testImportedDeckCanBeReviewedAndUndone',
    'ControlFlowTests/testCustomToolbarAndTouchAssignmentPersistAndPerformNativeActions',
}
expected['native-card-notices'] = {
    'CollectionRecoveryFlowTests/testBackupIsSuggestedOnceAndLeadsToTheExport',
    'ControlFlowTests/testCustomToolbarAndTouchAssignmentPersistAndPerformNativeActions',
    'CardAPIFlowTests/testAnkiDroidCardJavaScriptReadsNativeMetadata',
    'ReviewerFlowTests/testAutoAdvancePausesWhileEditing',
    'ReviewerFlowTests/testWhiteboardUndoesStrokesAndKeepsPerDeckVisibility',
}
expected['native-notices-and-voice'] = {
    'AudioFlowTests/testReviewRecordingReferenceComparisonAndTemporaryCleanup',
    'CollectionRecoveryFlowTests/testBackupIsSuggestedOnceAndLeadsToTheExport',
    'LibraryFlowTests/testZZSharedDeckCanBeDownloadedAndImported',
    'ParityDetailFlowTests/testDiagonalTouchAreaRevealsAnswer',
    'ReviewerFlowTests/testReviewVoicePanelClosesWithoutChangingCard',
    'SpeechFlowTests/testAutomaticSpeechChoiceAndNestedReferencePickerCanCancelAndResume',
    'ControlFlowTests/testCustomToolbarAndTouchAssignmentPersistAndPerformNativeActions',
}
expected['native-full-remainder'] = {
    'AudioFlowTests/testReviewRecordingReferenceComparisonAndTemporaryCleanup',
    'BrowserSplitEditorFlowTests/testUnsavedSplitEditorChangeAsksBeforeOpeningAnotherNote',
    'CollectionRecoveryFlowTests/testBackupIsSuggestedOnceAndLeadsToTheExport',
    'ConditionalRefreshFlowTests/testScopedReminderRecomputesAfterActualReview',
    'ConditionalReminderFlowTests/testConditionalDueThresholdCreatesDatedRequestsAndPreservesLegacyRepeatingMode',
    'DeckBackgroundStorageTests/testRejectedReplacementKeepsSavedBackgroundAndProfilesStayIndependent',
    'ImageRenderingTests/testImageEditsPreserveExpectedPhysicalPixels',
    'IncomingFileFlowTests/testIncomingImagePreparationBoundsPreviewAndPreservesAnimation',
    'IncomingFileFlowTests/testReceivedCollectionReplacementCanBeCancelledBeforeMutation',
    'IncomingFlowTests/testTextURLHTMLAndTagsSurviveExplicitSaveAndRelaunch',
    'LibraryFlowTests/testDeckOptionsUseBundledInterface',
    'LibraryFlowTests/testZZSharedDeckCanBeDownloadedAndImported',
    'MediaFlowTests/testImageOcclusionMaskCopyPersistsAndDiscardPreservesSavedMasks',
    'MediaFlowTests/testPhotoEditsAndDrawingPersistWhenReeditingNote',
    'NoteRecordingFlowTests/testRecordedNoteInsertionSurvivesSheetCleanupAndRelaunchWithPlayableMedia',
    'NotificationAuthorizationFlowTests/testActualNotificationAuthorizationAndScheduleReplacement',
    'ParityDetailFlowTests/testDeckCardListUsesDeckFilterWithDueState',
    'ParityDetailFlowTests/testDiagonalTouchAreaRevealsAnswer',
    'ReminderListFlowTests/testDeletingSecondReminderKeepsFirstScheduled',
    'ReviewHeaderFlowTests/testReviewTitleAndEstimatePersistAndCanBeHidden',
    'ReviewerFlowTests/testCustomSchedulingChangesAnswerInterval',
    'ReviewerFlowTests/testFullscreenCanBeRestoredWithTripleTap',
    'ReviewerFlowTests/testWhiteboardUndoesStrokesAndKeepsPerDeckVisibility',
    'ShareExtensionFlowTests/testPhotoShareSurvivesConfirmationCancelAndRelaunchBeforeSavingMedia',
    'SidePreviewFlowTests/testDividerChangesTheWidthAndKeepsIt',
    'SidePreviewFlowTests/testNotePreviewOpensBesideTheEditorAndFollowsTyping',
    'SidePreviewFlowTests/testTemplatePreviewBesideTheEditorFollowsChanges',
    'SpeechFlowTests/testNativeSpeechSynthesisQueueCompletes',
    'StudyFlowTests/testFullSyncWithLocalDataRequiresTypedUploadConfirmation',
    'StudyFlowTests/testZZZProfilesKeepCollectionsAndAccountsSeparate',
    'TemplateAudioFlowTests/testTemplateMicrophoneConsentCancelCaptureStopAndRevoke',
    'ToolbarFocusReproductionTests/testProductionToolbarInMinimalPresentedNavigationCanReturnAfterToggle',
    'TypographyFlowTests/testCardTextGrowsWithoutChangingImageWidth',
    'TypographyFlowTests/testVisualEditorLargerTextPreservesOriginalHTML',
    'WidgetGalleryFlowTests/testAddNoteWidgetOpensEmptyDraftAndCancelKeepsDueCount',
}

def condition(expression, mode, suite):
    values = {'env.CI_MODE': mode, 'env.UI_SUITE': suite, 'inputs.mode': mode, 'inputs.ui_suite': suite}
    expression = re.sub(r'(?:env|inputs)\.[A-Za-z_]+', lambda match: repr(values[match[0]]), expression)
    expression = expression.replace('&&', ' and ').replace('||', ' or ')
    expression = re.sub(r'!(?!=)', ' not ', expression)
    return bool(eval(expression, {'__builtins__': {}}, {'startsWith': lambda value, prefix: value.startswith(prefix)}))


def step_condition(name):
    body = workflow.split('      - name: ' + name + '\n', 1)[1].split('      - ', 1)[0]
    return re.search(r'^        if: (.*)$', body, re.M)[1]


consumer = re.search(r'^  ui-batch:\n.*?^    if: ([^\n]+)$', workflow, re.M | re.S)[1]
assert 'max-parallel: 5' in workflow
assert "group: ipad-${{ github.ref }}-${{ inputs.mode || 'full' }}-${{ inputs.ui_suite || 'all' }}" in workflow
assert 'cancel-in-progress: false' in workflow
with tempfile.TemporaryDirectory() as directory:
    base = Path(directory)
    for suite, cases in expected.items():
        selections = subprocess.check_output([sys.executable, str(root / 'scripts/select-ui-tests.py'), suite, 'ui'], text=True)
        path = base / 'selections.txt'; path.write_text(selections)
        output = base / 'plan.json'
        subprocess.run([sys.executable, str(root / 'scripts/plan-ui-batches.py'), '--selections', str(path), '--output', str(output)],
                       check=True, stdout=subprocess.DEVNULL)
        plan = json.loads(output.read_text())
        assert {case for batch in plan['batches'] for case in batch} == cases
        assert len(plan['batches']) == min(5, len(cases))
        assert all(batch for batch in plan['batches'])
        if len(cases) <= 5:
            assert all(len(batch) == 1 for batch in plan['batches'])
        assert condition(step_condition('Plan independent UI batches'), 'ui', suite)
        assert condition(step_condition('Package compiled test products'), 'ui', suite)
        assert condition(consumer, 'ui', suite)
        assert not condition(step_condition('Execute selected UI cases without rebuilding'), 'ui', suite)
        assert not condition(step_condition('Check simulator and external UI prerequisites'), 'ui', suite)
    for suite in ['all', 'native-consumers', 'widget-gallery']:
        assert condition(step_condition('Plan independent UI batches'), 'full', suite)
        assert condition(consumer, 'full', suite)
    assert condition(step_condition('Execute selected UI cases without rebuilding'), 'ui', 'widget-gallery')
    assert not condition(consumer, 'ui', 'widget-gallery')
    for text in ['', '-only-testing:AnkiPadUITests/UnknownTests/testMissing\n', 'all\n']:
        path.write_text(text)
        rejected = subprocess.run([sys.executable, str(root / 'scripts/plan-ui-batches.py'), '--selections', str(path), '--output', str(output)],
                                  capture_output=True, text=True)
        assert rejected.returncode != 0
print('PASS: exact native scopes use independent consumers, preserve full routing and reject invalid selections')

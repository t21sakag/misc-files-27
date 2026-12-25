"""Which prepared files the selected UI cases need, and how to make them.

Workflow steps named the suites which need a file, so a new suite with old cases started without it (51843919785).
"""
import argparse
from pathlib import Path
import subprocess
import sys

FOLDER = Path('ios/AnkiPadUITests/ReceivedFixtures')
IMAGE = Path('build/occlusion-fixture.png')
FIELD_CLASSES = ('BrowserFieldSearchFlowTests', 'BrowserSearchHistoryFlowTests', 'BrowserSearchFiltersFlowTests', 'BrowserSearchIdentityFlowTests')
PREVIEW_CASES = ('/testNotesPreviewUsesRepresentativesUntilMultipleRowsSelected', '/testBrowserSelectionOrderSurvivesDeselectionAndReselection')

def required(selected):
    """No selection means every case."""
    def any_case(match): return not selected or any(match(line) for line in selected)
    return {
        'photo': any_case(lambda line: line.endswith('/testPhotoShareSurvivesConfirmationCancelAndRelaunchBeforeSavingMedia')),
        'preview': any_case(lambda line: line.endswith(PREVIEW_CASES)),
        'fields': any_case(lambda line: any('/'+name+'/' in line for name in FIELD_CLASSES)),
        'reset': any_case(lambda line: '/BrowserForgetFlowTests/' in line),
    }

def commands(needs, engine):
    """Only for files which no earlier step made."""
    python = sys.executable
    if needs['photo'] and not IMAGE.exists():
        yield [python, 'tests/make_occlusion_image.py', str(IMAGE)]
    if needs['preview'] and not (FOLDER/'preview.apkg').exists():
        yield [python, 'tests/browser_preview_engine_smoke.py', engine, 'build/browser-preview-native.json', str(FOLDER/'preview.apkg')]
    if needs['fields'] and not ((FOLDER/'field-search.apkg').exists() and (FOLDER/'field-search.json').exists()):
        driver = 'build/browser-field-search-driver'
        if not Path(driver).exists():
            yield ['swiftc', '-swift-version', '5', '-parse-as-library', 'ios/AnkiPad/BrowserSearchRequest.swift',
                   'ios/AnkiPad/BrowserFieldSearchRequest.swift', 'tests/browser_field_search_driver.swift', '-o', driver]
        yield [python, 'tests/browser_field_search_engine_smoke.py', engine, driver, str(FOLDER)]
    if needs['reset'] and not ((FOLDER/'browser-forget.apkg').exists() and (FOLDER/'browser-forget.json').exists()):
        yield [python, 'tests/browser_forget_fixture.py', engine, str(FOLDER)]

if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--selections', type=Path, required=True)
    parser.add_argument('--engine', required=True)
    args = parser.parse_args()
    needs = required(args.selections.read_text().splitlines())
    FOLDER.mkdir(parents=True, exist_ok=True); IMAGE.parent.mkdir(parents=True, exist_ok=True)
    for command in commands(needs, args.engine):
        print('Preparing:', ' '.join(command), flush=True)
        subprocess.run(command, check=True)
    print('Prepared UI files:', ', '.join(name for name, needed in needs.items() if needed) or 'none needed')

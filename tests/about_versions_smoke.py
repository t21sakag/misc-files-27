"""The versions shown in About must match the engine the app is built with."""
from pathlib import Path
import re
import tomllib

root = Path(__file__).resolve().parent.parent
source = (root / 'ios/AnkiPad/AppHelpSupportView.swift').read_text()
shown = dict(re.findall(r'let (backendVersion|fsrsVersion) = "([^"]+)"', source))
packages = tomllib.loads((root / 'native/Cargo.lock').read_text())['package']
fsrs = [package['version'] for package in packages if package['name'] == 'fsrs']
assert fsrs == [shown['fsrsVersion']], (fsrs, shown)
engine = root / 'vendor/anki/.version'
if engine.exists():
    assert engine.read_text().strip() == shown['backendVersion'], (engine.read_text(), shown)
print('PASS: About shows the locked FSRS version' + (' and Anki engine version' if engine.exists() else ' (engine source not checked out)'))

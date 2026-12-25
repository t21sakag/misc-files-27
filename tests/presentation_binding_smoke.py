#!/usr/bin/env python3
"""A presentation clears its published value again after closing.

SwiftUI calls the binding a second time once an alert or sheet is gone. Writing
an already empty @Published value there publishes from within a view update.
"""
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
UNGUARDED = re.compile(r'set: \{ if !\$0 \{ model\.(\w+) = (?:nil|\[\]|false) \} \}')


def unguarded(source):
    return [match.group(1) for match in UNGUARDED.finditer(source)]


assert unguarded('set: { if !$0 { model.noteDeletion = nil } }') == ['noteDeletion']
assert not unguarded('set: { if !$0, model.noteDeletion != nil { model.noteDeletion = nil } }')
found = {path.name: names for path in sorted((ROOT / 'ios/AnkiPad').glob('*.swift')) if (names := unguarded(path.read_text(encoding='utf-8')))}
assert not found, found
print('PASS: presentation bindings leave an already cleared model value alone')

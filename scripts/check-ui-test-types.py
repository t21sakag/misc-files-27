#!/usr/bin/env python3
"""Type-check the UI tests without Xcode, using small stand-ins for XCTest.

The compiler reports some mistakes (such as a missing `self.`) only when no
other file has an error, so files that need real image types are left out and
listed. Passing here does not replace the build on a Mac.
"""
import argparse, re, subprocess, sys, tempfile
from pathlib import Path

parser = argparse.ArgumentParser()
parser.add_argument('--swiftc', required=True)
swiftc = parser.parse_args().swiftc
root = Path(__file__).resolve().parents[1]
sources = sorted((root / 'ios/AnkiPadUITests').glob('*.swift'))
left_out = {path.name for path in sources if re.search(r'\b(CGContext|UIImage|UIGraphicsImageRenderer|DeckBackgroundStore)\b', path.read_text(encoding='utf-8'))}
tests = [path for path in sources if path.name not in left_out]
with tempfile.TemporaryDirectory() as directory:
    modules = Path(directory)
    (modules / 'empty.swift').write_text('@_exported import Foundation\n')
    for name in ['CoreGraphics', 'ImageIO', 'AVFoundation', 'PencilKit', 'UIKit', 'UniformTypeIdentifiers', 'UserNotifications', 'XCTest']:
        stub = root / 'tests/apple-stubs' / (name + '.swift')
        subprocess.run([swiftc, '-swift-version', '5', '-emit-module', '-parse-as-library', '-module-name', name, '-I', directory,
                        '-o', str(modules / (name + '.swiftmodule')), str(stub if stub.exists() else modules / 'empty.swift')], check=True)
    done = subprocess.run([swiftc, '-typecheck', '-swift-version', '5', '-I', directory, str(root / 'tests/apple-stubs/AppTypes.swift'), *map(str, tests)], capture_output=True, text=True)
errors = sorted({line for line in done.stderr.splitlines() if ' error: ' in line and line.startswith('/')})
print(*(line.replace(str(root) + '/', '') for line in errors), sep='\n', end='\n' if errors else '')
if done.returncode:
    if not errors: print(done.stderr[-2000:])
    sys.exit('FAIL: UI test types')
print(f'PASS: {len(tests)} UI test files type-check; not covered: {", ".join(sorted(left_out))}')

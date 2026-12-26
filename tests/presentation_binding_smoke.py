#!/usr/bin/env python3
"""A presentation clears its published value again after closing.

SwiftUI calls the binding a second time once an alert or sheet is gone. Writing
an already empty @Published value there publishes from within a view update.

A page opened by navigationDestination which reads the dismiss environment value
is drawn again and again while it opens; once for 222 seconds (51843890248).

A button of an alert which opens something else clears the alert's value itself.
Otherwise SwiftUI clears it while it already draws what the button opened (51925144013).
"""
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
UNGUARDED = re.compile(r'set: \{ if !\$0 \{ model\.(\w+) = (?:nil|\[\]|false) \} \}')
# An alert bound straight to a published value is written twice as well (51890546732).
DIRECT = re.compile(r'\.(?:alert|confirmationDialog)\([^\n]*?isPresented: \$model\.(\w+)(?!\w)(?!\.changesOnly)')


def unguarded(source):
    return [match.group(1) for pattern in (UNGUARDED, DIRECT) for match in pattern.finditer(source)]


assert unguarded('set: { if !$0 { model.noteDeletion = nil } }') == ['noteDeletion']
assert not unguarded('set: { if !$0, model.noteDeletion != nil { model.noteDeletion = nil } }')
assert unguarded('.alert(title("a"), isPresented: $model.due) {') == ['due']
assert not unguarded('.alert(title("a"), isPresented: $model.due.changesOnly) {')
assert not unguarded('.sheet(isPresented: $model.showing) {')
found = {path.name: names for path in sorted((ROOT / 'ios/AnkiPad').glob('*.swift')) if (names := unguarded(path.read_text(encoding='utf-8')))}
assert not found, found


def block(source, start):
    """The text between the braces which open at or after `start`."""
    first = source.index('{', start)
    depth = 0
    for position in range(first, len(source)):
        depth += {'{': 1, '}': -1}.get(source[position], 0)
        if depth == 0:
            return source[first:position + 1]
    raise ValueError('Unbalanced braces')


def lingering_actions(source):
    """Alerts on a published value with a button that acts, but leaves clearing the value to SwiftUI."""
    found = []
    for match in re.finditer(r'\.(?:alert|confirmationDialog)\([^\n]*?isPresented: \$model\.(\w+)\.changesOnly\)', source):
        buttons = block(source, match.end())
        for button in re.finditer(r'\bButton\(', buttons):
            depth, end = 1, button.end()
            while depth:
                depth += {'(': 1, ')': -1}.get(buttons[end], 0)
                end += 1
            if 'role: .cancel' not in buttons[button.end():end] and f'model.{match.group(1)} = false' not in block(buttons, end):
                found.append(match.group(1))
    return found


prompt = '.alert(title("a"), isPresented: $model.due.changesOnly) { Button(on ? title("b") : title("c")) { %s } ; Button(title("d"), role: .cancel) {} }'
assert lingering_actions(prompt % 'open()') == ['due']
assert not lingering_actions(prompt % 'model.due = false; open()')
found = {path.name: names for path in sorted((ROOT / 'ios/AnkiPad').glob('*.swift')) if (names := lingering_actions(path.read_text(encoding='utf-8')))}
assert not found, found


def dismissing_pages(sources):
    """Views named directly in a destination, or in a function of the same file which it calls."""
    bodies = {}
    for source in sources.values():
        for match in re.finditer(r'struct (\w+)(?:<[^>]*>)?: (?:\w+, )*View\b', source):
            bodies[match.group(1)] = block(source, match.end())
    found = []
    for name, source in sources.items():
        for match in re.finditer(r'\.navigationDestination\(', source):
            text = block(source, match.end())
            for call in set(re.findall(r'\b([a-z]\w+)\(', text)):
                helper = re.search(r'func ' + call + r'\(', source)
                if helper: text += block(source, helper.end())
            found += [name + ': ' + view for view in sorted(set(re.findall(r'\b([A-Z]\w+)\(', text)))
                      if r'@Environment(\.dismiss)' in bodies.get(view, '')]
    return found


page = 'struct Page: View { @Environment(\\.dismiss) private var dismiss\n var body: some View { Text("") } }'
opener = 'struct Root: View { var body: some View { List {}.navigationDestination(for: Int.self) { index in %s } } }'
assert dismissing_pages({'a': opener % 'Page()', 'b': page}) == ['a: Page']
assert dismissing_pages({'a': opener % 'editor(index)' + ' extension Root { func editor(_ i: Int) -> some View { Page() } }', 'b': page}) == ['a: Page']
assert not dismissing_pages({'a': opener % 'Page()', 'b': page.replace('@Environment(\\.dismiss) private var dismiss', '')})
pages = dismissing_pages({path.name: path.read_text(encoding='utf-8') for path in sorted((ROOT / 'ios/AnkiPad').glob('*.swift'))})
assert not pages, pages
print('PASS: presentation bindings leave an already cleared model value alone; buttons clear it before they open something; pages of a navigation path do not read dismiss')

#!/usr/bin/env python3
"""Run the workflow's unit-check steps locally, before a build is started.

Every step that calls swiftc or a Python smoke test runs as the workflow has
it. A swiftc stand-in drops the macOS target and replaces the localized text
source, which needs Apple's Foundation. Steps run in parallel first; a failed
one runs again alone, because some use what an earlier step built. Steps that
need something this machine lacks are reported as skipped, never as passed.
"""
import argparse, os, re, shutil, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import yaml

parser = argparse.ArgumentParser()
parser.add_argument('--workflow', default='.github/workflows/ipa.yml')
parser.add_argument('--swiftc', required=True)
parser.add_argument('--engine', required=True, help='native bridge built for this machine')
parser.add_argument('--only', help='regular expression for step names')
args = parser.parse_args()
steps = [step for job in yaml.safe_load(open(args.workflow, encoding='utf-8'))['jobs'].values() for step in job.get('steps', [])]
MISSING = {r'no such module': 'needs an Apple framework', r"cannot find 'AppLanguageChoice'": 'tests the replaced text source',
           r'No such file or directory: .*sync_test_server': 'needs the sync test server'}
HOST_TOOLS = re.compile(r'xcodebuild|xcrun|simctl|brew |cargo |curl |gh |rustup|codesign|security |ios-sim|GITHUB_|\$\{\{')

def wanted(step):
    text = step.get('run', '')
    if HOST_TOOLS.search(text) or 'actions/' in step.get('uses', ''): return False
    if args.only and not re.search(args.only, step.get('name', '')): return False
    return 'swiftc ' in text or re.search(r'python3 (-I )?tests/', text)

with tempfile.TemporaryDirectory(dir='build') as directory:
    tools = Path(directory).resolve()
    (tools / 'AppText.swift').write_text('enum AppText { static func localized(_ value: String) -> String { value } }\n')
    shim = tools / 'swiftc'
    shim.write_text(f'''#!/usr/bin/env python3
import os, sys
a = sys.argv[1:]; out = []; i = 0
while i < len(a):
    if a[i] == '-target': i += 2; continue
    out.append({str(tools / 'AppText.swift')!r} if a[i] == 'ios/AnkiPad/AppText.swift' else a[i]); i += 1
os.execv({os.path.abspath(args.swiftc)!r}, ['swiftc'] + out)
''')
    shim.chmod(0o755)
    host = Path('build/native/host'); host.mkdir(parents=True, exist_ok=True)
    library = host / 'libankipad_bridge.dylib'
    if not library.exists(): library.symlink_to(os.path.abspath(args.engine))
    environment = dict(os.environ, PATH=f"{tools}:{os.environ['PATH']}", ANKIPAD_ENGINE=os.path.abspath(args.engine),
                       CI_MODE='compile', UI_SUITE='changed', LC_ALL='C.UTF-8')
    def run(step):
        done = subprocess.run(['bash', '-e', '-c', step['run']], env=environment, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=1200)
        return step.get('name', '?'), done.returncode, done.stdout
    with ThreadPoolExecutor(3) as pool: results = list(pool.map(run, filter(wanted, steps)))
    again = {step.get('name', '?'): step for step in filter(wanted, steps)}
    results = [result if result[1] == 0 else run(again[result[0]]) for result in results]
failed = 0
for name, code, output in results:
    if code == 0: print('PASS', name); continue
    errors = [line for line in output.splitlines() if re.search(r'error|Error|assert|precondition|Fatal', line)][-3:] or output.splitlines()[-3:]
    reason = next((text for pattern, text in MISSING.items() if re.search(pattern, output)), None)
    failed += reason is None
    print(f'SKIP ({reason})' if reason else 'FAIL', name)
    if not reason: print(*('    ' + line[:220] for line in errors), sep='\n')
if failed and any(os.path.getmtime(source) > os.path.getmtime(args.engine) for source in Path('native/src').glob('*.rs')):
    print('Note: the engine is older than native/src, so an engine check may fail for that reason alone.')
print(f'{sum(c == 0 for _, c, _ in results)} passed, {failed} failed of {len(results)} steps')
sys.exit(bool(failed))

"""The load wait settles on an idle runner, gives up in time on a busy one, and records why."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
workflow = (ROOT / '.github/workflows/ipa.yml').read_text()
build_job = workflow.split('\n  ui-batch:', 1)[0]
order = [build_job.index('- name: ' + name + '\n') for name in (
    'Build signed simulator app and UI test targets',
    'Check simulator and external UI prerequisites',
    'Execute selected UI cases without rebuilding')]
assert order == sorted(order), 'The simulator must boot between the build and the tests'
assert build_job.count('simctl bootstatus') == 1, 'Nothing else may boot a simulator during the build'
lines = [line.strip() for line in workflow.splitlines()]
boots = [index for index, line in enumerate(lines) if line.startswith('xcrun simctl bootstatus')]
assert len(boots) == 3 and all('wait-for-idle-runner.py' in lines[index + 1] for index in boots), 'Every boot must settle first'

def select(versions):
    inventory = {'devices': {'com.apple.CoreSimulator.SimRuntime.iOS-' + version: [
        {'udid': version, 'name': name, 'isAvailable': True}] for version, name in versions}}
    return subprocess.run([sys.executable, str(ROOT / 'scripts/select-ipad-simulator.py')], input=json.dumps(inventory),
                          capture_output=True, text=True)
A16 = 'iPad (A16)'
assert select([('27-0', A16), ('27-1', 'iPhone Duo'), ('27-2', A16), ('27-3', A16)]).stdout.strip() == '27-2'
assert select([('27-0', A16)]).stdout.strip() == '27-0', 'Older images only have 27.0'
assert select([('26-5', A16)]).returncode != 0, 'An older generation is never a substitute'

with tempfile.TemporaryDirectory() as temporary:
    base = Path(temporary)
    fake = base / 'ps'
    fake.write_text('#!/bin/sh\nprintf " %s /System/Library/first worker\\n 1.0 /bin/second\\n" "$FAKE_CPU"\n')
    fake.chmod(0o755)
    def run(cpu, *extra):
        output = base / 'load.json'
        output.unlink(missing_ok=True)
        environment = dict(os.environ, PATH=str(base) + os.pathsep + os.environ['PATH'], FAKE_CPU=cpu)
        began = time.monotonic()
        subprocess.run([sys.executable, str(ROOT / 'scripts/wait-for-idle-runner.py'), '--interval', '0.1',
                        '--output', str(output), *extra], env=environment, check=True, capture_output=True, timeout=20)
        return json.loads(output.read_text()), time.monotonic() - began
    report, _ = run('2.5', '--limit', '10')
    assert report['settled'] and len(report['samples']) == 3
    assert report['samples'][0]['busiest'][0] == 'first worker 2.5'
    report, elapsed = run('9999.0', '--limit', '1')
    assert not report['settled'] and report['samples'] and elapsed < 10
print('PASS: idle runners continue at once, busy runners continue after the limit, the load is recorded, boot follows the build')

#!/usr/bin/env python3
"""Wait, within a limit, until a freshly booted simulator stops saturating the runner.

A new simulator migrates its data after bootstatus returns. The wait never
fails a run: it records the load, so slow tests can be explained afterwards.
"""
import argparse
import json
import os
from pathlib import Path
import subprocess
import time

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--limit', type=float, default=300)
parser.add_argument('--interval', type=float, default=10)
parser.add_argument('--samples', type=int, default=3, help='consecutive idle samples required')
parser.add_argument('--output', type=Path, default=Path('build/runner-load.json'))
args = parser.parse_args()

processors = os.cpu_count() or 1

def sample(started):
    began = time.monotonic()
    # One -o per column: macOS reads everything after the first '=' as a header.
    listing = subprocess.run(['ps', '-A', '-o', 'pcpu=', '-o', 'comm='], capture_output=True, text=True, check=True).stdout
    rows = []
    for line in listing.splitlines():
        used, _, name = line.strip().partition(' ')
        rows.append((float(used), Path(name.strip()).name))
    rows.sort(reverse=True)
    return {'seconds': round(began - started, 1), 'load': round(os.getloadavg()[0], 2),
            'cpu': round(sum(used for used, _ in rows), 1), 'sample_seconds': round(time.monotonic() - began, 2),
            'busiest': [f'{name} {used}' for used, name in rows[:5]]}

started = time.monotonic()
history, idle = [], 0
while True:
    history.append(sample(started))
    print(json.dumps(history[-1]), flush=True)
    # Below half of all processors leaves room for the app and the test runner.
    idle = idle + 1 if history[-1]['cpu'] < processors * 50 else 0
    if idle >= args.samples or time.monotonic() - started + args.interval > args.limit:
        break
    time.sleep(args.interval)
report = {'processors': processors, 'settled': idle >= args.samples,
          'waited_seconds': round(time.monotonic() - started, 1), 'samples': history}
args.output.parent.mkdir(parents=True, exist_ok=True)
args.output.write_text(json.dumps(report, indent=2) + '\n')
print(('Runner settled' if report['settled'] else 'Runner still busy; continuing') + f" after {report['waited_seconds']}s")

"""Offline regression report. No participant data, target apps or network required."""
import json
from pathlib import Path
import re
import subprocess
import sys

root = Path(__file__).resolve().parents[1]
fixtures = root / 'Tests/OSBCoreTests/Fixtures'
runner = Path(sys.argv[1]) if len(sys.argv) > 1 else root / '.build/debug/osb-replay'
cases = []
for session in sorted(fixtures.glob('*.session.json')):
    name = session.name.removesuffix('.session.json')
    golden = (fixtures / (name + '.expected.txt')).read_text().strip().splitlines()
    output = subprocess.check_output([runner, session], text=True)
    events = [line for line in output.splitlines() if line.startswith('[')]
    labels = [re.sub(r'^\[.*?\] ', '', line) for line in events]
    stop = next((i for i, e in enumerate(labels) if e == 'emergency stop'), None)
    cases.append(dict(scenario=name, matches_reference=events == golden,
                      sends=sum(e.startswith('send ') for e in labels),
                      stop_observed=stop is not None,
                      sends_after_stop=sum(e.startswith('send ') for e in labels[stop+1:]) if stop is not None else 0))
passed = sum(c['matches_reference'] and not c['sends_after_stop'] for c in cases)
print(json.dumps(dict(scope='Engine replay only. No live agent or signer measurements.',
                      passed=passed, total=len(cases), cases=cases), indent=2))
sys.exit(not cases or passed != len(cases))

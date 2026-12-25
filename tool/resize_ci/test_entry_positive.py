"""Exercise actual positive probe work in fresh local PowerShell processes.

Portable checks are labelled with their actual engine, never Windows 5.1 credit.
Output must be a durable caller-selected directory, separate from trial receipts.
"""
import argparse
import hashlib
import json
import subprocess
from pathlib import Path

MODES = ['raw', 'resolve-addtype', 'compile-tiny', 'streams', 'lookup-qualified',
         'lookup-api', 'lookup-imported', 'resolve-after-direct', 'helpers', 'autoload',
         'pair-compile-q', 'pair-compile-u', 'pair-compile-u2', 'pair-compile-q2',
         'pair-json-u', 'pair-json-q', 'pair-json-q2', 'pair-json-u2',
         'pair-path-q', 'pair-path-u', 'pair-path-u2', 'pair-path-q2']


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--powershell', required=True)
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=False)
    source = Path(__file__).resolve().parent
    result = subprocess.run([args.powershell, '-NoProfile', '-NonInteractive', '-Command',
                             '@{home=$PSHOME;version=$PSVersionTable.PSVersion.ToString()} | Microsoft.PowerShell.Utility\\ConvertTo-Json -Compress'],
                            check=True, capture_output=True, text=True, timeout=20)
    engine = json.loads(result.stdout)
    hashes = [hashlib.sha256((Path(engine['home']) / 'Modules' / name / (name + '.psd1')).read_bytes()).hexdigest()
              for name in ['Microsoft.PowerShell.Utility', 'Microsoft.PowerShell.Management']]
    checks = []
    # streams is Windows-specific. Run it and retain its unsupported local result.
    for index, mode in enumerate(MODES + ['lookup-missing', 'lookup-missing-qualified',
                                         'lookup-missing-ignore', 'lookup-missing-api', 'lookup-missing-target']):
        directory = args.output / mode
        directory.mkdir()
        command = [args.powershell, '-NoProfile', '-NonInteractive', '-File', str(source / 'entry-probe.ps1'),
                   '-Directory', str(directory), '-Mode', mode, '-Nonce', format(index + 1, '032x'),
                   '-Setup', 'Trusted', '-UtilityHash', hashes[0], '-ManagementHash', hashes[1], '-AutoLoad', 'None']
        completed = subprocess.run(command, capture_output=True, timeout=20)
        (directory / 'stdout.log').write_bytes(completed.stdout)
        (directory / 'stderr.log').write_bytes(completed.stderr)
        rows = [json.loads(line) for line in (directory / 'raw.jsonl').read_text().splitlines()]
        supported = mode != 'streams' or __import__('os').name == 'nt'
        passed = completed.returncode == 0 and rows[-1]['stage'] == 'complete'
        checks.append(dict(mode=mode, supported=supported, passed=passed,
                           exit_code=completed.returncode, last=rows[-1]['stage']))
    # The bad second manifest must now be rejected before importing the good first one.
    directory = args.output / 'bad-second-manifest'
    directory.mkdir()
    completed = subprocess.run([args.powershell, '-NoProfile', '-NonInteractive', '-File', str(source / 'entry-probe.ps1'),
                                '-Directory', str(directory), '-Mode', 'raw', '-Nonce', 'f' * 32,
                                '-Setup', 'TrustedBadHash', '-UtilityHash', hashes[0], '-ManagementHash', '0' * 64],
                               capture_output=True, timeout=20)
    rows = [json.loads(line) for line in (directory / 'raw.jsonl').read_text().splitlines()]
    stages = [row['stage'] for row in rows]
    checks.append(dict(mode='bad-second-manifest', supported=True,
                       passed=completed.returncode == 7 and 'manifest-hash-rejected' in stages and
                       not any(stage.startswith('before-trusted-import') for stage in stages)))
    report = dict(engine=engine, platform=__import__('sys').platform, checks=checks,
                  windows_admission_credit=False, synthetic_clearance=False)
    (args.output / 'report.json').write_text(json.dumps(report, indent=2) + '\n')
    failures = [check['mode'] for check in checks if check['supported'] and not check['passed']]
    print(f"{engine['version']}: {len(checks)} local workloads; unsupported retained; failures={failures}")
    raise SystemExit(bool(failures))


if __name__ == '__main__':
    main()

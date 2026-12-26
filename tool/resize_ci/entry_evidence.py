"""Independent receipt audit. Historical controls always retain individual vetoes.

This does not run probes or infer deadlock from a timeout. Verdicts and exit status
come only from --current. Exit 1 means admission is blocked, including when every
receipt is authentic but a workload timed out. A historical comparison is produced
only from the original artifact archive whose SHA-256 matches --baseline-sha256;
an invalid, tampered or self-referential baseline exits 2 without any comparison.
"""
import argparse
import hashlib
import io
import json
import re
import tempfile
import zipfile
from pathlib import Path


def expected_cases():
    modes = ['raw', 'resolve-addtype', 'compile-tiny', 'compile-tiny-modules',
             'streams', 'load-only', 'precompiled', 'bad-assembly',
             'lookup-qualified', 'lookup-api', 'lookup-imported', 'lookup-missing',
             'resolve-after-direct', 'helpers', 'autoload', 'failure', 'blocked',
             'pair-compile-q', 'pair-compile-u', 'pair-compile-u2', 'pair-compile-q2',
             'pair-json-u', 'pair-json-q', 'pair-json-q2', 'pair-json-u2',
             'pair-path-q', 'pair-path-u', 'pair-path-u2', 'pair-path-q2',
             'pair-json-shadow']
    imported = {'resolve-addtype', 'lookup-missing', 'pair-compile-u',
                'pair-compile-u2', 'pair-json-u', 'pair-json-u2', 'pair-path-u',
                'pair-path-u2', 'pair-json-shadow'}
    result = []
    for mode in modes:
        result.append(mode)
        if mode in imported:
            result.append('Trusted-' + mode)
    result.append('TrustedBadHash-raw')
    missing = ['lookup-missing', 'lookup-missing-qualified', 'lookup-missing-ignore',
               'lookup-missing-api', 'lookup-missing-target']
    result.extend('Trusted-' + mode for mode in missing[1:])
    result.extend('Trusted-' + mode + '-None' for mode in missing + ['pair-json-shadow'])
    result.append('Trusted-lookup-missing-ModuleQualified')
    assert len(result) == 51
    return result


def read_jsonl(path, limit):
    data = path.read_bytes()
    if not data or len(data) > limit:
        raise ValueError('missing-or-oversized-receipts')
    return [json.loads(line) for line in data.decode('utf-8-sig').splitlines()]


def audit_case(directory, ordinal):
    receipt = json.loads((directory / 'supervisor.json').read_text(encoding='utf-8-sig'))
    rows = read_jsonl(directory / 'raw.jsonl', 8192)
    errors = []
    def require(ok, reason):
        if not ok:
            errors.append(reason)
    require(receipt.get('order_index') == ordinal, 'wrong-or-missing-ordinal')
    require(receipt.get('wait_ms') == 20000 and receipt.get('drain_ms') == 5000,
            'changed-budgets')
    require(receipt.get('wait_performed') is True, 'missing-wait')
    require(receipt.get('job_empty') is True and receipt.get('disposed') is True,
            'unverified-cleanup')
    for name in ('setup_error', 'wait_error', 'drain_error', 'dispose_error', 'evidence_error'):
        require(not receipt.get(name), name)
    pid, nonce = receipt.get('pid'), receipt.get('nonce')
    require(isinstance(pid, int) and pid > 0 and isinstance(nonce, str) and len(nonce) == 32,
            'missing-owner')
    require(all(row.get('pid') == pid and row.get('nonce') == nonce for row in rows),
            'foreign-or-replayed-receipt')
    clocks = [row.get('qpc', 0) for row in rows]
    require(all(isinstance(q, int) and q > 0 for q in clocks) and
            all(a < b for a, b in zip(clocks, clocks[1:])), 'unordered-or-duplicate-clock')
    stages = [row.get('stage') for row in rows]
    require(stages[0] == 'entered' and stages.count('entered') == 1,
            'missing-or-duplicate-entry')
    require(stages == receipt.get('stages'), 'contradictory-stage-ledger')
    require(len(stages) == len(set(stages)), 'duplicate-stage')
    if 'sampler_pid' in receipt:
        require(receipt.get('sampler_job_empty') is True and
                receipt.get('sampler_disposed') is True and
                receipt.get('sampler_natural_exit') is True and
                receipt.get('sampler_exit_code') == 0, 'sampler-unqualified')
    mode = receipt.get('mode', '')
    setup = receipt.get('setup')
    policy = receipt.get('autoload')
    derived_name = mode if setup == 'Baseline' else str(setup) + '-' + mode
    if policy != 'Default':
        derived_name += '-' + str(policy)
    require(derived_name == directory.name, 'wrong-workload-or-policy-identity')
    if policy in ('None', 'ModuleQualified'):
        policy_stage = 'autoload-policy-' + policy
        require(policy_stage in stages, 'missing-policy-application')
        if policy_stage in stages:
            applied = rows[stages.index(policy_stage):]
            require(all(row.get('policy', policy) == policy for row in applied), 'actual-policy-mismatch')
    if receipt.get('setup') == 'TrustedBadHash':
        terminal, code = 'failed', 7
        require('manifest-hash-rejected' in stages and
                not any(s.startswith('before-trusted-import') for s in stages),
                'wrong-manifest-rejection-boundary')
    elif mode == 'bad-assembly':
        terminal, code = 'assembly-hash-rejected', 9
        require('before-assembly-load' not in stages, 'loaded-rejected-assembly')
    elif mode in ('failure', 'pair-json-shadow'):
        terminal, code = 'failed', 7
        require(('injected-failure' if mode == 'failure' else 'after-json-execution') in stages,
                'wrong-negative-boundary')
    elif mode == 'blocked':
        terminal, code = 'injected-block', None
    else:
        terminal, code = 'complete', 0
    require(stages[-1] == terminal, 'missing-expected-terminal')
    require(receipt.get('exited') is (code is not None), 'unexpected-timeout-or-exit')
    if code is not None:
        require(receipt.get('exit_code') == code, 'wrong-exit-code')
    if mode.startswith('lookup-missing') and stages[-1] == 'complete':
        expected = 'no-error-record-added' if mode in ('lookup-missing-ignore', 'lookup-missing-api') else 'error-record-added'
        require(expected in stages, 'wrong-missing-name-error-semantics')
    require(receipt.get('status') == 'control-passed', 'supervisor-veto')
    # New phase instrumentation is optional when examining immutable old evidence.
    frequency = receipt.get('qpf') or rows[0].get('qpf')
    timing = {}
    parent_path = directory / 'parent-stages.jsonl'
    if parent_path.exists():
        parent = read_jsonl(parent_path, 65536)
        waits = [row for row in parent if row.get('stage') == 'target-wait']
        if (len(waits) == 2 and waits[0].get('state') == 'enter' and
                waits[1].get('state') == 'returned' and waits[0].get('qpf')):
            timing['wait_receipt_interval_ms'] = round(
                (waits[1]['qpc'] - waits[0]['qpc']) * 1000 / waits[0]['qpf'], 3)
    if frequency:
        for label, begin, end in [('start', 'start_entered_qpc', 'start_returned_qpc'),
                                  ('wait', 'wait_started_qpc', 'wait_returned_qpc'),
                                  ('drain', 'drain_started_qpc', 'drain_returned_qpc')]:
            if begin in receipt and end in receipt:
                timing[label + '_ms'] = round((receipt[end] - receipt[begin]) * 1000 / frequency, 3)
    return {'ordinal': ordinal, 'case': directory.name, 'status': receipt.get('status'),
            'admitted': not errors, 'individual_veto': True, 'issues': errors,
            'last_stage': stages[-1], 'job_empty': receipt.get('job_empty'),
            'disposed': receipt.get('disposed'), 'timing': timing,
            'observed': 'Expected control result' if not errors else 'Did not satisfy this individual control',
            'cause_class': 'harness/discovery boundary; product unexercised',
            'inference': 'Discovery or first-use initialization is implicated; root cause is not established',
            'uncertainty': 'Timeout does not prove deadlock; cold state, ordering and observer effects remain'}


def audit(root):
    cases = []
    for ordinal, name in enumerate(expected_cases(), 1):
        try:
            case = audit_case(root / name, ordinal)
        except (OSError, ValueError, TypeError, KeyError, IndexError) as error:
            case = {'ordinal': ordinal, 'case': name, 'admitted': False,
                    'individual_veto': True, 'issues': [type(error).__name__],
                    'last_stage': 'unavailable'}
        cases.append(case)
    return {'status': 'qualified' if all(c['admitted'] for c in cases) else 'blocked',
            'binding_controls': 51, 'passed': sum(c['admitted'] for c in cases),
            'failed': sum(not c['admitted'] for c in cases), 'cases': cases,
            'synthetic_variant_grants_clearance': False}


def supplemental(root):
    result = []
    modes = ['raw', 'resolve-addtype', 'compile-tiny', 'streams', 'lookup-qualified',
             'lookup-api', 'lookup-imported', 'resolve-after-direct', 'helpers', 'autoload',
             'pair-compile-q', 'pair-compile-u', 'pair-compile-u2', 'pair-compile-q2',
             'pair-json-u', 'pair-json-q', 'pair-json-q2', 'pair-json-u2',
             'pair-path-q', 'pair-path-u', 'pair-path-u2', 'pair-path-q2']
    for ordinal, mode in enumerate(modes, 52):
        name = 'Trusted-' + mode + '-None'
        try:
            result.append(audit_case(root / name, ordinal))
        except (OSError, ValueError, TypeError, KeyError, IndexError) as error:
            result.append(dict(ordinal=ordinal, case=name, admitted=False,
                               issues=[type(error).__name__], individual_veto=True))
    return result


INTEGRITY_ISSUES = {
    'wrong-or-missing-ordinal', 'changed-budgets', 'missing-wait', 'unverified-cleanup',
    'missing-owner', 'foreign-or-replayed-receipt', 'unordered-or-duplicate-clock',
    'missing-or-duplicate-entry', 'contradictory-stage-ledger', 'duplicate-stage',
    'wrong-workload-or-policy-identity', 'sampler-unqualified',
    'setup_error', 'wait_error', 'drain_error', 'dispose_error', 'evidence_error'}
CASE_FILE = re.compile(r'^entry-probes/([A-Za-z0-9-]+)/([A-Za-z0-9_.-]+)$')


class InvalidBaseline(Exception):
    """Historical comparison refused; current-only verdicts are unaffected."""


def load_verified_baseline(archive, expected_sha256, workdir):
    """Extract only entry-probe receipts from the pinned original artifact archive."""
    expected = expected_sha256.lower().removeprefix('sha256:')
    if not re.fullmatch(r'[0-9a-f]{64}', expected):
        raise InvalidBaseline('malformed-expected-digest')
    try:
        data = archive.read_bytes()
    except OSError as error:
        raise InvalidBaseline('baseline-unreadable: ' + type(error).__name__)
    actual = hashlib.sha256(data).hexdigest()
    if actual != expected:
        raise InvalidBaseline(f'baseline-digest-mismatch: {actual}')
    wanted = set(expected_cases())
    root = workdir / 'entry-probes'
    try:
        with zipfile.ZipFile(io.BytesIO(data)) as bundle:
            for info in bundle.infolist():
                match = CASE_FILE.match(info.filename)
                if info.is_dir() or not match or match.group(1) not in wanted:
                    continue
                if info.file_size > 1 << 20:
                    raise InvalidBaseline('oversized-baseline-member')
                target = root / match.group(1) / match.group(2)
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_bytes(bundle.read(info))
    except (zipfile.BadZipFile, OSError) as error:
        raise InvalidBaseline('baseline-archive-invalid: ' + type(error).__name__)
    return root, actual


def validate_baseline(baseline):
    """A baseline may contain failed controls, never unauthentic or incomplete receipts."""
    problems = []
    for case in baseline['cases']:
        bad = [i for i in case['issues'] if i in INTEGRITY_ISSUES or case['last_stage'] == 'unavailable']
        if bad:
            problems.append(f"{case['ordinal']}:{case['case']}:{','.join(bad)}")
    if problems:
        raise InvalidBaseline('baseline-integrity: ' + '; '.join(problems))


def run_owners(root):
    owners = set()
    for name in expected_cases():
        try:
            receipt = json.loads((root / name / 'supervisor.json').read_text(encoding='utf-8-sig'))
        except (OSError, ValueError):
            continue
        if receipt.get('nonce'):
            owners.add(receipt['nonce'])
    return owners


def current_report(current):
    lines = ['# Current-run individual verdicts', '',
             'Current-only audit. No historical baseline was compared. Every control retains its own veto; no timeout establishes a deadlock or product cause.', '',
             f"Result: {current['status']}, {current['passed']}/51 pass, {current['failed']} individual vetoes.", '',
             '| Ordinal | Case | Verdict | Last stage | Wait receipt interval | Issues |',
             '| --- | --- | --- | --- | --- | --- |']
    for case in current['cases']:
        interval = case.get('timing', {}).get('wait_receipt_interval_ms', 'unavailable')
        lines.append(f"| {case['ordinal']} | {case['case']} | {'PASS' if case['admitted'] else 'FAIL'} | {case['last_stage']} | {interval} ms | {', '.join(case['issues']) or 'none'} |")
    return '\n'.join(lines) + '\n'


def historical_matrix(baseline, current, digest):
    failed = [c for c in baseline['cases'] if not c['admitted']]
    lines = [f'# {len(failed)} original failed controls', '',
             f'Historical baseline: verified original artifact sha256:{digest}. Historical results are immutable. Each row retains its own veto. No timeout establishes a deadlock or product cause.', '',
             '| Ordinal | Case | Observed baseline | Inferred cause | Timing / harness / product | Uncertainty | Individual retest |',
             '| --- | --- | --- | --- | --- | --- | --- |']
    for old in failed:
        new = next((c for c in current['cases'] if c['case'] == old['case']), None) if current else None
        retest = (('PASS' if new['admitted'] else 'FAIL') + ': ' + new['last_stage']) if new else 'NOT RUN; no substituted counterpart'
        interval = old.get('timing', {}).get('wait_receipt_interval_ms', 'unavailable')
        lines.append(f"| {old['ordinal']} | {old['case']} | {old['last_stage']}; original FAIL; wait receipts {interval} ms | Discovery / initialization association only | 20s target wait / 5s drain configured; harness boundary; product not exercised | No identified environment or engine defect; observer/order/cache effects open | {retest}; veto retained |")
    return '\n'.join(lines) + '\n'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--current', type=Path,
                        help='receipts of the run being judged; verdicts and exit status come only from here')
    parser.add_argument('--baseline-archive', type=Path,
                        help='original artifact zip; enables historical comparison')
    parser.add_argument('--baseline-sha256',
                        help='pinned digest of --baseline-archive; required with it')
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--require-positive-none', action='store_true')
    args = parser.parse_args()
    if bool(args.baseline_archive) != bool(args.baseline_sha256):
        parser.error('--baseline-archive and --baseline-sha256 must be given together')
    if not args.current and not args.baseline_archive:
        parser.error('nothing to audit')
    args.output.mkdir(parents=True, exist_ok=True)
    baseline = digest = None
    if args.baseline_archive:
        with tempfile.TemporaryDirectory() as temp:
            try:
                root, digest = load_verified_baseline(args.baseline_archive, args.baseline_sha256, Path(temp))
                baseline = audit(root)
                validate_baseline(baseline)
                if args.current and run_owners(root) & run_owners(args.current):
                    raise InvalidBaseline('self-comparison: baseline and current share run nonces')
            except InvalidBaseline as error:
                (args.output / 'baseline-refused.txt').write_text(str(error) + '\n')
                print(f'baseline refused: {error}')
                raise SystemExit(2)
        baseline['provenance'] = {'archive_sha256': digest, 'verified': True}
        (args.output / 'all-51-baseline.json').write_text(json.dumps(baseline, indent=2) + '\n')
    current = audit(args.current) if args.current else None
    positives = None
    if current:
        (args.output / 'all-51-current.json').write_text(json.dumps(current, indent=2) + '\n')
        (args.output / 'current-verdicts.md').write_text(current_report(current))
        positives = supplemental(args.current)
        (args.output / 'supplemental-positive-none.json').write_text(json.dumps(positives, indent=2) + '\n')
    if baseline:
        (args.output / 'historical-comparison.md').write_text(historical_matrix(baseline, current, digest))
    result = current or baseline
    label = 'current' if current else 'baseline-only'
    print(f"{label} {result['status']}: {result['passed']}/51 pass; {result['failed']} individual vetoes")
    positive_ok = not args.require_positive_none or (current and all(c['admitted'] for c in positives))
    raise SystemExit(0 if current and result['status'] == 'qualified' and positive_ok else 1)


if __name__ == '__main__':
    main()

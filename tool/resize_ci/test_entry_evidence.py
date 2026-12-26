"""Receipt corruption controls; no native APIs or synthetic admission credit."""
import copy
import json
import tempfile
import unittest
from pathlib import Path
import hashlib
import zipfile
from entry_evidence import (InvalidBaseline, audit_case, expected_cases, load_verified_baseline,
                            run_owners, validate_baseline)


class ReceiptAudit(unittest.TestCase):
    def test_original_ordinals(self):
        cases = expected_cases()
        self.assertEqual(len(set(cases)), 51)
        self.assertEqual(cases[1], 'resolve-addtype')
        self.assertEqual(cases[42], 'Trusted-lookup-missing-api')
        self.assertEqual(cases[50], 'Trusted-lookup-missing-ModuleQualified')

    def test_individual_vetoes(self):
        receipt = dict(mode='raw', setup='Baseline', autoload='Default', status='control-passed',
                       order_index=1, wait_ms=20000, drain_ms=5000, wait_performed=True,
                       pid=17, nonce='1' * 32, job_empty=True, disposed=True, exited=True,
                       exit_code=0, stages=['entered', 'complete'])
        rows = [dict(stage=stage, pid=17, nonce='1' * 32, qpc=index + 1)
                for index, stage in enumerate(receipt['stages'])]
        mutations = {
            'foreign-pid': lambda r, s: s[0].update(pid=18),
            'replayed-nonce': lambda r, s: s[0].update(nonce='2' * 32),
            'duplicate-clock': lambda r, s: s[1].update(qpc=1),
            'late-terminal': lambda r, s: r.update(exited=False),
            'changed-wait': lambda r, s: r.update(wait_ms=21000),
            'changed-drain': lambda r, s: r.update(drain_ms=6000),
            'unverified-job': lambda r, s: r.update(job_empty=False),
            'unverified-disposal': lambda r, s: r.update(disposed=False),
            'setup-error': lambda r, s: r.update(setup_error={'phase': 'injected'}),
            'missing-stage': lambda r, s: s.pop(),
            'wrong-ordinal': lambda r, s: r.update(order_index=2),
            'wrong-workload': lambda r, s: r.update(mode='blocked'),
            'wrong-policy': lambda r, s: r.update(autoload='None'),
            'wrong-exit': lambda r, s: r.update(exit_code=7),
        }
        with tempfile.TemporaryDirectory() as temp:
            directory = Path(temp) / 'raw'
            directory.mkdir()
            def check(r, s):
                (directory / 'supervisor.json').write_text(json.dumps(r))
                (directory / 'raw.jsonl').write_text(''.join(json.dumps(row) + '\n' for row in s))
                return audit_case(directory, 1)
            self.assertTrue(check(receipt, rows)['admitted'])
            for name, mutate in mutations.items():
                with self.subTest(name=name):
                    r, s = copy.deepcopy(receipt), copy.deepcopy(rows)
                    mutate(r, s)
                    self.assertFalse(check(r, s)['admitted'])


class BaselineProvenance(unittest.TestCase):
    def archive(self, temp, members):
        path = Path(temp) / 'artifact.zip'
        with zipfile.ZipFile(path, 'w') as bundle:
            for name, body in members.items():
                bundle.writestr(name, body)
        return path, hashlib.sha256(path.read_bytes()).hexdigest()

    def test_pinned_archive_extracts_only_case_receipts(self):
        with tempfile.TemporaryDirectory() as temp:
            path, digest = self.archive(temp, {'entry-probes/raw/supervisor.json': '{}',
                                               '../escape.json': '{}',
                                               'entry-probes/../../x/supervisor.json': '{}',
                                               'entry-probes/not-a-case/supervisor.json': '{}'})
            work = Path(temp) / 'work'
            root, actual = load_verified_baseline(path, 'sha256:' + digest, work)
            self.assertEqual(actual, digest)
            self.assertEqual(sorted(p.relative_to(work).as_posix() for p in work.rglob('*') if p.is_file()),
                             ['entry-probes/raw/supervisor.json'])

    def test_invalid_baselines_fail_closed(self):
        with tempfile.TemporaryDirectory() as temp:
            path, digest = self.archive(temp, {'entry-probes/raw/supervisor.json': '{}'})
            corrupt = Path(temp) / 'corrupt.zip'
            corrupt.write_bytes(b'not a zip')
            for archive, pinned in [(path, '0' * 64), (path, 'short'), (Path(temp) / 'missing.zip', digest),
                                    (corrupt, hashlib.sha256(b'not a zip').hexdigest())]:
                with self.subTest(archive=archive.name, pinned=pinned[:8]):
                    with self.assertRaises(InvalidBaseline):
                        load_verified_baseline(archive, pinned, Path(temp) / 'w')

    def test_baseline_integrity_allows_timeouts_only(self):
        timeout = dict(ordinal=2, case='resolve-addtype', last_stage='before-command-resolution',
                       issues=['missing-expected-terminal', 'unexpected-timeout-or-exit', 'supervisor-veto'])
        validate_baseline({'cases': [timeout]})
        for broken in [dict(timeout, issues=['foreign-or-replayed-receipt']),
                       dict(timeout, issues=['changed-budgets']),
                       dict(timeout, issues=['FileNotFoundError'], last_stage='unavailable')]:
            with self.subTest(issues=broken['issues']):
                with self.assertRaises(InvalidBaseline):
                    validate_baseline({'cases': [broken]})

    def test_self_comparison_detected_by_run_nonce(self):
        with tempfile.TemporaryDirectory() as temp:
            a, b = Path(temp) / 'a' / 'raw', Path(temp) / 'b' / 'raw'
            for d, nonce in [(a, '1' * 32), (b, '1' * 32)]:
                d.mkdir(parents=True)
                (d / 'supervisor.json').write_text(json.dumps({'nonce': nonce}))
            self.assertTrue(run_owners(a.parent) & run_owners(b.parent))
            (b / 'supervisor.json').write_text(json.dumps({'nonce': '2' * 32}))
            self.assertFalse(run_owners(a.parent) & run_owners(b.parent))


if __name__ == '__main__':
    unittest.main()

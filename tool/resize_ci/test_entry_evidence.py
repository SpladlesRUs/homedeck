"""Receipt corruption controls; no native APIs or synthetic admission credit."""
import copy
import json
import tempfile
import unittest
from pathlib import Path
from entry_evidence import audit_case, expected_cases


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


if __name__ == '__main__':
    unittest.main()

"""Local-only regression against the two preserved hosted runs; skipped without them.

Set RESIZE_EVIDENCE to the arapaima evidence directory. Not run by the workflow.
"""
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

EVIDENCE = Path(os.environ.get('RESIZE_EVIDENCE', '/nonexistent'))
ORIGINAL = ('prior/artifact.zip', '83716b3d0805988c0298af875fee1cb14eefe2746f25a6cc77cbb8346366b3bb')
HOSTED = ('hosted/artifact.zip', '21be96d2c9b3d93eb1d37b6c77417e3e0f31a9153e7acef47a42835b9b9dca3a')
HOSTED_DIR = 'hosted/artifact/resize-entry-investigation-184e53c2edda68e67375684cbc322cea1680a3b9'
SCRIPT = Path(__file__).resolve().parent / 'entry_evidence.py'


def verdicts(report):
    return [(c['ordinal'], c['case'], c['admitted'], c['last_stage'], c['issues']) for c in report['cases']]


@unittest.skipUnless((EVIDENCE / ORIGINAL[0]).exists(), 'preserved evidence unavailable')
class PreservedRuns(unittest.TestCase):
    def run_audit(self, *args):
        out = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, out)
        proc = subprocess.run([sys.executable, '-I', str(SCRIPT), '--output', str(out), *map(str, args)],
                              capture_output=True, text=True, timeout=120)
        return proc, out

    def test_current_only_hosted_verdicts_unchanged(self):
        proc, out = self.run_audit('--current', EVIDENCE / HOSTED_DIR / 'entry-probes', '--require-positive-none')
        self.assertEqual(proc.returncode, 1, proc.stdout + proc.stderr)
        self.assertIn('current blocked: 50/51', proc.stdout)
        self.assertFalse((out / 'historical-comparison.md').exists())
        self.assertFalse((out / 'all-51-baseline.json').exists())
        self.assertNotIn('original', (out / 'current-verdicts.md').read_text().lower())
        new = json.loads((out / 'all-51-current.json').read_text())
        old = json.loads((EVIDENCE / HOSTED_DIR / 'audit' / 'all-51-retest.json').read_text())
        self.assertEqual(verdicts(new), verdicts(old))
        self.assertEqual([c['ordinal'] for c in new['cases'] if not c['admitted']], [13])

    def test_current_only_original_verdicts_unchanged(self):
        proc, out = self.run_audit('--current', EVIDENCE / 'prior/files/entry-probes')
        self.assertEqual(proc.returncode, 1)
        new = json.loads((out / 'all-51-current.json').read_text())
        old = json.loads((EVIDENCE / 'all-51-baseline.json').read_text())
        self.assertEqual(verdicts(new), verdicts(old))
        self.assertEqual(new['failed'], 19)

    def test_verified_historical_comparison(self):
        proc, out = self.run_audit('--current', EVIDENCE / HOSTED_DIR / 'entry-probes',
                                   '--baseline-archive', EVIDENCE / ORIGINAL[0], '--baseline-sha256', ORIGINAL[1])
        self.assertEqual(proc.returncode, 1, proc.stdout + proc.stderr)
        base = json.loads((out / 'all-51-baseline.json').read_text())
        self.assertEqual(base['provenance'], {'archive_sha256': ORIGINAL[1], 'verified': True})
        self.assertEqual(verdicts({'cases': base['cases']}),
                         verdicts(json.loads((EVIDENCE / 'all-51-baseline.json').read_text())))
        rows = [l for l in (out / 'historical-comparison.md').read_text().splitlines() if l.startswith('| ') and l[2].isdigit()]
        self.assertEqual(len(rows), 19)
        self.assertEqual(sum('| PASS: complete; veto retained |' in r for r in rows), 18)
        self.assertIn('| 13 | lookup-missing |', next(r for r in rows if 'FAIL: before-missing' in r))

    def test_self_comparison_refused(self):
        proc, out = self.run_audit('--current', EVIDENCE / HOSTED_DIR / 'entry-probes',
                                   '--baseline-archive', EVIDENCE / HOSTED[0], '--baseline-sha256', HOSTED[1])
        self.assertEqual(proc.returncode, 2, proc.stdout + proc.stderr)
        self.assertIn('self-comparison', (out / 'baseline-refused.txt').read_text())
        self.assertFalse((out / 'historical-comparison.md').exists())
        proc, out = self.run_audit('--current', EVIDENCE / 'prior/files/entry-probes',
                                   '--baseline-archive', EVIDENCE / ORIGINAL[0], '--baseline-sha256', ORIGINAL[1])
        self.assertEqual(proc.returncode, 2)
        self.assertIn('self-comparison', (out / 'baseline-refused.txt').read_text())

    def test_unverified_baseline_refused(self):
        hosted = EVIDENCE / HOSTED_DIR / 'entry-probes'
        proc, out = self.run_audit('--current', hosted, '--baseline-archive', EVIDENCE / ORIGINAL[0],
                                   '--baseline-sha256', HOSTED[1])
        self.assertEqual(proc.returncode, 2)
        self.assertIn('baseline-digest-mismatch', (out / 'baseline-refused.txt').read_text())
        self.assertFalse((out / 'all-51-baseline.json').exists())
        proc, _ = self.run_audit('--current', hosted, '--baseline-archive', EVIDENCE / ORIGINAL[0])
        self.assertEqual(proc.returncode, 2)
        tampered = Path(tempfile.mkdtemp()); self.addCleanup(shutil.rmtree, tampered)
        copy = tampered / 'a.zip'; data = bytearray((EVIDENCE / ORIGINAL[0]).read_bytes()); data[100] ^= 1
        copy.write_bytes(bytes(data))
        proc, out = self.run_audit('--current', hosted, '--baseline-archive', copy, '--baseline-sha256', ORIGINAL[1])
        self.assertEqual(proc.returncode, 2)


if __name__ == '__main__':
    unittest.main()

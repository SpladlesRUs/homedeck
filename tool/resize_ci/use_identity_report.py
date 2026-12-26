"""Non-binding report for item 492 use-bound identity cases. Never affects the 51 verdicts.

Reads UseIdentity-* case directories written by run-entry-probes.ps1 and evaluates each
with use_identity.evaluate, using parent-side Authenticode records as the anchor. Also
cross-checks pre-use pins from the binding Trusted cases against the use-bound files.
Always exits 0: unreadable case inputs are reported as vetoed, never as a gate.
"""
import argparse
import json
from pathlib import Path

from entry_evidence import expected_cases
from use_identity import cross_check_pins, evaluate

CASES = ['pair-json-u', 'pair-path-u', 'pair-compile-u', 'compile-tiny']


def jsonl(path):
    if not path.exists():
        return []
    return [json.loads(line) for line in path.read_text(encoding='utf-8-sig').splitlines() if line.strip()]


def build(root):
    compiler = json.loads((root / 'use-identity-compiler.json').read_text(encoding='utf-8-sig')) \
        if (root / 'use-identity-compiler.json').exists() else {}
    harness = {compiler['output_sha256']} if compiler.get('output_sha256') else set()
    results, used_union = [], {}
    for mode in CASES:
        directory = root / ('UseIdentity-' + mode)
        entry = dict(case=directory.name, binding=False)
        try:
            receipt = json.loads((directory / 'supervisor.json').read_text(encoding='utf-8-sig'))
            raw = jsonl(directory / 'raw.jsonl')
            records = jsonl(directory / 'use-identities.jsonl')
            pins = jsonl(directory / 'dependency-identities.jsonl')
            signatures = jsonl(directory / 'signatures.jsonl')
            unsigned = evaluate(records, receipt, raw, pins, harness_sha256=harness)
            signed = evaluate(records, receipt, raw, pins, signatures=signatures, harness_sha256=harness)
            entry.update(status=receipt.get('status'), order_index=receipt.get('order_index'),
                         records=len(records), use_bound=unsigned['trust'], use_bound_issues=unsigned['issues'],
                         trust=signed['trust'], resolved=signed['resolved'], issues=signed['issues'],
                         signatures={s.get('path'): s.get('status') for s in signatures},
                         used_files=sorted(v['path'] for v in signed['used_files'].values()))
            for key, value in signed['used_files'].items():
                used_union.setdefault(key, value)
        except (OSError, ValueError, KeyError, TypeError) as error:
            entry.update(trust='vetoed', resolved=False, issues=['unreadable: ' + type(error).__name__])
        results.append(entry)
    binding_pins = []
    for name in expected_cases():
        binding_pins.extend(jsonl(root / name / 'dependency-identities.jsonl'))
    distinct = {(p.get('path'), p.get('sha256')): p for p in binding_pins}
    pin_issues = cross_check_pins(list(distinct.values()), used_union)
    resolved = bool(results) and all(r.get('resolved') for r in results) and not pin_issues
    return dict(binding=False, compiler=compiler, cases=results, binding_pin_count=len(binding_pins),
                binding_pin_distinct=len(distinct), binding_pin_issues=pin_issues,
                bootstrap_identity='resolved-signature-anchored' if resolved else 'unresolved',
                clearance=False)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--root', required=True, type=Path)
    parser.add_argument('--output', required=True, type=Path)
    args = parser.parse_args()
    report = build(args.root)
    args.output.mkdir(parents=True, exist_ok=True)
    (args.output / 'use-identity.json').write_text(json.dumps(report, indent=2))
    print('bootstrap identity: %s; cases: %s; binding pin issues: %d' % (
        report['bootstrap_identity'], ', '.join('%s=%s' % (c['case'], c.get('trust')) for c in report['cases']),
        len(report['binding_pin_issues'])))
    return 0


if __name__ == '__main__':
    raise SystemExit(main())

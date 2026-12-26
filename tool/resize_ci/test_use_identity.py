"""Use-bound dependency identity: MVID parser, evaluator vetoes, optional real-use check."""
import copy
import hashlib
import json
import os
import shutil
import struct
import subprocess
import tempfile
import unittest
import uuid
from pathlib import Path

from use_identity import cross_check_pins, evaluate, load_anchors, pe_mvid

HERE = Path(__file__).resolve().parent
MVID = uuid.UUID('9ecd6741-0dc9-4851-b3c4-ffda1d30f45c')
OTHER = uuid.UUID('11111111-2222-3333-4444-555555555555')


def build_pe(magic=0x20B, heaps=0, mvid=MVID, index=2, managed=True, signature=0x424A5342):
    """Minimal managed PE: one section holding CLI header, metadata root, #~ and #GUID."""
    wide = 4 if heaps & 2 else 2
    string_size = 4 if heaps & 1 else 2
    idx = lambda value, size: struct.pack('<I' if size == 4 else '<H', value)
    tilde = struct.pack('<IBBBBQQ', 0, 2, 0, heaps, 1, (1 << 0) | (1 << 2), 0) + struct.pack('<II', 1, 1)
    if heaps & 0x40:
        tilde += struct.pack('<I', 0)
    tilde += struct.pack('<H', 0) + idx(1, string_size) + idx(index, wide) + idx(0, wide) + idx(0, wide)
    tilde += b'\0' * (-len(tilde) % 4)
    guids = OTHER.bytes_le + mvid.bytes_le
    strings = b'\0probe.dll\0' + b'\0' * 1
    version = b'v4.0.30319\0\0'
    headers_len = 4 + (8 + 4) + (8 + 12) + (8 + 8)
    root_len = 16 + len(version) + headers_len
    off_tilde = root_len
    off_strings = off_tilde + len(tilde)
    off_guid = off_strings + len(strings)
    root = struct.pack('<IHHII', signature, 1, 1, 0, len(version)) + version + struct.pack('<HH', 0, 3)
    root += struct.pack('<II', off_tilde, len(tilde)) + b'#~\0\0'
    root += struct.pack('<II', off_strings, len(strings)) + b'#Strings\0\0\0\0'
    root += struct.pack('<II', off_guid, len(guids)) + b'#GUID\0\0\0'
    metadata = root + tilde + strings + guids
    va, raw = 0x2000, 0x200
    cli = struct.pack('<IHHII', 72, 2, 5, va + 72, len(metadata)) + b'\0' * (72 - 16)
    section = cli + metadata
    dirs_at = 96 if magic == 0x10B else 112
    opt = struct.pack('<H', magic) + b'\0' * (dirs_at - 6) + struct.pack('<I', 16)
    directories = [(0, 0)] * 16
    if managed:
        directories[14] = (va, 72)
    opt += b''.join(struct.pack('<II', *d) for d in directories)
    coff = struct.pack('<HHIIIHH', 0x8664, 1, 0, 0, 0, len(opt), 0x2022)
    sect = b'.text\0\0\0' + struct.pack('<IIIIIIHHI', len(section), va, len(section), raw, 0, 0, 0, 0, 0x60000020)
    head = b'MZ' + b'\0' * 58 + struct.pack('<I', 0x40) + b'PE\0\0' + coff + opt + sect
    return head + b'\0' * (raw - len(head)) + section


class MvidParser(unittest.TestCase):
    def test_layouts(self):
        for magic in (0x10B, 0x20B):
            for heaps in (0, 1, 2, 3, 0x42):
                with self.subTest(magic=magic, heaps=heaps):
                    self.assertEqual(pe_mvid(build_pe(magic, heaps)), str(MVID))

    def test_index_selects_guid(self):
        self.assertEqual(pe_mvid(build_pe(index=1)), str(OTHER))

    def test_rejections(self):
        good = build_pe()
        cases = {
            'not-mz': b'ZM' + good[2:],
            'truncated': good[:len(good) - 40],
            'unmanaged': build_pe(managed=False),
            'bad-signature': build_pe(signature=0x12345678),
            'zero-index': build_pe(index=0),
            'index-past-heap': build_pe(index=3),
            'empty': b'',
        }
        for name, data in cases.items():
            with self.subTest(name=name):
                with self.assertRaises(ValueError):
                    pe_mvid(data)


PID, NONCE = 4242, 'a' * 32
UTIL_DLL = 'C:\\Windows\\Microsoft.Net\\assembly\\GAC_MSIL\\Microsoft.PowerShell.Commands.Utility\\v4.0_3.0.0.0__31bf3856ad364e35\\Microsoft.PowerShell.Commands.Utility.dll'
UTIL_PSD1 = 'C:\\Windows\\System32\\WindowsPowerShell\\v1.0\\Modules\\Microsoft.PowerShell.Utility\\Microsoft.PowerShell.Utility.psd1'
SMA_DLL = 'C:\\Windows\\Microsoft.Net\\assembly\\GAC_MSIL\\System.Management.Automation\\v4.0_3.0.0.0__31bf3856ad364e35\\System.Management.Automation.dll'
H_UTIL, H_PSD1, H_SMA = 'c826d6d9' + '0' * 56, 'c09df190' + '0' * 56, '98c8ee3d' + '0' * 56
M_UTIL, M_SMA = str(uuid.UUID(int=1)), str(uuid.UUID(int=2))


def fixture():
    receipt = dict(mode='pair-json-u', setup='Trusted', pid=PID, nonce=NONCE, image_version='20261213.340.1')
    stages = ['entered', 'trusted-setup-complete', 'before-json-execution', 'after-json-execution',
              'use-identity-recorded', 'complete']
    raw = [dict(stage=s, pid=PID, nonce=NONCE, qpc=(i + 1) * 100) for i, s in enumerate(stages)]
    base = dict(pid=PID, nonce=NONCE, stage='after-json-execution', qpc=450, qpf=10000000)
    util = dict(public_key_token='31bf3856ad364e35', dynamic='false', gac='true', location=UTIL_DLL,
                loaded_mvid=M_UTIL, file_mvid=M_UTIL, file_sha256=H_UTIL,
                full_name='Microsoft.PowerShell.Commands.Utility, Version=3.0.0.0')
    records = [
        dict(base, kind='command', name='ConvertTo-Json', command_type='Cmdlet',
             implementing_type='Microsoft.PowerShell.Commands.ConvertToJsonCommand',
             module_name='Microsoft.PowerShell.Utility', module_path=UTIL_PSD1, module_sha256=H_PSD1, **util),
        dict(base, kind='loaded-assembly', used_by_command='true', **util),
        dict(base, kind='loaded-assembly', used_by_command='false', public_key_token='31bf3856ad364e35',
             dynamic='false', gac='true', location=SMA_DLL, loaded_mvid=M_SMA, file_mvid=M_SMA,
             file_sha256=H_SMA, full_name='System.Management.Automation, Version=3.0.0.0'),
        dict(base, kind='loaded-assembly', used_by_command='false', public_key_token='', dynamic='true',
             gac='false', location='', loaded_mvid=str(uuid.UUID(int=3)),
             full_name='Anonymously Hosted DynamicMethods Assembly, Version=0.0.0.0, Culture=neutral, PublicKeyToken=null'),
    ]
    pins = [dict(label='Microsoft.PowerShell.Utility', path=UTIL_PSD1, sha256=H_PSD1, pid=PID, nonce=NONCE),
            dict(label='ConvertTo-Json-implementation-assembly', path=UTIL_DLL, sha256=H_UTIL, pid=PID, nonce=NONCE)]
    return receipt, raw, records, pins


def anchor_set():
    return dict(image_version='20261213.340.1', entries=[
        dict(path=UTIL_DLL, sha256=H_UTIL, mvid=M_UTIL), dict(path=SMA_DLL, sha256=H_SMA, mvid=M_SMA),
        dict(path=UTIL_PSD1, sha256=H_PSD1, mvid='')])


def signature_set():
    signer = 'CN=Microsoft Windows, O=Microsoft Corporation, L=Redmond, S=Washington, C=US'
    return [dict(path=p, sha256=h, status='Valid', signer=signer)
            for p, h in ((UTIL_DLL, H_UTIL), (SMA_DLL, H_SMA), (UTIL_PSD1, H_PSD1))]


class UseBoundEvaluation(unittest.TestCase):
    def test_clean_case_is_use_bound_but_unresolved_without_anchor(self):
        receipt, raw, records, pins = fixture()
        result = evaluate(records, receipt, raw, pins)
        self.assertEqual(result['issues'], [])
        self.assertEqual(result['trust'], 'use-bound-unanchored')
        self.assertFalse(result['resolved'])
        self.assertEqual(len(result['used_files']), 3)

    def test_anchored_outcomes_resolve(self):
        receipt, raw, records, pins = fixture()
        self.assertEqual(evaluate(records, receipt, raw, pins, anchors=anchor_set())['trust'], 'review-anchored')
        self.assertEqual(evaluate(records, receipt, raw, pins, signatures=signature_set())['trust'], 'signature-anchored')

    def test_vetoes(self):
        def drop_stage(raw, name):
            raw[:] = [r for r in raw if r['stage'] != name]
        mutations = {
            'foreign-pid': lambda rc, raw, rec, p, a, s: rec[0].update(pid=1),
            'replayed-nonce': lambda rc, raw, rec, p, a, s: rec[1].update(nonce='b' * 32),
            'recorded-before-use': lambda rc, raw, rec, p, a, s: rec[0].update(qpc=350),
            'recorded-after-marker': lambda rc, raw, rec, p, a, s: rec[2].update(qpc=550),
            'no-marker': lambda rc, raw, rec, p, a, s: drop_stage(raw, 'use-identity-recorded'),
            'workload-not-completed': lambda rc, raw, rec, p, a, s: drop_stage(raw, 'after-json-execution'),
            'not-complete': lambda rc, raw, rec, p, a, s: raw.pop(),
            'mvid-mismatch': lambda rc, raw, rec, p, a, s: rec[0].update(file_mvid=M_SMA),
            'mvid-unparseable': lambda rc, raw, rec, p, a, s: rec[2].update(file_mvid='unparseable'),
            'hash-unreadable': lambda rc, raw, rec, p, a, s: rec[2].update(file_sha256='unreadable'),
            'module-unreadable': lambda rc, raw, rec, p, a, s: rec[0].update(module_sha256='unreadable'),
            'two-identities': lambda rc, raw, rec, p, a, s: rec[1].update(file_sha256='f' * 64),
            'pin-differs': lambda rc, raw, rec, p, a, s: p[1].update(sha256='e' * 64),
            'pin-foreign': lambda rc, raw, rec, p, a, s: p[0].update(pid=1),
            'wrong-implementation': lambda rc, raw, rec, p, a, s: rec[0].update(implementing_type='Evil.Json'),
            'wrong-module': lambda rc, raw, rec, p, a, s: rec[0].update(module_name='Evil'),
            'missing-command': lambda rc, raw, rec, p, a, s: rec.pop(0),
            'foreign-token': lambda rc, raw, rec, p, a, s: rec[2].update(public_key_token='0123456789abcdef'),
            'outside-roots': lambda rc, raw, rec, p, a, s: rec[2].update(location='C:\\Users\\runner\\SMA.dll'),
            'module-outside-roots': lambda rc, raw, rec, p, a, s: rec[0].update(module_path='C:\\Temp\\U.psd1'),
            'unknown-dynamic': lambda rc, raw, rec, p, a, s: rec[3].update(full_name='Injected, Version=1.0.0.0'),
            'in-memory-unexplained': lambda rc, raw, rec, p, a, s: rec.append(dict(
                rec[2], location='', file_sha256='', file_mvid='', defined_types='Evil', full_name='Evil')),
            'unknown-kind': lambda rc, raw, rec, p, a, s: rec[3].update(kind='other'),
            'no-records': lambda rc, raw, rec, p, a, s: rec.clear(),
            'unsupported-mode': lambda rc, raw, rec, p, a, s: rc.update(mode='raw'),
            'anchor-mismatch': lambda rc, raw, rec, p, a, s: a['entries'][0].update(sha256='d' * 64),
            'anchor-mvid-mismatch': lambda rc, raw, rec, p, a, s: a['entries'][1].update(mvid=M_UTIL),
            'anchor-missing-entry': lambda rc, raw, rec, p, a, s: a['entries'].pop(),
            'anchor-other-image': lambda rc, raw, rec, p, a, s: a.update(image_version='20260101.1.1'),
        }
        sig_mutations = {
            'signature-invalid': lambda s: s[0].update(status='HashMismatch'),
            'signature-other-bytes': lambda s: s[1].update(sha256='c' * 64),
            'signature-untrusted-signer': lambda s: s[2].update(signer='CN=Someone'),
            'signature-missing': lambda s: s.pop(),
        }
        for name, mutate in mutations.items():
            with self.subTest(name=name):
                receipt, raw, records, pins = fixture()
                anchors = anchor_set()
                mutate(receipt, raw, records, pins, anchors, None)
                result = evaluate(records, receipt, raw, pins, anchors=anchors)
                self.assertEqual(result['trust'], 'vetoed', result)
                self.assertFalse(result['resolved'])
        for name, mutate in sig_mutations.items():
            with self.subTest(name=name):
                receipt, raw, records, pins = fixture()
                signatures = signature_set()
                mutate(signatures)
                result = evaluate(records, receipt, raw, pins, signatures=signatures)
                self.assertEqual(result['trust'], 'vetoed', result)

    def test_compiled_assembly_allowed_only_for_compile_workloads(self):
        receipt, raw, records, pins = fixture()
        compiled = dict(records[2], location='', file_sha256='', file_mvid='', defined_types='PairedTiny',
                        full_name='abc123, Version=0.0.0.0')
        self.assertEqual(evaluate(records + [compiled], receipt, raw, pins)['trust'], 'vetoed')
        receipt['mode'] = 'pair-compile-u'
        for row in raw:
            row['stage'] = row['stage'].replace('json-execution', 'compile-execution')
        for rec in records:
            if rec['kind'] == 'command':
                rec.update(name='Add-Type', implementing_type='Microsoft.PowerShell.Commands.AddTypeCommand')
        self.assertEqual(evaluate(records + [compiled], receipt, raw, pins)['issues'], [])
        self.assertEqual(evaluate(records + [compiled, compiled], receipt, raw, pins)['trust'], 'vetoed')

    def test_binding_pin_cross_check(self):
        receipt, raw, records, pins = fixture()
        used = evaluate(records, receipt, raw, pins)['used_files']
        self.assertEqual(cross_check_pins(pins, used), [])
        self.assertTrue(cross_check_pins([dict(pins[0], sha256='9' * 64)], used))
        self.assertTrue(cross_check_pins([dict(pins[0], path='C:\\other.psd1')], used))

    def test_anchor_file_requires_pinned_digest(self):
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / 'anchors.json'
            path.write_text(json.dumps(anchor_set()))
            digest = hashlib.sha256(path.read_bytes()).hexdigest()
            self.assertEqual(load_anchors(path, digest)['image_version'], '20261213.340.1')
            for bad in ('', 'z' * 64, '0' * 64):
                with self.assertRaises(ValueError):
                    load_anchors(path, bad)


# Local macOS pwsh 7 host only. Its closure differs from Windows PowerShell 5.1: ConvertTo-Json
# uses Newtonsoft.Json (30ad4fe6b2a6aeed) and an unsigned Microsoft.Management.Infrastructure
# stub (empty token) is loaded. The production token set stays MICROSOFT_TOKENS.
LOCAL_TOKENS = frozenset({'31bf3856ad364e35', 'b03f5f7f11d50a3a', 'cc7b13ffcd2ddd51', '7cec85d7bea7798e',
                          'b77a5c561934e089', '30ad4fe6b2a6aeed', ''})


@unittest.skipUnless(shutil.which('pwsh'), 'pwsh not available')
class RealUseWithPwsh(unittest.TestCase):
    """Compile UseIdentity.cs (C# 5), run real cmdlets, and audit what was actually used."""

    def test_recorder_binds_used_assemblies(self):
        with tempfile.TemporaryDirectory() as temp:
            out = Path(temp) / 'use-identities.jsonl'
            raw = Path(temp) / 'raw.jsonl'
            script = Path(temp) / 'use.ps1'
            script.write_text(r'''
param([string]$Source,[string]$Out,[string]$Raw)
$ErrorActionPreference='Stop'
function Raw([string]$s){[IO.File]::AppendAllText($Raw,'{"stage":"'+$s+'","pid":'+$PID+',"nonce":"'+('a'*32)+'","qpc":'+[Diagnostics.Stopwatch]::GetTimestamp()+'}'+"`n")}
Add-Type -Path $Source -ReferencedAssemblies System.Linq.Expressions,System.Collections,System.Security.Cryptography,System.Runtime,System.Text.Encoding.Extensions -CompilerOptions '-langversion:5','-nowarn:SYSLIB0005'
[UseIdentity]::Install($ExecutionContext.InvokeCommand)
Raw 'entered'
Raw 'before-json-execution'
$actual=@{answer=17}|ConvertTo-Json -Compress
Raw 'after-json-execution'
if($actual -ne '{"answer":17}'){throw 'bad json'}
$n=[UseIdentity]::Write($Out,$PID,('a'*32),'after-json-execution')
Raw 'use-identity-recorded'
Raw 'complete'
[UseIdentity]::Release()
"$PID|$PSHOME|$n|$([Runtime.InteropServices.RuntimeEnvironment]::GetRuntimeDirectory())"
''')
            proc = subprocess.run(['pwsh', '-NoProfile', '-NonInteractive', '-File', str(script),
                                   '-Source', str(HERE / 'UseIdentity.cs'), '-Out', str(out), '-Raw', str(raw)],
                                  capture_output=True, text=True, timeout=120)
            self.assertEqual(proc.returncode, 0, proc.stderr)
            pid, pshome, count, runtime = proc.stdout.strip().splitlines()[-1].split('|')
            roots = (pshome + os.sep, runtime)
            records = [json.loads(line) for line in out.read_text().splitlines() if line]
            rows = [json.loads(line) for line in raw.read_text().splitlines() if line]
            self.assertEqual(len(records), int(count))
            command = [r for r in records if r['kind'] == 'command' and r['name'] == 'ConvertTo-Json']
            self.assertEqual(len(command), 1)
            # Independent check: Python parses MVID and hash of each used file itself.
            for rec in records:
                if rec.get('location'):
                    data = Path(rec['location']).read_bytes()
                    self.assertEqual(rec['file_sha256'], hashlib.sha256(data).hexdigest(), rec['location'])
                    self.assertEqual(rec['file_mvid'], pe_mvid(data), rec['location'])
                    self.assertEqual(rec['loaded_mvid'], rec['file_mvid'], rec['location'])
            receipt = dict(mode='pair-json-u', pid=int(pid), nonce='a' * 32)
            dynamic = {r['full_name'] for r in records if r.get('dynamic') == 'true'}
            result = evaluate(records, receipt, rows, roots=roots,
                              tokens=LOCAL_TOKENS,
                              harness_types={'UseIdentity'}, runtime_dynamic=dynamic)
            self.assertEqual(result['issues'], [])
            self.assertEqual(result['trust'], 'use-bound-unanchored')
            used = [p for p in result['used_files'] if p.endswith('microsoft.powershell.commands.utility.dll')]
            self.assertEqual(len(used), 1)
            # Tampering with the recorded MVID of the used assembly must veto.
            bad = copy.deepcopy(records)
            for rec in bad:
                if rec['kind'] == 'command':
                    rec['loaded_mvid'] = str(uuid.UUID(int=7))
            self.assertEqual(evaluate(bad, receipt, rows, roots=roots, harness_types={'UseIdentity'},
                                      runtime_dynamic=dynamic, tokens=LOCAL_TOKENS)['trust'], 'vetoed')


if __name__ == '__main__':
    unittest.main()

"""Use-bound dependency identity audit (item 492). Supplemental and non-binding.

It never changes the 51 binding verdicts. It decides only whether bootstrap dependency
identity is resolved for the dependencies a fresh process actually used.

Input is use-identities.jsonl from UseIdentity.cs. The records are written after the
workload ran and validated, from the CommandInfo objects the engine resolved for execution.
Trust outcomes:
  vetoed               any integrity, binding or anchor defect
  use-bound-unanchored use is bound to exact bytes (hash + MVID) but origin is unapproved
  review-anchored      every used file matches a reviewed, digest-pinned anchor set
  signature-anchored   every used file has a valid parent-side signature record whose
                       hash equals the use-bound hash
Bootstrap trust counts as resolved only for the two *-anchored outcomes.
"""
import hashlib
import json
import re
import struct
import uuid

HEX64 = re.compile(r'^[0-9a-f]{64}$')
GUID = re.compile(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$')
MICROSOFT_TOKENS = frozenset({'31bf3856ad364e35', 'b77a5c561934e089', 'b03f5f7f11d50a3a', 'cc7b13ffcd2ddd51'})
WINDOWS_ROOTS = ('c:\\windows\\microsoft.net\\assembly\\', 'c:\\windows\\microsoft.net\\framework64\\',
                 'c:\\windows\\system32\\windowspowershell\\v1.0\\')
# workload prefix -> (command, implementing type, module) that the workload must have used
EXPECTED_USE = {
    'pair-json': ('ConvertTo-Json', 'Microsoft.PowerShell.Commands.ConvertToJsonCommand', 'Microsoft.PowerShell.Utility'),
    'pair-path': ('Join-Path', 'Microsoft.PowerShell.Commands.JoinPathCommand', 'Microsoft.PowerShell.Management'),
    'pair-compile': ('Add-Type', 'Microsoft.PowerShell.Commands.AddTypeCommand', 'Microsoft.PowerShell.Utility'),
    'compile-tiny': ('Add-Type', 'Microsoft.PowerShell.Commands.AddTypeCommand', 'Microsoft.PowerShell.Utility'),
}
COMPILED_TYPES = {'pair-compile': 'PairedTiny', 'compile-tiny': 'TinyProbe'}
STAGE = {'pair-json': 'json-execution', 'pair-path': 'path-execution', 'pair-compile': 'compile-execution',
         'compile-tiny': 'tiny-compile'}
# Runtime-generated assemblies have no file to hash; only these names are tolerated.
RUNTIME_DYNAMIC = frozenset({'Anonymously Hosted DynamicMethods Assembly, Version=0.0.0.0, Culture=neutral, PublicKeyToken=null'})
SIGNERS = frozenset({'CN=Microsoft Windows, O=Microsoft Corporation, L=Redmond, S=Washington, C=US',
                     'CN=Microsoft Corporation, O=Microsoft Corporation, L=Redmond, S=Washington, C=US'})


def pe_mvid(data):
    """Return the metadata MVID of a managed PE image (ECMA-335 II.24), or raise ValueError."""
    def need(at, n):
        if at < 0 or at + n > len(data):
            raise ValueError('truncated')
    def u8(at):
        need(at, 1)
        return data[at]
    def u16(at):
        need(at, 2)
        return struct.unpack_from('<H', data, at)[0]
    def u32(at):
        need(at, 4)
        return struct.unpack_from('<I', data, at)[0]
    if u16(0) != 0x5A4D:
        raise ValueError('not MZ')
    pe = u32(0x3C)
    if u32(pe) != 0x4550:
        raise ValueError('not PE')
    coff = pe + 4
    sections, opt_size, opt = u16(coff + 2), u16(coff + 16), coff + 20
    magic = u16(opt)
    if magic not in (0x10B, 0x20B):
        raise ValueError('bad optional header')
    dirs = opt + (96 if magic == 0x10B else 112)
    if u32(dirs - 4) < 15:
        raise ValueError('no CLI directory')
    cli_rva = u32(dirs + 14 * 8)
    if cli_rva == 0:
        raise ValueError('not managed')
    table = opt + opt_size

    def offset(rva):
        for i in range(sections):
            s = table + 40 * i
            vsize, va, raw_size, raw = u32(s + 8), u32(s + 12), u32(s + 16), u32(s + 20)
            if va <= rva < va + max(vsize, raw_size):
                o = raw + (rva - va)
                if o >= len(data):
                    break
                return o
        raise ValueError('unmapped RVA')
    md = offset(u32(offset(cli_rva) + 8))
    if u32(md) != 0x424A5342:
        raise ValueError('bad metadata signature')
    p = md + 16 + u32(md + 12)
    count = u16(p + 2)
    p += 4
    tilde = guid = None
    guid_size = 0
    for _ in range(count):
        off, size = u32(p), u32(p + 4)
        p += 8
        start = p
        while u8(p) != 0:
            p += 1
        name = bytes(data[start:p]).decode('ascii')
        p = (p + 4) & ~3
        if name in ('#~', '#-'):
            tilde = md + off
        elif name == '#GUID':
            guid, guid_size = md + off, size
    if tilde is None or guid is None:
        raise ValueError('missing stream')
    heaps = u8(tilde + 6)
    valid = u32(tilde + 8) | (u32(tilde + 12) << 32)
    if not valid & 1:
        raise ValueError('no Module table')
    row = tilde + 24 + 4 * bin(valid).count('1') + (4 if heaps & 0x40 else 0)
    at = row + 2 + (4 if heaps & 1 else 2)
    index = u32(at) if heaps & 2 else u16(at)
    if index == 0 or index * 16 > guid_size:
        raise ValueError('bad MVID index')
    g = guid + (index - 1) * 16
    need(g, 16)
    return str(uuid.UUID(bytes_le=bytes(data[g:g + 16])))


def file_identity(path):
    """Hash and MVID from one read, as the reviewed anchor builder would record them."""
    with open(path, 'rb') as handle:
        data = handle.read()
    return dict(sha256=hashlib.sha256(data).hexdigest(), mvid=pe_mvid(data))


def workload_of(mode):
    for prefix in EXPECTED_USE:
        if mode.startswith(prefix):
            return prefix
    return None


def _norm(path):
    return (path or '').replace('/', '\\').lower()


def evaluate(records, receipt, raw_rows, pins=(), anchors=None, signatures=None,
             roots=WINDOWS_ROOTS, tokens=MICROSOFT_TOKENS, signers=SIGNERS,
             harness_sha256=frozenset(), harness_types=frozenset(), runtime_dynamic=RUNTIME_DYNAMIC):
    """Audit one supplemental case. Returns dict(trust, resolved, issues, used_files)."""
    issues = []
    workload = workload_of(receipt.get('mode', ''))
    if workload is None:
        return dict(trust='vetoed', resolved=False, issues=['no use-bound workload for mode'], used_files={}, harness=[])
    stage = STAGE[workload]
    stages = [row.get('stage') for row in raw_rows]
    clocks = {row.get('stage'): row.get('qpc') for row in raw_rows}
    marker = 'use-identity-recorded'
    ordered = (bool(stages) and stages[-1] == 'complete' and 'after-' + stage in stages and marker in stages
               and stages.index('after-' + stage) < stages.index(marker) < len(stages) - 1)
    if not ordered:
        issues.append('identity not recorded between workload completion and complete')
    after, done = clocks.get('after-' + stage), clocks.get(marker)
    if not records:
        issues.append('no identity records')
    used_files = {}

    harness = []

    def located(rec, label):
        location = rec.get('location', '')
        if rec.get('dynamic') == 'true':
            if rec.get('full_name') not in runtime_dynamic:
                issues.append('%s: unexpected dynamic assembly' % label)
            return
        if not location:
            return
        if rec.get('file_sha256') in harness_sha256:
            # Harness-owned helper (parent-hash-checked before load); not a bootstrap dependency.
            if rec.get('loaded_mvid', '').lower() != rec.get('file_mvid', '').lower():
                issues.append('%s: harness MVID does not match hashed bytes' % label)
            harness.append(location)
            return
        if not _norm(location).startswith(tuple(_norm(r) for r in roots)):
            issues.append('%s: location outside system roots' % label)
        if rec.get('public_key_token') not in tokens:
            issues.append('%s: unexpected public key token' % label)
        sha, loaded, parsed = rec.get('file_sha256', ''), rec.get('loaded_mvid', '').lower(), rec.get('file_mvid', '').lower()
        if not HEX64.match(sha):
            issues.append('%s: file hash unavailable' % label)
        if not GUID.match(loaded) or loaded != parsed:
            issues.append('%s: loaded MVID does not match hashed bytes' % label)
        previous = used_files.setdefault(_norm(location), dict(path=location, sha256=sha, mvid=parsed))
        if previous['sha256'] != sha or previous['mvid'] != parsed:
            issues.append('%s: one path with two identities' % label)

    expected = EXPECTED_USE[workload]
    seen_command = False
    in_memory = []
    for index, rec in enumerate(records):
        label = '%s[%d]' % (rec.get('kind'), index)
        if rec.get('pid') != receipt.get('pid') or rec.get('nonce') != receipt.get('nonce'):
            issues.append('%s: foreign owner' % label)
        if not isinstance(rec.get('qpc'), int) or after is None or done is None or not after < rec['qpc'] < done:
            issues.append('%s: not recorded after use' % label)
        if rec.get('kind') == 'command':
            if rec.get('name') == expected[0]:
                seen_command = True
                if rec.get('implementing_type') != expected[1] or rec.get('module_name') != expected[2]:
                    issues.append('%s: unexpected implementation' % label)
            if rec.get('module_path'):
                module_sha = rec.get('module_sha256', '')
                if not HEX64.match(module_sha):
                    issues.append('%s: module hash unavailable' % label)
                else:
                    used_files.setdefault(_norm(rec['module_path']), dict(path=rec['module_path'], sha256=module_sha, mvid=''))
                    if not _norm(rec['module_path']).startswith(tuple(_norm(r) for r in roots)):
                        issues.append('%s: module outside system roots' % label)
            located(rec, label)
        elif rec.get('kind') == 'loaded-assembly':
            if not rec.get('location') and rec.get('dynamic') != 'true':
                if rec.get('defined_types') not in harness_types:
                    in_memory.append(rec)
            else:
                located(rec, label)
        else:
            issues.append('%s: unknown record kind' % label)
    if not seen_command:
        issues.append('used command %s not recorded' % expected[0])
    allowed = COMPILED_TYPES.get(workload)
    for rec in in_memory:
        if allowed is None or rec.get('defined_types') != allowed:
            issues.append('unexplained in-memory assembly %s' % rec.get('full_name', '?'))
    if allowed is not None and len(in_memory) > 1:
        issues.append('more than one in-memory assembly')
    for pin in pins:
        observed = used_files.get(_norm(pin.get('path')))
        if pin.get('pid') != receipt.get('pid') or pin.get('nonce') != receipt.get('nonce'):
            issues.append('pin %s: foreign owner' % pin.get('label'))
        elif observed is not None and observed['sha256'] != pin.get('sha256'):
            issues.append('pin %s: pre-use hash differs from use-bound hash' % pin.get('label'))

    trust = 'use-bound-unanchored'
    if signatures is not None:
        by_path = {_norm(s.get('path')): s for s in signatures}
        for key, ident in used_files.items():
            sig = by_path.get(key)
            if sig is None:
                issues.append('no signature record for %s' % ident['path'])
            elif sig.get('status') != 'Valid' or sig.get('signer') not in signers:
                issues.append('invalid signature for %s' % ident['path'])
            elif sig.get('sha256') != ident['sha256']:
                issues.append('signature covers other bytes for %s' % ident['path'])
        trust = 'signature-anchored'
    elif anchors is not None:
        entries = {_norm(e.get('path')): e for e in anchors.get('entries', [])}
        if anchors.get('image_version') != receipt.get('image_version'):
            issues.append('anchor set is for another image')
        for key, ident in used_files.items():
            entry = entries.get(key)
            if entry is None:
                issues.append('no anchor for %s' % ident['path'])
            elif entry.get('sha256') != ident['sha256'] or (entry.get('mvid') or '') != (ident['mvid'] or ''):
                issues.append('anchor mismatch for %s' % ident['path'])
        trust = 'review-anchored'
    if issues:
        trust = 'vetoed'
    return dict(trust=trust, resolved=trust in ('review-anchored', 'signature-anchored'),
                issues=issues, used_files=used_files, harness=harness)


def load_anchors(path, expected_sha256):
    """Anchors are accepted only when their file digest matches a reviewed, pinned value."""
    with open(path, 'rb') as handle:
        data = handle.read()
    if not HEX64.match(expected_sha256 or '') or hashlib.sha256(data).hexdigest() != expected_sha256:
        raise ValueError('anchor digest mismatch')
    return json.loads(data.decode('utf-8'))


def cross_check_pins(binding_pins, used_files):
    """Binding Trusted cases pin paths before use. Each must equal the use-bound identity."""
    issues = []
    for pin in binding_pins:
        observed = used_files.get(_norm(pin.get('path')))
        if observed is None:
            issues.append('binding pin %s has no use-bound counterpart' % pin.get('label'))
        elif observed['sha256'] != pin.get('sha256'):
            issues.append('binding pin %s differs from use-bound hash' % pin.get('label'))
    return issues

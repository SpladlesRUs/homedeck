# Independent v9 phase1 source review

Verdict: ACCEPTED PHASE1 SOURCE for a separately assigned fresh Windows managed-only validation. No Windows compiler, Framework serializer, remoting domain, native API, target process fixture, owner/device, publication or product action occurred in this review. Source acceptance does not establish that the next compilation or serialization test will pass. Native mapping and runtime remain refused.

Verified report SHA256 `cbe3da25e679269ae9a03f48f3787cc4232bd039f1d9c0d93dffb3ac0b9800d9`; source ZIP `592006ee6cdf467b5dd585d711496b08b48b9c6c2f9464ae3a2573566ef3f7f7`; manifest `a7d6f5e498494be82dc2bafd427357f60d5366d015892bf454852b37cb179ba7`; diff `a1ecda5865f71e81e9c9d51cee6d486f6cfd84963d334ed2df1958717c4965ad` and external SEAL. Independently checked all 1,362 payload hashes/sizes/read-only modes and all 1,363 unique archive member bytes/CRC. Independently regenerated the complete diff and reversed it to exactly restore all 136 prior source/contract files. All sealed hashes/modes remained unchanged after controls.

## Exact correction

Removing exactly the named disable/restore SYSLIB0011 lines from v8 Constructor.Serialization.cs produces v9 bytes exactly. The old hash is `c17d9c9cba4f37a6c4f5ad9f653b67a6c0d44cd20cc5fb522cb473855dbc57b2`; new hash is `459bb2cecc6f7bf7d4d84bcdc65df4bebb96b1ce8007c11346f1b8f0ae331ad8`. The actual Roslyn token replay independently produced identical 2,130 executable-token streams with hash `6d024c0631c95b83ebe848c8f3f03e280c08b15fabd8fdf2d259212e345ebe11`. FrameworkRoundTrip executable statements and assertions are unchanged, including real serialize/deserialize, retained primary and close causes, typed closure/retention evidence, private original-owner retention and exactly one disposal attempt.

The only execution-policy addition is the bound Local-Controls test compiler option function and splat. It admits only scalar strings by actual type, compares edition ordinally, returns exactly one option `-nowarn:SYSLIB0011` for Core, returns an empty Hashtable for Desktop, and throws for unsupported/malformed editions. The actual caller selects `$PSVersionTable.PSEdition` before its sole test assembly compilation. The AST-derived inert recorder shows Desktop omits CompilerOptions entirely, rather than passing a null or empty option value; Core supplies exactly the single known option. The actual Core declaration/control compilation separately exercises the Core branch. Desktop routing is still a model until Windows.

No IgnoreWarnings, broad nowarn, warning-as-error bypass, preference reset, changed toolchain, serializer skip or success fallback was added. All 19 current test assembly inputs are checked for named warning pragma duplicates. The retained Core no-option compilation actually failed on SYSLIB0011, honestly distinct from the old Windows invalid-number error. Inherited Core CS0672/SYSLIB0024 handling remains limited to remoting-model compilation and is not a Windows option.

## Protected sources and proof semantics

All 17 production declaration bytes, DTO/rollback/private-retention/cleanup code, 40 Context files, protected inputs/reference/native fixture scopes, both measured client suffixes and capture/domain sources remain exact to v8. Production declaration compilation remains option-free. Actual producer Case.Contract, Proof.Common, Phase1, Compile-CorrectedDeclarations and Guard-Metadata are byte-exact. Framework serializer evidence still must be actual typed true; missing/null/false/array/string and failed group evidence remain refused by the rehashed consumer controls.

Exactly one CALL-CONTRACTS entry changes for the Local-Controls caller hash. MatchedInputs changes only the authenticated table digest, preserving actual source-hashed per-call argument admission. The new manifest binds the correction; old DLLs, source reviews and receipts cannot bind it. Production source identity is unchanged but the next proof still needs fresh production and test outputs/runtime/domain/source bindings. Historical parent sourceAcceptance remains provenance, not a substitute for this new review.

## Independent local controls and history

Replayed against the read-only source with external physical scratch roots:

- 63 compatibility/token/actual-callsite model controls, including identical token hashes and explicit Desktop omission of CompilerOptions.
- 272 Local assertions, including all 26 actual managed constructor scenarios and 42 serialization/private-retention checks.
- 531 producer controls, including fully rehashed serializer/source/case negatives.
- 166 source parses and managed declaration checks.

All returned exit0 with empty stderr and typed true rows. Local FrameworkRoundTrip remains null; no actual Framework BinaryFormatter or remoting call ran. The other 908 suite identities are unchanged inherited v8 local results, not newly executed here or current Windows completion. Ten additional actual policy-function negatives rejected trailing/embedded NUL, zero-width aliases, whitespace/newline aliases, integer, character-array and object inputs before compilation.

Independent control outputs: `/private/tmp/m60-v9-review-jb3gc0rc`; identity/diff/inverse audit: `/private/tmp/m60-v9-identity-review.py`; extra policy probes: `/private/tmp/m60-v9-policy-negatives.ps1`. No sealed file was edited or made writable.

The complete v8 failure history remains retained: genuine run48595570895 stopped at the unsupported test pragma, production17 declaration compilation succeeded, constructors/Framework/later groups/proof were NOT_REACHED, and all four exits were1. The corresponding restore-line failure was never independently observed. New Core results do not recover old values, undo that attempt, prove Framework compatibility or resolve historical causes. Earlier v7 failure, original17/native4 and runtime limits remain unchanged.

## Exact next Windows requirements

Only after a separate assignment, use existing Windows Desktop PowerShell5.1 x64/.NET Framework/SMA/CodeDom, with no new toolchain or warning suppression:

```powershell
& '<v9-source>\producer\Capture-HostEntry.ps1' -RunAssignedValidation -ExpectedManifestSha256 'a7d6f5e498494be82dc2bafd427357f60d5366d015892bf454852b37cb179ba7' -MatchedInputsRoot '<fresh-complete-companion>' -HostCaptureRoot '<fresh-host-capture>' -CaptureRoot '<different-inner-capture>' -OutputRoot '<fresh-validation-output>'
```

Use the exact v9 ZIP above and unchanged companion ZIP `829eb4f77c0e952554f2360c7305b136f9c3d5da342a281b8471ec5619f941c9`/manifest `43be07d3da41c7c02d7ae2aa61300dfe3d7cfd54bea08a7a79d93070474cf58e`, including complete genuine matched builds. Require distinct fresh physical canonical roots and immutable before/after inventories. The Desktop test call must omit CompilerOptions; no Core flags or modern compiler substitution.

Require all ten actual cases, fresh 17-source production/test DLL/source/compiler/runtime/SMA bindings, all 1,180 managed identities, original57 parses, producer531, metadata guards, preassert constructor/error/closure/retention observations and actual FrameworkRoundTrip typed true. The 63 Core-only compatibility controls are local source evidence, not a Desktop execution claim. Require genuine calls/unloads, immediate and outer interpreter exits/stream closures plus wrapper/workflow records, and a complete conditional proof or honest partial failure with proof absent. Numeric csc exit remains unexposed unless actually captured. A compilation success cannot substitute for constructor or serialization success. One new failure stops without retry or normalization; no native15, owner continuation or runtime authority follows.

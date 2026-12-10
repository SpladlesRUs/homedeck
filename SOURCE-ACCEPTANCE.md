# Independent source review: preservation-observer-v4

Verdict: ACCEPTED SOURCE for separately assigned Windows semantic/NTFS validation. No source blocker found in the reviewed fixture-only correction. Native helper behavior and the original observer assertions still require actual Windows execution; no preservation proof is established here.

Reviewed REPORT.md SHA256: `8b9b40db5022f728b37d9b8b6475b1b7f72046e3a5221c0eba6f95eeef92e5b7`.
ZIP SHA256: `3de65b6b6e722ec872ce90336b7a910de65f35d8c23a1c65749ba3fc4a542a72`.
Manifest SHA256: `08c3d217cf828cd52349f7afb67782e0ad469b56a3e2af52ed4b225a3b92d594`.

## Actual v3 failure and narrow correction

Verified the original hosted artifact digest and history copies. All 16 original Windows attempts remain false, executions1/skippedfalse, with WriteAllText -> NotSupportedException -> FileIOPermission.EmulateFileIOPermissionChecks in their raw chains. Recorded substantive native assertion coverage is NOT_REACHED_FROM_COMMON_FIXTURE_PREFIX. The artifact contains no PRESERVATION-WINDOWS-VALIDATION.json. Its 144+418 managed passes and 16 setup failures remain separate outcomes.

The common fixture prefix writes ordinary files then a named-stream path through the managed string API. The retained two ordinary files, common stack and source order support attributing setup to that ADS path operation; no individual line-level invocation trace is claimed. The evidence does not establish absent ADS, unsupported NTFS, an observer-rights defect or a native preservation PASS. The 81 failed managed export reads do not become successful empty-stream observations.

The correction is a separate fixture-only assembly. CreateFileW opens actual `base:name:$DATA`; FileStream is constructed from the returned SafeFileHandle, not from an ADS path string. This avoids that managed path-parsing route while retaining actual NTFS streams. Microsoft documents named-stream syntax and handle-based FileStream overloads; actual Windows5.1 behavior remains pending. [Microsoft: file streams](https://learn.microsoft.com/en-us/windows/win32/fileio/file-streams), [FileStream handle constructors](https://learn.microsoft.com/en-us/dotnet/api/system.io.filestream.-ctor?view=netframework-4.8.1)

## API, handles, bytes and fixture confinement

Reviewed Native CreateFileW/SafeFileHandle, metadata/volume queries and DeleteFileW signatures. Writes request GENERIC_WRITE|FILE_READ_ATTRIBUTES with CREATE_NEW or TRUNCATE_EXISTING; reads request FILE_READ_DATA|FILE_READ_ATTRIBUTES with OPEN_EXISTING; metadata requests FILE_READ_ATTRIBUTES. Normal sharing is7. A single explicitly negative fixture handle uses share-none against the same existing ADS to require native32; it is disposed by that case. Windows stream sharing is per stream, consistent with testing the actual named stream rather than a different ordinary file.

The factory creates a GUID root under the allowed fresh evidence boundary, checks regular ancestry, actual NTFS named-stream support and retained root identity. Each operation rechecks active root/path ancestry, allowed relative base components and exact ordinal stream-name whitelist. It opens the existing ordinary container before the ADS and compares containing-file/stream/volume IDs. Missing base cannot fall through to creating an ordinary substitute. Paths/colon/device/reparse/outside-root inputs reject; this is not a general arbitrary-path writer.

Writer handles close before an independent native reopen/full readback and exact SequenceEqual comparison. WriteManaged requires fresh/truncated position/length, full observed write position/length and flush; ReadManaged requires initial position, bounded length, complete bytes and EOF/final-length agreement. Both use the 1 MiB fixture bound without truncation. Failure records do not publish verified setup; direct native API errors retain Win32 code and exception text. Native deletion first binds the existing named stream, invokes DeleteFileW on that ADS and requires subsequent native not-found; default bytes are separately asserted unchanged in applicable cases. Zero-length handling is tested in managed controls, not claimed as a separately executed native scenario.

All writer code remains confined to fresh owned synthetic fixtures; the owner driver neither imports the helper nor loads FixtureIo.dll. No privilege, SACL, policy, timestamp setter or cleanup is added. Metadata/path checks plus operations are not an atomic defense against a malicious concurrent namespace adversary, a limitation the fixture contract explicitly discloses.

## Original assertions, exports and conservative aggregation

FIXTURE-DERIVATION inventories the six actual ADS setup/mutation/deletion sites. Independently reversed every unique replacement and removed the explicit new export/finally wrapper: the complete v3 Windows test body is restored exactly. Original default-file writes, all 16 names/assertions, DACL/reparse/partial/identity/return logic and observer calls remain. Additional stack/position capture is diagnostic only.

The 12 helper cases are appropriate prerequisites: real file/directory ADS create/readback; duplicate create; overwrite and missing overwrite; delete; missing-base/no ordinary substitute; outside-root and alias rejection; reparse rejection; same-ADS exclusive32; missing-read error. They run once independently and retain raw expected errors. They do not substitute for the original 16 preservation cases, which run only after successful helper validation.

F-TestResult requires the exact 12 ordinal identities once, actual Boolean pass/skipped/scope/export fields, integer executions1 and present-null error. Setup-only status cannot satisfy P-TestControls for observer preservation. Failed/skipped/missing/extra/duplicate/malformed rows or incomplete export reject. Export uses the same native reader, retains exact bytes/hashes and records only native2/3 as per-stream not-present at export; other errors prohibit success. Reparse nodes are recorded without traversal. Ordinary exported byte blobs are explicitly diagnostics, not ADS substitutes.

Nested finally blocks retain journals/exports and dispose the helper root handle even on errors. Export/journal/control exceptions prevent proof emission; no retry, skip or success fallback is introduced. Proof records the new fixture source/DLL/control hashes in addition to existing observer provenance. A successful helper alone never constitutes observer PASS or genuine proof.

## Exact seals, diffs, inverse and history

Verified all 53 archive members, CRC, exact staged byte identity and complete manifest inventory. Independently regenerated the three changed-pre-existing-file diff and full added-source/document diff, and verified every exact inventory hash/size. Source/history bytes match the original reference files. The unchanged owner integration derivation still inverses to the exact accepted shared driver.

Production Preservation.cs, Preservation.Common.ps1, derived owner driver, original integration diff, accepted contract, original evidence schema and source/worker/runtime/gate bindings are byte-identical to v3. Original action, poll, deadline, seed, strict and restore assertions are unchanged. The new fixture schema binds exact12 name coverage/count/types without changing the original observer schema.

The historical Ordinal.Source.Controls.py remains an immutable v2/v3-specific audit and is not misrepresented as a v4 Windows-body identity test. The new Fixture.Source.Controls.py checks the explicit fixture-only boundary/inverse and passes. Old v3 setup failures remain historical failures with no proof, not upgraded observations.

## Actual local checks and remaining assignment

Ran 144 original managed controls, 418 name/proof controls and 67 new fixture-managed controls: all 629 passed. Parsed all ten PowerShell sources: zero errors. Separately compiled the exact observer/helper and fault-stream source locally only for managed methods; native factory and Windows APIs were not invoked. New controls exercise full/empty bytes, injected partial writes/reads, name/path guards and actual result predicate negatives with retained expected exceptions. Source boundary/inverse/schema audit passed.

Local output: `/var/folders/98/1cn3htrd6fqbntk5m_tmdh700000gp/T/independent-preservation-v4-067f109d60fc48c096b6c47afbe7914e`.
Also independently ran 26 direct/UTF8 JSON result-validator cases, covering all 12 NUL aliases, exact baseline, count/type/error/skipped/export/scope failures and combined negatives; all expected decisions matched and no setup document became observer PASS. Runner `/tmp/review-preservation-v4-fixture-result.ps1`; results `/var/folders/98/1cn3htrd6fqbntk5m_tmdh700000gp/T/independent-fixture-result-a0995030e23743fd8d9fd1ca134b6bc0/results.json`.

Next requires separate Windows PowerShell5.1 x64/local NTFS assignment: compile exact separate assemblies; run all managed checks, all 12 actual helper cases and all original16 observer cases; retain native codes/journals/ADS exports, compiler logs, case outcomes, source/DLL/control/manifest hashes and proof only on full success. No Windows native result is inferred from Mac compilation or these managed tests. Any new failure requires its own evidence/assessment, not ordinary-file fallback or waived assertions.

No packet/product edit, owner/Windows/native fixture/device execution, remote dispatch, publication or merge occurred. Accepted preservation contract, old placement/history, historical direct32/actual0 FAIL, actual ea0/e52 uncertainty and all product gates remain unchanged. This verdict grants no owner/device continuation or preservation PASS.

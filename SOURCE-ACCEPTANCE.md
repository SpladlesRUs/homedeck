# Independent source re-review: preservation-observer-v3

Verdict: ACCEPTED SOURCE for separately assigned Windows validation. Prior B1 is corrected; no further source blocker found within this revision's metadata-identity scope. This is not Windows semantic compilation, NTFS preservation evidence, owner-read authority or product acceptance.

Reviewed report SHA256: `e974f58cdd54e8cca1ec8524f1d0b5bdfff8d388d8adf05ef505d8800827b305`.
ZIP SHA256: `15f99117babbbffea01811980e470cc814ae0eeee0e7c7bff5b558fadb1ce91e`.
Manifest SHA256: `acf8c86497a2e7e12d9b1c485d6a5a4b72afc70f4e8232cbfa8bb4cc615b3dab`.
Revision diff SHA256: `aa6ff8fd0a5919bf07700f560f74ba9afe1567b2cf10d100e03696cd855b353d`.

## B1 closed: ordinal names and real aggregate decision

Actual P-TestControls now creates the expected HashSet with StringComparer.Ordinal, uses expected.Contains for each scalar name, rejects duplicate observed identities through a second ordinal set, and requires exact cardinality plus SetEquals. All 16 required literal names remain unchanged. Scope/pass/skipped/execution/error type/value guards are preserved. There is no normalization, trimming, character stripping or case folding.

Replayed the original independent 26-vector suite against v3: all 16 NUL-suffixed required names now reject, as do embedded NUL and U+200B suffix. Exact baseline accepts; ordinary unknown/duplicate/skipped/failed/error cases and explicit-failure/malformed-status combinations remain rejected. This closes the exact prior reproduction rather than merely changing its output hash.

A separate independent 23-vector suite used the actual P-TestProofBundle now called by Bootstrap before Add-Type. It first validated the actual sealed input root against its external manifest, then used real manifest/native-source/derived-driver hashes and an inert text token hash. Every control document was serialized through actual P-Write, read explicitly as UTF8, rehashed, and bound into correspondingly serialized proof metadata. All cases asserted ordinal name/codepoint preservation. Exact and reversed complete sets accepted; all 16 NUL substitutions, exact embedded-NUL and zero-width reproductions, all names aliased together, explicit-failure and malformed-status combinations rejected. Matching P-TestProofFields accepted separately in every case, demonstrating rejection was the identity decision rather than a stale hash. No Bootstrap/DLL loading was performed; the synthetic proof/token is not Windows validation evidence.

Independent scripts/results:

- `/tmp/review-preservation-v3-names.ps1`, `/tmp/independent-preservation-v3-name-results.json`.
- `/tmp/review-preservation-v3-roundtrip.ps1`, `/var/folders/98/1cn3htrd6fqbntk5m_tmdh700000gp/T/independent-preservation-v3-bundle-9263b3a2abbb4e5bacd4c9fcf6d64798/results.json`.

## Bounded inventory correction and schema

P-AssertInputs excludes only ordinal-exact MANIFEST.json, constructs actual source membership ordinally, and requires equal count and actualSet.SetEquals(expectedSeen). The previous linguistic exclusion and Compare-Object/Sort-Object equivalence are removed. Existing member path/type/hash/byte checks, including the corrected v2 grouping, remain. Actual controlled source fixtures cover complete baseline, extra zero-width/soft-hyphen manifest aliases, extra source alias and replaced source alias. A file ignored by linguistic comparison can no longer disappear from the actual set.

The correction is confined to source/proof/control identity; canonical Windows move-path comparisons remain the existing OrdinalIgnoreCase policy. Trusted native RestorePlan outputs and platform eligibility are not broadened into a new policy. P-TestProofFields remains byte-identical. P-TestProofBundle is a small conjunction of that guard and corrected P-TestControls, and the exact helper is called before any DLL load.

Proof/control decoding explicitly uses UTF8 to match existing P-Write. The round-trip tests assert actual ordinal codepoints, avoiding a legacy Windows decoding failure being mistaken for successful alias rejection. No raw byte/hash normalization or owner/native stream reader change occurs.

The schema now enumerates the exact 16 names and requires each once, with count16 and matching contains/minContains/maxContains constraints. Verified producer/helper/schema agreement and source audit. Full Schema-engine execution is not claimed; runtime enforcement is the actual ordinal predicate.

## Controls and external recorded output

Ran all 144 unchanged managed/evaluator/source-preflight controls and all 418 new name/proof/source controls: 562 passed, zero failures. Parsed all seven PowerShell scripts: zero errors. Source inverse/order/rights audit and ordinal source/schema audit both passed. Local output: `/var/folders/98/1cn3htrd6fqbntk5m_tmdh700000gp/T/independent-preservation-v3-98976481fe174b079c9facc93fee2e66`.

The 418 suite includes all 16 names with seven NUL/ignorable characters at prefix/embedded/suffix positions (336 substitutions), original reviewer cases, malformed/failed/combined rows and proof/member aliases, with direct and UTF8 JSON aggregate decisions and matching hashes. Inspected its implementation: wrappers preserve tested names, round-trip assertions compare ordinal strings, and the inert token is never loaded or supplied to Bootstrap. The sealed-root fallback is not used when the real MANIFEST exists.

Verified the claimed sealed-root output at `/Users/grokbot/orca/staging/homedeck/preservation-observer-v3-sealed-local/Name.Controls.json` has SHA256 `cb67ba03db0ac3218bef3606e50d5e58e72851351358b5025dd6279562c5e4bd`, 418 passing rows and false DLL-load/Bootstrap/native flags. The independent run against this same sealed root also passed all 418. No native Windows API or actual NTFS fixture was invoked; local C# compilation loaded only managed test methods.

## Exact revision, source/history and preserved integration

Verified all 26 payload members plus manifest, exact recursive/ZIP inventories, sizes/hashes, CRC and byte-identical archive contents. Reverified complete v1/v2 manifests, payloads and ZIP members without altering them. Regenerated the complete changed-pre-existing V2-TO-V3 diff byte-for-byte and checked the exact inventory of four changed pre-existing files, two added test sources and four added review documents. Added source is fully supplied and hash-bound in the manifest and exact inventory. The generated new manifest is externally pinned. Exact prior review identity matches `0876a6d46ad41eeaf185417c095f2b342c8ab6d86eee14e7e4e713ae9e38c5b0`.

Native Preservation.cs, derived driver, integration diff, derivation, accepted contract, original-driver reference, source bindings, original managed controls, fixture stream types, all Windows case bodies and placement plan are byte-identical to v2. Reverified all dependency hashes. Inversion still restores the exact accepted shared-v3 driver. Native SHA remains `464adb75a7bbca31d3ae2cd6fbc1edce541b96cd21fb03b8994da01fe6a87dfd`; derived SHA remains `39e29b6b8c533a16b02e04afe34c28e7ba0e4c24d05505705360672995d5fc8e`; integration diff remains `a4c958718797fc94570036a1fdd47fa109510477a2e8b7f2db4f383da767180d`.

Thus read-only rights/volume/object handles, complete stream hashing/bounds, accessible security, SACL=UNREAD_NOT_REQUESTED and timestamp limits remain as previously reviewed. Full supplemental verification is still after the independent profile/Run/environment/prior-trace restore attempts, with caught observation/write failure and outer handle disposal. Identity safety refusal retains originals at their known location rather than authorizing guessed moves. Path-based check/rename is still not a guarantee of continuous external namespace exclusion; no stronger race claim is introduced.

The accepted preservation contract, original actions/polls/deadlines, strict observer/Invoke/population/seed/fixture/gates, source/worker/runtime/M77Watch identities, old-placement retention and fresh-placement requirements are unchanged. V2's alias acceptance remains a historical defect rather than being rewritten as passed execution evidence.

## Remaining Windows prerequisites

Separately assigned Windows PowerShell5.1 x64/local NTFS validation must compile the exact sources, run all managed/source-identity controls and all 16 actual owned NTFS scenarios, and retain raw compiler/case errors, manifests/source/driver/DLL/control hashes and a genuine proof. Those native scenarios are unchanged and remain PENDING/NOT_RUN locally. The synthetic metadata tests cannot substitute for them.

Any later owner/device continuation requires a separate serial assignment, genuine complete proof and fresh bound kit/observer/run placement. Preserve the already placed old kit and all prior roots; do not reuse/delete them. No new owner waiver, elevation, SACL access, policy change or timestamp setter is needed or requested under the accepted contract.

No packet/product edit, native Windows or owner fixture/read, remote/device execution, launch, publication, reassignment or merge occurred; git workspace remained clean. Historical direct32/actual0 FAIL, earlier preservation/continuity failures, e52/ea0 uncertainty and frozen tips/history remain unchanged. No product acceptance or actual owner-data preservation result is inferred.

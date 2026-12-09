# M77 Ally follow-up: Remove and M60 timing

Original tested product: `3d42de2663b5c8b1e4244cdf0fc956fe26fb7fae`.
Baseline main: `a62aa91251c8af674c45ec9ff7144f514d8232a4`.
Evidence: remote dispatch `ctx_40781afaf1d6`, report
`C:/Users/trema/HomeDeckTest/M77-3d42de2/REPORT-3d42de2.md`.

## Remove

The owned Media Local detail Remove opened the correct confirmation. The
worker captured two settled dialog frames (1188 and 1759 ms), checked that
only Media Local remained and detail had closed, then sent one Enter. The
record remained and no game launched. That is outside the 450 ms detail echo
guard; shortening that guard would not explain or repair this attempt.

A focused widget regression reproduces the symptom: open detail Remove by
pointer, wait 500 ms, unfocus Shortcuts, send Enter once. Before the fix the
dialog remains. The root hardware handler excluded confirmation overlays,
and pointer/controller dialog entry did not arm the runner's existing native
Remove confirmation routing. Detail teardown also restored the tile launch
mirror before setting pending removal.

All Dart Remove entry points now arm the existing runner confirmation path;
detail sets pending removal before teardown. A focusless Enter reaches the
existing confirmation handler. Cancellation and confirmation retain existing
disarming, persistence and launch synchronization. Guard durations and native
launch/focus code are unchanged. Tests cover one settled Enter, persistence,
retaining the neighboring game, zero launches, and Windows arm/mirror/cancel
ordering. The Windows detail smoke additionally drives real Enter twice
(open dialog, then confirm) and checks persisted removal and unchanged launch
markers.

Fresh PR83 evidence (`ctx_185958b46b4d`, report
`C:/Users/trema/HomeDeckTest/M75-d220e07/evidence/REPORT-d220e07.md`)
is a separate case: Delete confirmation removed Git Release Notes from 52 to
51 records durably through relaunch; a later scan reimported it. Focus failed
independently: Native page 2 returned to page 1 without a focused game. This
does not retroactively establish persistence in the earlier M77 attempt.

Three additional widget regressions reproduce that stale deleted focus ID:
middle-of-page removal, final-item removal, and removal that eliminates the
last page. The shared confirmation completion now waits for persistence,
then focuses the next game at the old index (or the prior game at the end),
only if the same folder and removed focus are still active. Empty folders
clear the obsolete ID. Repeated confirmation cannot act during the write.
No folder reset is needed: the existing pager follows the surviving focus.
The Windows detail smoke also checks the adjacent surviving game's peer.

## M60: strict in-flight observation remains unresolved

At a 10 MHz clock, the two Ally observations were:

| Attempt | Invoke entry | Invoke return | First busy observation | Invoke duration | Busy after return |
| --- | --- | --- | --- | --- | --- |
| 1 | 413834423008 | 413834572416 | 413835273108 | 14.9408 ms | 70.0692 ms |
| 2 | 413902474822 | 413902584876 | 413903771345 | 11.0054 ms | 118.6469 ms |

Both fail the requested observation-during-Invoke gate. Both populated 55
apps in about 2.5 seconds via rescan without Epic fallback, with no cold/rest
or post-scan busy peer and zero hung probes. Those passes do not replace the
failed timing gate.

The complete `empty_rescan_uia_peer.{h,cpp}` and
`library_rescanning_uia_peer.{h,cpp}` files are byte-identical between baseline
main and the tested M77 tip. The existing design prepares busy during
GetPatternProvider, confirms it synchronously during Invoke, and holds it
while the asynchronous rescan request runs. No M77 patch changes that native
publication design. Identical source does not establish a runtime baseline
PASS or FAIL: this Mac worker has not run a matching native main experiment.
External observation timestamps also include UIA observer/RPC scheduling;
they do not alone establish when server publication occurred.

The historical DECISIONS evidence records `Invoke sawBusy +113ms` without
an Invoke-return timestamp. Existing Windows key and stress harnesses begin
their busy polling after Invoke returns. PR80's owner independently confirmed
its stress harness uses post-Invoke polling with the existing hold contract,
not strict synchronous observation; its native publication code is unchanged.
Those records preserve evidence of sawBusy around an invoked rescan, but
cannot prove the narrower in-flight gate. No Invoke padding, gate relaxation,
native publication change, or new runtime PASS is claimed here. A matched
baseline/main native experiment with concurrent observation remains necessary.

## Media evidence retained

The original Ally report passed settled actual A/B same-path pixels on panel,
Home, Library, detail, Search, Recents and Jump back in, plus hero/logo/icon,
Epic/Steam/local set/reset, 8K images, remembered folders, media menu/root help
and peers. This follow-up changes no media implementation. A future device
rerun must retain those mandatory settled visual checks; UIA/file evidence
alone is insufficient. Do not merge or claim complete Ally acceptance until
Remove and the unresolved M60 observation gate have been settled.

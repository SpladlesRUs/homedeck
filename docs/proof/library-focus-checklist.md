# Library focus ownership: handheld device checklist

Status: not run on a device; physical controller validation remains deferred
by the owner. This change was reproduced and checked on Orca Mac with widget
tests. No Ally access, release, or merge is part of this work.

Automated reproduction on base `ca89408`: the Back regression reported
`Expected: <0>, Actual: <1>` for the fake adapter's launch count. The fix's
focused Library paging tests pass, along with the collections, layout focus
restoration, and game detail regressions. Full-suite and CI results are
recorded on the pull request; `flutter analyze --no-fatal-infos` reports
only the seven existing informational notices in unchanged files.

Independent review of the first PR head found that the Add test incorrectly
expected a sheet on Windows; it now waits for the fake picker and asserts
one invocation there, with no folder opened and no game launched. Review
also reproduced an Alpha → Beta → Alpha collection switch where shared
games in identical cells kept an old callback alive. The new regression
fails on that head (`app-4` selected instead of `app-1`) and passes when the
interior lifetime includes its folder and grouping. It verifies that A
launches the restored game, then fresh accessibility focus and A deliberately
launch the other game, all through the fake adapter.

Review follow-up validation on Orca Mac: eight focused Library tests and
the full 722-test suite pass (five existing skips); analysis retains the
same seven informational notices. Temporarily combining Search #94 at
`55957b2ce1ac6691f4367aa0ede3eb973ea51afb` passes 58 focused tests and
744 full-suite tests (five skips), including the independent #98 fixtures.
The separate standalone #94 reproduction also passes all three controls:
no callback launches the first fake game, the stale callback leaves its
selection unchanged and launches that same game, and fresh focus launches
the shared fake game. Its old element is detached on return. Combined
analysis has the same seven infos. All temporary Search changes and review
fixtures were removed; no Search implementation is included in this fix.

The same-frame recheck on `1fb55bb` passed its no-callback and fresh-focus
controls but failed both stale-callback cases (before and after redraw):
expected `app-1`, actual `app-4`. Navigation now advances a focus generation
synchronously when tab, folder, grouping, or page changes, including
same-value restores. This rejects callbacks even if B then A reopens the
same folder before Flutter renders any root transition. Fresh callbacks
from the new rendered state remain valid.

Synchronous-generation validation: 13 focused Library tests and the full
727-test suite pass (five existing skips). Combining current Search #94 at
`10831792e2fcc2d303960aea4bccc5ddf60571d9` passes 43 focused tests and
757 full-suite tests (five skips), including the independent fast-reentry,
ordinary Search return, and standalone stale / no-callback / fresh controls.
Analysis of #98 and the combined source after removing external review
fixtures passes with the same seven existing infos. The temporary Search
patch and fixtures were removed and the remaining diff byte-compared with
the saved #98-only patch before committing.

Record the PR head SHA and executable SHA256 before a future authorized
device pass. Use a disposable profile and restore the existing profile and
autostart state afterward. Leave the M60 harness and its gates unchanged.
Use a local fixture library with at least 14 games in one folder; use a
harmless fixture executable to count launches.

### Native Enter cache regression (item 270 e6626)

The follow-up native contract also reproduces immediate UIA Back/Enter
before posted activation, and bare Down/Enter before Dart handles nudge:
both previously snapshotted the old 04 target. Invoke-time hints now cover
Library tab/open/back/next/previous, Search Open and Recents Open. Arrows
arm before posting nudge; boundary no-ops restore the current mirror before
acknowledgement. Each accepted input remains one action; pending navigation
routes Enter to Dart, and errors, unavailable channels, failed posts and
destroyed queued peers balance their hints without a timeout.

Run `python3 tool/tests/native_navigation_order_test.py` on the Mac to retain
the deterministic actual-method contract and pending Escape trace assertions.
It stubs Win32 posting/channel transport and launches nothing; it is not
proof of OS/Flutter timing and is not a Python prerequisite on the device.

Mac validation at the unchanged base `60b5eb1` reproduced five failing
native-target mirror cases without retaining/injecting stale callbacks:
Back left Game 04 cached at the root, and open did not mirror the first
game. The fix passes all five, 28 focused tests and 749 full-suite tests
(five existing skips), with the same seven informational analysis notices.
Windows native input/acknowledgement timing remains a CI/device evidence
requirement; these Mac widget results alone do not prove that timing.

Run `tool/windows_library_launch_focus_smoke.ps1` from the verified local
handoff with the matching release EXE. It creates 14 harmless counter
windows, isolates Start Menu discovery, preserves/restores the profile,
and never starts an installed game. Keep both source/helper files beside
the script. Retain its console output, `smoke-library-launch/focus-trace.txt`,
per-target start logs, failure screenshots and crash/probe results.

Counter exit/cleanup uses PIDs from this run's own logs and canonical Win32
long image paths, compared without case sensitivity. A process-name/raw
TEMP-prefix filter can miss a live counter under `RUNNER~1` aliases.
Require actual process exit before deleting fixture files. Unreadable live
images or cleanup failures remain failures, retain the fixture directory,
and must not skip profile/Run restoration. Keep every counter/dispatch,
probe and crash assertion; do not dismiss cleanup failures as a clean run.

- With no injected callbacks, open Native and Down to Fixture 04 Shared
  Pilot. Send Escape then Enter in one global sequence, without a poll or
  delay between them. Repeat with 1200 ms between the keys. Both reopen
  Native at Fixture 01 First Pilot with zero launches of every counter.
- Repeat with UIA Back/Open, and with Escape then UIA Open. After reopen,
  wait 1850 ms before one deliberate Enter. Only Fixture 01 increments
  once, not Fixture 04. The wait separates the deliberate press from the
  existing echo guards; it is not a fix or a delay before rapid reopen.
- Also obtain Back's Invoke pattern first, then Invoke and immediately
  send Enter with no root/state poll or delay. Native reopens at 01 with
  zero counters. Repeat Next/Enter from 01 without polling: only page-two
  item 10 launches once. Real global Down/Enter selects and launches only
  04; Down/Down/Enter only 07; boundary Up/Enter from 01 only 01. Every
  sequence contains exactly one deliberate Enter, no injected callback.
- Fresh Down to Fixture 04 followed by deliberate Enter must increment
  only 04 once. Reopen at 01, Next selects page-two item 10; deliberate
  Enter increments only 10. Previous returns to 01 and Enter launches 01
  once. Prev/Next preserve the current row when starting elsewhere.
- Compare `focus_mirror target=`, `focus_dismiss queued/acknowledged` and
  `focus_enter route=confirm|mirror` with UIA page/focus state and exact
  per-target counter/`launch_dispatch` deltas. A rapid Enter arriving before
  Dart acknowledges Escape is queued behind dismiss, not dropped. Native
  timing is proven only when the trace actually records that ordering.

The original M60 harness and all four gates remain unchanged. Observe its
own `sawBusy=True` output; do not add stricter in-flight timing assertions.
M80 history is checked separately from restored Search selection and
query/filter/key state because opening a collection intentionally saves
its query. Home Chat alone coordinates any device run using local files;
no device source-hosting downloads, API/authentication or git are required.

- Open Library, open the fixture folder, focus its fourth game, then B.
  The root folder must have the selection ring; A reopens the folder with
  zero game launches. Repeat with keyboard Escape / Enter and UIA focus.
- Queue a game accessibility-focus callback, B back, then deliver the old
  callback before the transition frame and after the row detaches. A must
  still reopen the folder, with zero launches. Reopen the same folder and
  deliver the old callback again: selection stays on its first game.
- Repeat B then A before a rendered frame, first without a retained
  callback, then delivering it before redraw and after redraw. Both stale
  cases preserve the first game; deliberate A launches only that game.
  A fresh post-redraw focus may intentionally select another game. Also
  repeat Next page then Previous page within one frame; old page callbacks
  must remain invalid after returning to the original page.
- In the folder, Down three rows reaches page two and game 10. Deliver a
  delayed page-one game callback. The page and selection stay on game 10;
  A launches only game 10 once. Return to page one; old callbacks remain
  ignored, while a fresh UIA focus on a visible game still selects it.
- On the root, retain a folder focus callback, switch to Home and back,
  then select Add. Deliver the old callback: A opens Add, never a folder
  or game. Repeat the tab round trip with Standard, Carousel, and XMB Home.
- With enough folders for two root pages, repeat the late-focus page test
  on root folders. Change By console / By app and verify that callbacks
  from the previous grouping cannot select a folder in the new grouping.
- Put the same two games in the same order in Alpha and Beta collections.
  Retain Alpha's second-game focus callback, navigate to Beta, then return
  to Alpha. Deliver the old callback: the restored first game stays selected.
  With Search collection results available, repeat by opening Beta from
  Search over Alpha and pressing B twice. A launches only the restored
  game; fresh intentional focus can still select the second game.
- Open Settings or a game detail page over Library. Late focus from the
  covered Library must not move its remembered selection. Back returns to
  the same visible tile; a deliberate fresh focus still works.

For each no-launch step, record zero additional `launch_dispatch` entries.
During a Windows pass retain the existing WM_NULL responsiveness probes;
report hung probes, maximum latency, focus/page peer state, and screenshots.
Do not claim physical controller timing or native UIA queue delivery is
proven by the widget tests, which explicitly inject the delayed callbacks.

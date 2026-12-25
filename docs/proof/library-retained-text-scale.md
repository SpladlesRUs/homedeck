# Library retained text scale

Synthetic Mac Flutter evidence only; no device qualification or real launches.
Base: 23ba8e91a3b557076733c89094128c94d2025037. Home and Search are outside scope.

The portable one-app fixture comes from the retained route attribution investigation.
Enter Library through the visible Home CTA at 100%, then change text scale while
Library remains open. The original baseline fails all four cases: caption bottom
overflow 10–21 logical pixels and small-window mode overflow 2.1/66 pixels.
Raw baseline: /tmp/library-before.log. Flutter errors were forwarded to the default
handler, with no clearing or suppression. Permanent regression tests keep the default
handler and exercise the same route and geometry.

Caption reservations include both scaled lines, rounded up independently for font
metric rounding. The grid minimum grows with the caption to preserve usable art.
Group chips wrap into additional rows within the existing scrollable header.
The Library first-pin hint stacks at constrained scaled widths, keeping its copy and CTA reachable.
Text scaling, semantic labels, focus nodes and activation callbacks remain intact.

## Synthetic checklist

For each physical size/DPR pair (1280×800/1 and 960×600/1.5), at 200% and 225%:

- Enter Library at normal text scale, then raise scale without remounting the app.
- Check caption title and count; no rendering errors or clipped bottom line.
- Check both group chips are reachable, selectable and have visible scaled labels.
- Open the folder by pointer, move selection by keyboard and verify no launch.
- Tap the app once; assert exactly one fake dispatch with the expected identity.
- Existing paging/dock tests cover focus restoration and scroll reveal.

Tests rewrite only the temporary fixture copy to supply a synthetic Windows target;
the harness fake adapter records it without launching a process. The checked-in
fixture remains inert with no launch target. Device raster, native UIA and physical
controller qualification remain for the coordinator; no device action is requested here.

## Dependency evidence

Opening the folder at the small retained scales exposes existing menu overflows
(105/178 px) at menu_chrome.dart:399 on the standalone base. The Library pin hint
also overflowed (11/37 px); its responsive layout is fixed here. No shared Home
menu file is changed. A disposable archive overlays only current #116 menu_chrome.dart
at 0a695b308c6e63dda3b6db54590d611f2088e32d and passes all four retained
routes, with no framework errors or missed-tap warnings (/tmp/library-combined-final.log).
Standalone red evidence remains /tmp/library-standalone-pin-fixed.log until rebase
after #116; do not suppress those framework errors or merge this branch early.

The full integration archive at /tmp/hd-library-integration uses complete current
#116 (8c888eab3cbfc1cece68abc4dda6528dbacfe361) plus complete current
#115 (6231e39cfdcddee967d7dafabd678ca574a3dc4b), with this Library patch
and its permanent tests. This is separate from the earlier menu-file-only control.

## Validation

- Original baseline: four failing retained cases with unsuppressed rendering errors.
- Standalone final full suite: 1,053 passed, five skipped, two failures solely at
  the unchanged Home menu (105/178 px right overflow); /tmp/library-standalone-full-final.log.
- Menu-file-only control full suite: 1,055 passed, five skipped; /tmp/library-combined-full.log.
- Complete current #115/#116 integration full suite: 1,095 passed, five skipped;
  /tmp/library-integration-full.log.
- Standalone and complete integration analysis both pass with seven existing infos.
- Retained route file-only focused control: four passed, no framework errors or missed taps.
- Evidence bundle: /tmp/hd-library-evidence (local synthetic logs and this report).

## Pager30 recheck, 2026-12-25

Verified local and draft #117 head `d08ac320b5140f1247336f616ac852540e79d2af`.
Compared with main `bd846364d26aabac5d6c3720025abfe2a4ebbddd` in a disposable
archive, without changing either branch or overlaying Home files.

Both failed CI runs (`50968347533`, pull request, and `50968340620`, push)
tested that same #117 head. Both fail the two small retained route cases at
the unchanged `HomeTopBar` row in `menu_chrome.dart:399`, with 105/178-pixel
horizontal overflows. Both artifact APIs return `total_count: 0`; builds and
native smoke did not run because the test step failed. Full logs and artifact
manifests are preserved under
`/Users/grokbot/homedeck-evidence/hd117-library-20261225`.

The permanent `library_pager_retained_scale_test.dart` loads an inert copy of
the exact packaged pager30 records and persisted collections used in
`/Users/grokbot/homedeck-evidence/hd116-library-scroll/report.md`. Targets are
cleared and icons use the generated fallback; no extra games are introduced.
The original evidence and package remain untouched. Tests use production
Library widgets within a constrained Material surface so shared Home chrome
does not obscure Library attribution. Existing full-app tests remain unchanged
and continue to report that dependency failure.

At physical 960×600/1.5, 1280×800/1.5 and 1280×800/1, mount at 100% and change
the platform text scale while Library remains mounted to 100%, 200%, 225%, or
250%. All 12 cases pass on #117. The same test and fixture on main pass the
three 100% controls and fail all nine retained cases with rendering errors.
The existing caption reservations, wrapped group chips and stacked pin hint
already fix the Library overflows; this recheck adds coverage without a
speculative production change.

Assertions cover both group selections, actual wheel offset at positive extent,
zero extent for the wide/default root controls, selection reveal inside the
actual scroll viewport, fixed pager bounds and page identity during recovery,
root page 2, Native page 4, scaled text retained in both surfaces, and reachable
root/folder pin actions. All app targets stay inert and launch count stays zero.
These are synthetic Mac/Ahem widget checks, not native Segoe/UIA acceptance.
Serial rebase, native smoke and device qualification remain coordinator-owned.

Focused results: `pager-reveal-final.log` (12 passed), `main-pager-final.log`
(3 passed, 9 failed). Diagnostic setup failures are retained separately;
they are not counted as passing evidence. Analysis reports the same seven
existing informational diagnostics and no warnings or errors.
The standalone full suite (`full-suite.log`) finishes with 1,065 passed,
five skipped and exactly the two unchanged small retained Home header failures.

# Notifications text-scale follow-up behind #113

Scope: selected Notifications row becoming entirely clipped after accessibility text scaling. Base: main `d2f5c37999d8c8f79fb18fc52d09fcbc7f3fad3c`. This is independent of the Recents fix in #113; Home coordinates ordering, rebase, Ally qualification and merge.

## Mac offline evidence

Synthetic fixture: 20 scan-error notifications named `Synthetic 0` through `Synthetic 19`, with `Offline fixture detail N`, using the existing fake platform adapter. No real applications, launch targets, accounts or external application APIs are required.

The independent reviewer fixture was copied byte for byte from `/tmp/homedeck-review113-independent-e0a7817/head/test/ui/reviewer_notifications_resize_test.dart` for before/after replay, then removed from the checkout. Evidence logs are under `/tmp/homedeck-notifications-text-evidence/`.

- `before.log`: both ordinary resize controls pass; ordinary text scaling fails on unchanged main.
- `permanent-base-confirmed.log`: the permanent ordinary-route visibility regression fails before the fix.
- `focused.log`: all 13 tests pass after the fix, including the unchanged reviewer test, permanent regression and existing Notifications tests.
- The permanent regression checks selected ID, selected semantics, actual scroll viewport bounds, zero fake launches, six immediate text/Down changes, dismissal, close/reopen and fresh Down navigation.

- `full.log`: full Flutter suite passes: 1045 tests, 5 skips (includes the three unchanged temporary replay cases).
- `analyze-focused.log`: changed Dart files have no issues. `analyze-final.log`: repository analysis with CI-equivalent `--no-fatal-infos` succeeds with seven pre-existing informational findings outside the change.
- Formatting and `git diff --check` pass.

## Pending device checklist (not executed)

Home must separately authorize and coordinate device qualification after #113, rebase and fresh green CI. Use an isolated disposable synthetic profile populated with the 20 notifications above; do not use real scan failures, credentials, installed games or launch actions.

1. At 1280x800 physical, DPR 1, open Notifications with T and press Down six times. Record the selected synthetic title and ID.
2. Change accessibility text scale from 100% to 200%. Confirm the same selected identity is visibly inside the list clip, selection styling remains present, and activation count stays zero.
3. Alternate 100%, 200%, 140%, 200%, 100%, 200% with immediate Down input between changes. Confirm the latest selected identity is visible after layout settles and no item activates.
4. Dismiss the selected item with X. Confirm its ID disappears and the replacement selected identity is visible without activation.
5. Close with B/Escape while changing text size, reopen with T, then press Down. Confirm fresh navigation selects the next visible identity with zero activation and no stale scrolling or exceptions.
6. Independently repeat normal middle-row and final-row resize controls from 1280x800/DPR1 to 960x600/DPR1.5 (640x400 logical) at 100% text. Confirm selected identity stays visible and no activation occurs.
7. Record exact revision, physical size, DPR, text factor, selected IDs, visible bounds and explicit PASS/FAIL. Restore the original accessibility setting and discard the fixture profile.

No device, package, native screenshot, real-launch or merge result is claimed here.

## Ally e7954 follow-up: chronological final row and metric changes

The reported Ally failure at aae033d retained UIA selection `synthetic-scan-00` while painted content stopped at Synthetic 2. The earlier controls did not qualify this route: transient scanError calls produce runtime IDs/times; the permanent case selected a middle row, and the independent resize controls checked only settled geometry at their original ordering/metrics. They did not sample a chronological final row throughout split size/DPR updates or subsequent font/extent correction.

The new permanent `notifications_metrics_test.dart` reproduces the package fixture records exactly: IDs synthetic-scan-19 through 00, UTC timestamps 2026-01-01T00:00:19Z through 00Z, Synthetic N titles and Offline fixture detail N, scan-error kind, unread. It loads that file through NotificationsStore with inline test IO and one inert synthetic app through the existing harness. Store activation/loading is awaited before ordinary T and nineteen Down presses. No real target is activated.

On aae033d all four cases fail clip visibility despite retaining selected ID 00. Adding only the MediaQuery size dependency still fails all four cases. The panel now subscribes to viewport size and corrects the selected row offset during scroll dimension adjustment, before paint, following the existing Recents retention approach. The identity-keyed geometry wrapper captures laid-out bounds; when the row fits, the correction minimally clamps the existing offset into its visible interval. Oversized rows retain ordinary scrolling. Pointer scrolling at stable dimensions remains free, and final-row dismissal keeps the existing Clear all focus behavior.

Cases cover 100% and 140% text, atomic and split size/DPR delivery: 960x600/DPR1.5 to 1280x800/DPR1, 1280x800/DPR1.5, then 960x600/DPR1.5. Each intermediate split update and target is checked immediately and ten more times at 140ms intervals through 1400ms; text transitions are also checked. Assertions distinguish selected stable identity/semantics from full row bounds inside the actual Scrollable clip and hit-test reachability. Pointer drag changes the scroll offset, ordinary Up/Down reveals identities, X removes 00, Up from Clear all reveals 01, and Escape closes. Launch count stays zero.

Latest Mac evidence is `/tmp/hd114-device-regression/`: before.log (four visibility failures), dependency-only.log (four failures), focused-final.log, full.log, analyze-final.log and analyze-focused.log. The package at ~/homedeck-evidence/hdw-ally-aae033d/package was read only. Its original notifications20 profile is cold-empty; this test deliberately supplies one synthetic app, matching the reported device workaround. Package fixture auditing and native IO investigation are separate work.

For the next separately authorized device qualification, use an audited nonempty inert synthetic profile and exact chronological IDs. Navigate to final ID 00 with keyboard, then sample selected identity AND painted row/clip rectangles at every rendered transition, including size-first and DPR-first delivery when observable, at 100% and delivered scaled text. Repeat both reported growth/shrink paths through at least 1400ms and preserve original six-Down text, pointer scrolling, dismissal and reopen controls. UIA selection alone is insufficient. No fresh device PASS is claimed by the Mac tests.

Follow-up verification: 14 focused cases passed, full suite 1051 passed with five skipped, changed-file analysis clean, repository CI-equivalent analysis passed with seven existing unrelated infos, and format/diff checks passed. The separate read-only audit ~/homedeck-evidence/notifications-seed-zm04wt/REPORT.md verifies one inert no-target app loads all twenty unchanged records through actual startup and preserves last ID 00. No IO gate modification is needed or included.

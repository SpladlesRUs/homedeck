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

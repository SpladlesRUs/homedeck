# Notifications at 225% text

Base: main `bd84636` (Search #115 merged). Final qualification and merge order remain behind Home #116 and Library #117. This change only adjusts Notifications panel width: enlarged text can use more window width, with parent constraints providing the cap. It retains the delivered text scaler, row text styles, selection retention, actions and semantics.

## Reproduction and offline evidence

The exact one-app profile from `/tmp/hd-notifications-bd15eef/main/test/fixtures/one-app` was copied into a disposable directory by the prior diagnostic probe. Its library contains `inert-notifications-seed`, empty targets and zero Home pins. Its 20 scan-error records have IDs `synthetic-scan-19` through `synthetic-scan-00`, UTC timestamps `2026-01-01T00:00:19Z` through `00Z`, titles `Synthetic N` and details `Offline fixture detail N`. The notification store is preactivated and loaded to isolate layout, rather than qualify the native startup gate. Ordinary T and 19 Down presses select ID 00; no application is activated.

The unchanged probe was replayed on base and fix. It samples 100%, 200% and achieved 225%, the three physical-size/DPR targets below, atomic and size-first delivery, immediately and every 140ms through 1400ms. It records transformed paragraph selection boxes, every ancestor paint clip, row bounds, selected identity and center hit testing.

| Achieved text / physical metrics | Base row / clip height | Fixed row / clip height |
| --- | --- | --- |
| 225%, 960×600 / DPR 1.5 (144 DPI) | 154.16 / 0 | 89.16 / 165.44 |
| 225%, 1280×800 / DPR 1.5 (144 DPI) | 154.16 / 0 | 89.16 / 349.77 |
| 225%, 1280×800 / DPR 1 (96 DPI) | 212 / 41 | 122 / 545 |

Across 363 snapshots per revision, base has 209 clipped rows and 162 unreachable row centers; fix has zero of either. Selected ID 00 and zero fake launches hold throughout. The fixed exact-route probe still fails normally on the separate zero-pin Home empty-view overflow at enlarged text; it suppresses no framework errors. No Notifications overflow remains. This is a Mac Flutter measurement, not a claim to reproduce Ally font metrics or native raster exactly.

Permanent `test/ui/notifications_accessibility_layout_test.dart` isolates the Notifications panel from that separate Home work and supplies the same chronological records. It checks selected semantics, all four selected-row bounds (including both horizontal selection edges), title/detail/time paint against actual ancestor clips, no truncated synthetic text, unchanged delivered scale and pointer reachability. Atomic, size-first and DPR-first paths cover 100%, 140%, 200% and achieved 225%, including the reported growth to 1280×800/96, 1280×800/144 and shrink to 960×600/144. Each change is checked on its first rendered frame, every 16ms through 480ms and at 1420ms. It also checks stable-dimension pointer scrolling, focus changes and dismiss/clear/close controls without activation. All three cases fail on unchanged base with 225% as the first transition and pass with the width change.

Local logs, the disposable profile, original probe and machine-readable comparison are in `/tmp/hd-notifications-225-fix/`. These local artifacts are not part of the PR. Run the permanent regression with:

```sh
flutter test test/ui/notifications_accessibility_layout_test.dart
```

Verification on this base: all 17 focused Notifications cases pass; the full suite passes 1,068 tests with five skips. Repository analysis with `--no-fatal-infos` passes with seven existing unrelated informational findings. Formatting and diff checks pass. These figures are from the original base; see the rebase note below for current results.

## Pending coordinator-owned device checklist

### Explicit Flutter 2.50 follow-up

The Windows SDK may read registry TextScaleFactor directly, independently of WinRT's 2.25 reading. Device Flutter scale is still unmeasured. Requested 250%, WinRT 2.25 and delivered Flutter 2.50 must therefore remain separate observations.

Offline replay on `4523860` separately injected Flutter 2.25 and 2.50 after ordinary T and 19 Down in the same inert zero-pin profile. Both atomic and size-first routes grew from 960×600/144 to 1280×800/96, then 1280×800/144, then shrank to 960×600/144. Each phase sampled the first frame, every 16ms through 480ms and at 1420ms. At 2.25, all 352 snapshots fit. At 2.50, 160/352 clipped the selected border, although text and center hit testing remained visible: the small row was 129.16 logical pixels tall in a 115.44-pixel viewport, losing approximately 6.86 pixels at each horizontal edge. Stable selected ID 00 and zero fake adapter launch dispatches held in both cases.

The follow-up divides the panel's decorative top and bottom padding by the effective text scale. Delivered text sizing and focus behavior are unchanged. Replaying the same profile after this change yields zero border/text clips and zero unreachable centers in 352 snapshots per factor; the small 2.50 viewport is now 131.856 pixels tall. The permanent regression now starts with explicit 2.50 and checks both scalers and all three metric-delivery orders; its three cases fail before this padding change and pass afterward. Exact-route diagnostics continue to fail normally on unrelated HomeEmptyView overflow and, at 2.50, menu_chrome overflow; none is suppressed or attributed to Notifications. No native device scaler, raster or font parity is established. Logs, probes, fixture and comparison: `/tmp/hd118-explicit-scalers/`.

No device testing or merge was performed. The coordinator authorizes and schedules Ally qualification separately.

### Rebase onto #116, #117 and #119

Rebased onto main `46fca8b` (#116, #117 and #119 merged) without conflicts; the Notifications change is unchanged. With the zero-pin Home background now clean, the ordinary route is permanent in `test/ui/ordinary_notifications_integration_test.dart`: explicit 2.25 and 2.50, each with atomic, size-first and DPR-first delivery, over the inert one-app fixture with ID 00 selected by ordinary T and 19 Down. Every phase checks the first frame, every 16ms through 480ms and 1420ms: selection border and row text inside actual ancestor clips, no truncation, delivered title/detail scale, selected semantics, hit reachability and zero launches. No framework errors occur and none are suppressed. All six cases fail against the pre-fix panel and pass with this change.

1. Use a disposable audited profile with the inert no-target app, zero pins and the exact 20 chronological records above. Record revision and verify no launches, credentials or installed-app scan are involved.
2. At physical 960×600/144, open with T and press Down 19 times. Confirm selected ID 00 and 20 entries. Request 250% if required by Windows and record the achieved factor; record Flutter row-paragraph scale separately from registry/requested and WinRT values; qualify delivered 2.25 and 2.50 separately rather than inferring either from the requested setting.
3. Grow to 1280×800/96, then 1280×800/144, then shrink to 960×600/144. Capture the first rendered frame, all available frames through approximately 460–480ms and a sample after 1400ms. Record actual client size, DPR and factor, stable selected identity, painted title/detail/time, full selection border including both horizontal edges, ancestor viewport clips and hit reachability. Exercise split size/DPR delivery where observable.
4. Repeat at achieved 100%, 140% and 200%, and change between these factors and 225% while ID 00 is selected. Repeat the reverse shrink/growth route and rapid text/Down input. UIA selection alone is insufficient.
5. Verify pointer scrolling remains usable, Up/Down reveals the current identity, X dismisses ID 00 and retains Clear all focus, Up selects ID 01, Clear all works, and B/Escape closes. Reopen with T and navigate again. Check close/clear controls remain reachable at 225%, selection styling and semantic names/actions remain present, and activation count stays zero.
6. Save native screenshots and UIA/paint evidence with explicit PASS/FAIL per sample, preserve all exceptions/crashes, restore original settings and discard the fixture profile. Native raster/font metrics, physical input and Windows accessibility remain pending until this run.

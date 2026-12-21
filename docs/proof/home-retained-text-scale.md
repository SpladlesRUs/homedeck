# Home retained text scale — synthetic checklist

Baseline: main `175524a219745701c1f17eeba93b1c6a2876a909`. Portable fixture adapted from `/tmp/hd-home-return-reduction/main/test/ui/reviewer_home_scale_test.dart`.

Run `flutter test --no-pub test/ui/home_retained_text_scale_test.dart --reporter expanded`.

The permanent matrix covers physical 1280×800 at DPR 1 (96 DPI) and physical 960×600 at DPR 1.5 (144 DPI, logical 640×400), with retained 100% and 200% text. Each runs ordinary empty Home, seeded Home without Search, Search Escape, and Search fake activation. Search-phase diagnostics are isolated because Search has a separate milestone; final Home errors are always failures. Activation must dismiss Search and invoke the exact selected fake target once; all other routes invoke it zero times before any explicit card tap.

## Synthetic device checklist for later coordinated qualification

- Use only the 30-app synthetic library and fake adapter; no real credentials or application launches.
- At each size/DPI and text size above, open ordinary Home with empty Recents; confirm clear header and no phantom activation.
- Seed Tile 15 in Recents without Search; confirm the Jump back in title and last-played line fit, full title remains the accessible card name, focus ring remains visible, and one tap invokes that target once.
- Open Search with Y, type tile, move Down six times, retain text size, then Escape; verify zero adapter calls and Home remains clear.
- Repeat with Enter; verify exactly one fake adapter call for the selected record, Search dismissal, visible Home card and header controls.
- Check edit, notifications, friends and page controls each remain reachable with one tap, and controller focus rings still identify their controls.
- Compare 100% controls with baseline. Enlarged small-client chrome reflows status content below the profile/title row; fonts retain the requested text scaler.

Mac widget rendering is synthetic framework evidence, not native UIA/device qualification. Device work, serial merges and handoff remain with Home coordination.

## Local evidence

- Exact baseline replay: `/tmp/hd-home-baseline.log`, 12 passing controls and four failing 200% populated Home cases; card errors 23/42 logical pixels and small activation header error 136 logical pixels.
- Focused Home/Jump back in/menu and header suite: `/tmp/hd-home-focused.log`, 138 passing tests.
- Analysis with CI policy (`--no-fatal-infos`): `/tmp/hd-home-analysis-final.log`, exit 0 with seven existing informational findings in unchanged files.
- Full suite: `/tmp/hd-home-full.log`, 1,066 passed and five skipped; exit 0.


## Empty Home interaction follow-up

The original #116 header reflow exposed a fixed-column HomeEmptyView overflow with one inert Library app, zero Home pins, and no navigation at physical 960×600 / DPR 1.5 / text 140%. `/tmp/hd116-empty-before.log` reproduces the 12px failure before the follow-up. The permanent `home_empty_text_scale_test.dart` copies the inert profile into a temporary writable directory and leaves framework errors unconsumed.

Keep the Open Library CTA outside a flexible scrolling explanation so its target stays visible without reducing text size. At sufficient height the explanation retains its intrinsic height and the whole empty state remains centered. The previous card/header files are unchanged in this follow-up.

Boundary controls cover 100%, 101% (immediately above the header reflow threshold), 140% and 200% at both client sizes. Ordinary Home checks one-tap CTA opening with zero fake launches; its Library destination renders at 100% to isolate Home. Notification-open controls retain the reduction range through 140%; the original 200% card/header tests remain included separately. NotificationsStore preactivation is geometry-only and makes no startup gate claim.

Disposable combined replay: `/tmp/hd116-empty-combined` copies the reduction combined #114/#115/#116 profile, test and production files, changing only HomeEmptyView. The unchanged reviewer profile Home and metric tests retain notification identity, clipping, hit, metric-transition and zero-launch assertions. This is offline widget evidence, not device/native UIA qualification.

Follow-up synthetic checklist: at 960×600/DPR1.5 retain 140% text on ordinary zero-pin Home with the inert one-app profile; read/scroll the explanation, verify Open Library stays visible and opens with one tap and zero adapter launches. Repeat the 100%/101% threshold controls and 200% ordinary Home; keep original seeded/activation card and header checks.

Follow-up focused suite: 135 passed (`/tmp/hd116-empty-focused-final.log`); unchanged combined profile suite: 12 passed (`/tmp/hd116-empty-combined.log`); CI-policy analysis: exit 0 with the same seven existing infos (`/tmp/hd116-empty-analysis-final.log`).

Final follow-up validation: 1,080 full-suite tests passed, five skipped (`/tmp/hd116-empty-full.log`); combined boundary plus unchanged profile matrix: 26 passed (`/tmp/hd116-empty-combined-boundaries.log`). No changes to harnesses/gates or CI retries.

# M64-core Ally X checklist: Library folders page through every game

Tip under test: the M64-core PR head. Record the full SHA and the EXE SHA256
in the report. Before this change a Library folder drew only its first 9
games (3×3). The Library root drew only 14 folders plus Add. Now both grids
page: walking off the last row shows the next page, and a
`Page P of N · A–B of T games` indicator sits under the grid. See
`docs/parity-gap.md` (gap 1) and `docs/DECISIONS.md` ("M64-core").

New AutomationIds (native runner peers, Find with
`TreeScope.Descendants` under the HomeDeck window):

| AutomationId | Type | Visible when | Invoke |
| --- | --- | --- | --- |
| `library-open` | Button, Name `Library` | Library tab not selected, no overlay | selects Library |
| `library-folder-open` | Button, Name `Open <folder>` | Library root, a folder focused | opens that folder (same as A) |
| `library-folder-page` | Text | inside a folder | none. Name is `<folder>: page P of N, games A-B of T, focused <game>` |
| `library-folder-prev-page` | Button | inside a folder | previous page, same row/column |
| `library-folder-next-page` | Button | inside a folder | next page, same row/column (clamped to the last game) |
| `library-folder-back` | Button | inside a folder | back to the Library root (same as B) |

Re-read `library-folder-page`'s Name from a fresh `FindFirst` on each poll.

## Setup

Use the Ally's real library. Delete `%AppData%\Horton Press\HomeDeck\`,
launch `homedeck.exe`, wait for the window titled `HomeDeck`, then Invoke
`library-empty-rescan` (Library tab, Empty Library) and wait for
`scan_end rescan_all` in `%TEMP%\homedeck-m63-scan-trace.txt`. Pick the
folder with the most games. Start Menu (`Native` under By console) usually
qualifies. Record its game count T. T must be at least 10. If no folder has
10 or more games, also run `p` and use the folder it fills.

## PASS gates (all required)

1. **Find and open by UIA.** Invoke `library-open`. Within **3s**
   `library-folder-open` is findable and its Name starts with `Open `, and
   `library-open` is gone. Press D-pad Right until the big folder is
   focused: the `library-folder-open` Name must follow the focus. Invoke
   it. Within **3s** `library-folder-page` reads
   `<folder>: page 1 of N, games 1-9 of T, focused <first game>`, with
   N = ceil(T / 9). On screen: 9 tiles and the indicator
   `Page 1 of N · 1–9 of T games`.
2. **Next / previous page by UIA.** Invoke `library-folder-next-page`.
   Within **2s** the Name reads `page 2 of N, games 10-…`, focused on game
   10. On screen: tile 10 is in the top-left and the indicator says page 2.
   Invoke `library-folder-prev-page`. Within **2s** it is back on page 1,
   focused on game 1.
3. **D-pad pages (real controller).** With the Ally's own D-pad, press Down
   three times from game 1. Focus lands on game 10 on page 2, and the
   focus ring is visible on screen the whole time. Up once goes to game 7
   on page 1. Each press updates the screen and the Name within **1s**.
   Repeat with SendKeys `{DOWN}` / `{UP}` and record the Names.
4. **Every game reachable.** Keep pressing Down (or Invoke next-page)
   until the last page. The Name must reach `page N of N, games …-T of T`.
   Focus the last game: it is on screen. Press A: **that** game launches
   (title matches the Name's `focused …`), not a game from an earlier page.
   Return to HomeDeck. You come back to the same folder and page.
5. **Back and root paging.** Invoke `library-folder-back`. Within **2s**
   `library-folder-open` is back and `library-folder-page` is gone. If the
   root has more than 14 folders (By console with ROMs, or By app with many
   stores), D-pad Down from the bottom row shows the root's page 2 and the
   `Page 2 of 2 · …folders` indicator. Otherwise mark this part N/A.
6. **Peers hide with overlays.** Open Settings (Invoke `settings-open`).
   No `library-*` peer from the table is findable while Settings is open.
   Close Settings with B. The peers come back.

CI (`tool/windows_library_paging_smoke.ps1`) runs gates 1–3 and 5 on a
14-game Epic fixture every push.

## Regression gates (must still pass)

### M60 four gates (empty-rescan populate)

Run the M60 empty-rescan harness unchanged (preserve-sawBusy):

- `INVOKED_VIA=library-empty-rescan` (AutomationId Invoke, not Name
  fallback).
- `library_rescan_busy_chrome`: `sawBusy=True` during Invoke
  (`library-rescanning` / Name `Rescanning libraries...`).
- Populate within 90s of Invoke without the Epic fallback (`path=rescan`).
  The breadcrumb file must still show `dart_empty_rescan` followed by
  `dart_epic_fixture_sync added=…`.
- No `library-rescanning` / `HomeDeckLibraryRescanningUiaPeer` at cold
  Empty, at empty rest, or in the post-smoke dump.

### M61 gates 1–3 and 6

Per `docs/proof/m61-ally-checklist.md`:

1. Cold `a`: a window titled exactly `Open` appears within 8s, and Esc
   closes it.
2. `a` after Esc: Open appears within 8s.
3. `a` after the scans and the pin (`spotcheck_a`): Open appears within 8s.
6. The UI thread is not spinning between gates. The window thread answers
   `WM_NULL` (SMTO_ABORTIFHUNG, 2000ms) and uses less than 1000ms CPU per
   2s sample.

### M62 autostart toggle

Per `docs/proof/m62-ally-checklist.md` gates 2–3. Invoke `settings-open`,
then Toggle `settings-autostart` on. The Run value `HomeDeck` equals
`"<exe>" --autostart`, and `window.startAtSignIn` is `true`. Toggle it off:
the Run value is gone and `startAtSignIn` is `false`. **Leave it off.**

### M63 no hung probes

Per `docs/proof/m63-ally-checklist.md` gates 1–2: run the WM_NULL probe
(250ms, SMTO_ABORTIFHUNG, 1000ms) during bare `p` and during the
empty-rescan Rescan all. PASS: **hung = 0** for both. Report probes, max
latency and the `scan_end` lines.

## Report

For each gate, report PASS or FAIL and include:

- the folder used, T and N;
- every `library-folder-page` Name read, with its timing;
- the launched game for gate 4;
- a photo or screenshot of page 1 and page 2 with the indicator;
- the M60 gate lines and breadcrumbs, the M61 Open timings, the M62
  Run-value reads, the M63 probe stats and scan trace;
- the harness JSON/log paths.

Do not merge.

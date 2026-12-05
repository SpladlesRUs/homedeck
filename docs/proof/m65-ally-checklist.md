# M65-core Ally X checklist: real game hero and cover art

Tip under test: the M65-core PR head. Record the full SHA and the EXE SHA256
in the report. Before this change, tiles showed exe icons or a generated
initial, and the hero was a colour gradient. Now HomeDeck reads local art
(Steam `librarycache` and custom grids, GOG Galaxy webcache, a per-game
override folder) and shows box art on tiles. The focused game's hero sits
behind Home and Library folders. See `docs/parity-gap.md` (gap 2) and
`docs/DECISIONS.md` ("M65-core").

Everything below is automatable: UIA Invoke / Find, SendKeys through the
runner's bare-key hook, screenshots, and WM_NULL probes. No physical
controller presses.

New AutomationId (native runner peer; Find it with `TreeScope.Descendants`
under the HomeDeck window):

| AutomationId | Type | Visible when | Name |
| --- | --- | --- | --- |
| `game-art-state` | Text | a game is focused on Home or inside a Library folder, no overlay open | `art=<custom\|steam\|gog\|icon\|placeholder\|pending> hero=<yes\|no> game=<display name>` |

`pending` means the game is still being resolved. It must settle to a
source within **5s** of focus. Re-read the Name from a fresh `FindFirst` on
each poll. "Real art" means `art=steam`, `art=gog` or `art=custom`.

**Responsiveness probe** (same as M63): a background runspace calls
`SendMessageTimeout(hwnd, WM_NULL, 0, 0, SMTO_ABORTIFHUNG, 1000, &r)` every
250ms. A probe that returns 0 is **hung**. Report probes, hung, max latency
and the slow (≥100ms) list.

## Setup

1. Steam must be installed on the Ally with some installed games that have
   been shown in the Steam client at least once, so
   `<Steam>\appcache\librarycache` is populated. Record the Steam path and
   the count of `<appid>_library_600x900.jpg` files plus `<appid>\`
   folders.
2. Delete `%AppData%\Horton Press\HomeDeck\` and
   `%TEMP%\homedeck-m63-scan-trace.txt`. Launch `homedeck.exe` and wait for
   the window titled `HomeDeck`.
3. Focus HomeDeck and SendKeys `s` (Steam scan). Wait until the trace has
   `scan_end steam` and the `library.json` apps count stops changing for 5s.
   Then SendKeys `p` (Start Menu) and wait the same way, so the library
   also has native apps that should show `icon` or `placeholder`.

## PASS gates (all required)

1. **Steam games show real cover art in a Library folder.** Invoke
   `library-open`, then press `{RIGHT}` until the `library-folder-open` Name
   is the folder holding the Steam games (By console: the PC/native folder;
   or By app → Steam, using `x` to switch grouping). Invoke
   `library-folder-open`. For each game on page 1 (`{RIGHT}` / `{DOWN}`,
   one key per 500ms), read `game-art-state` once its source is not
   `pending`. PASS: every Steam game whose appid has a librarycache image
   reads `art=steam`, and none reads `art=placeholder`. Spot-check any
   mismatch against the librarycache listing. Take a screenshot of page 1.
   On screen, the tiles show box art and the right-hand portrait shows the
   focused game's cover.
1b. **Initial focus leaves pending with no focus move.** From the Library
   root, Invoke `library-folder-open` on a folder not opened yet this
   session (for example Other / Standalone), then press nothing. Poll
   `game-art-state` with a fresh `FindFirst` every 50ms. PASS: within
   **5s** the Name has `game=` and no `art=pending`. Repeat on a folder
   that was already open earlier (art cached): same 5s PASS.
2. **Count real art vs placeholder (Library folder).** Walk every game in
   that folder (Down through every page; `library-folder-page` gives
   T). Tally the sources from `game-art-state`. Report
   `steam=… gog=… custom=… icon=… placeholder=… pending=…` and T. PASS:
   `pending=0`, and steam ≥ 80% of the Steam games that have librarycache
   files.
3. **Hero behind Home.** Focus a Steam game that reads `hero=yes` and
   SendKeys `h` to pin it. On a profile with no pins yet, the first pin
   returns to Home (M55), so Invoke `library-open` and
   `library-folder-open` to go back. Then pin one native app that reads
   `placeholder` or `icon`. Relaunch HomeDeck to get to Home, since Home is
   the start tab. `game-art-state` is
   hidden while Now Playing is focused. Press `{RIGHT}` until it names the
   pinned Steam game. PASS: the Name reads `art=steam hero=yes`. A
   screenshot shows the hero art full-bleed behind the grid, and the tile
   shows box art. `{RIGHT}` to the other pin: the Name reads its source,
   and a screenshot taken 1s later shows the colour backdrop, not the
   previous hero.
4. **Count real art vs placeholder (Home).** Pin 5 more games of mixed
   stores (focus each in a folder, then `h`). On Home, focus each pin in
   turn and tally the sources. Report the tally. PASS: every pin's source
   matches what gate 2 reported for the same game.
5. **Cache survives a restart.** After gate 4, check that
   `%AppData%\Horton Press\HomeDeck\art_index.json` exists. Close and
   relaunch, then focus a pinned Steam game. PASS: `game-art-state` reads
   `art=steam` within **1s** of focus.
6. **No hung probes while scrolling art-heavy rows.** Start the probe.
   Open the Steam folder and send `{DOWN}` every 300ms until the last page,
   then `{UP}` back to page 1. Repeat 3 times. Then do 20 `{RIGHT}` /
   `{LEFT}` presses across the Home pins. PASS: **hung = 0**. Also report
   max latency and a screenshot of the last page.
7. **Peer hides with overlays.** With a game focused, Invoke
   `settings-open`. `game-art-state` must be gone while Settings is open.
   Close it with `{ESC}`, and the peer comes back.

CI (`tool/windows_game_art_smoke.ps1`) runs gates 1, 1b, 3, 5 and 6 on a
fixture (two Steam games with art in each librarycache layout, one without,
and 21 fillers with 4K heroes) on every push. Its screenshots are in the
`smoke-art` artifact.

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

Per `docs/proof/m63-ally-checklist.md` gates 1–2: run the probe during bare
`p` and during the empty-rescan Rescan all. PASS: **hung = 0** for both.
Report probes, max latency and the `scan_end` lines.

### M64 automated paging gates

Per `docs/proof/m64-ally-checklist.md` gates 1, 2, 4 (SendKeys / Invoke
only), 5 and 6. Use `library-folder-open` / `-next-page` / `-prev-page` /
`-back` and `library-folder-page` Names, as in
`tool/windows_library_paging_smoke.ps1`.

## Report

For each gate, report PASS or FAIL and include:

- the Steam path and librarycache counts from setup;
- every `game-art-state` Name read, with its timing;
- the source tallies from gates 2 and 4;
- screenshots: folder page 1, the last page, Home with the Steam hero, and
  Home on the non-art pin;
- the probe stats from gate 6;
- the M60 gate lines and breadcrumbs, the M61 Open timings, the M62
  Run-value reads, the M63 probe stats and scan trace, and the M64 page
  Names;
- the harness JSON/log paths.

Do not merge.

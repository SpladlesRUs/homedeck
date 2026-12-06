# M68-core Ally X checklist: full-screen game detail page

Tip under test: the M68-core PR head. Record the full SHA and the EXE SHA256
in the report. Before this change, Details on a game was a small card. Now
Select / View or bare `-` on a game opens a full-screen page: hero backdrop
and cover (M65 art), title, source and platform, install path, last played
and total play time when known, and Play, Pin / Unpin Home, Remove from
Library and Back on the D-pad. B returns to the exact tile and page. See
`docs/parity-gap.md` (gap 4) and `docs/DECISIONS.md` ("M68-core").

Everything below is automatable: UIA Invoke / Find, SendKeys through the
runner's bare-key hook, screenshots, and WM_NULL probes. Physical
controller presses are out of scope.

New AutomationIds (native runner peers; Find them with
`TreeScope.Descendants` under the HomeDeck window, with a fresh `FindFirst`
on each poll):

| AutomationId | Type | Visible when | Name |
| --- | --- | --- | --- |
| `game-detail-open` | Button | a game is focused on Home or in a Library folder, no overlay or page open | `Details` (Invoke opens the page for the focused game) |
| `game-detail-state` | Text | the page is open | `game=<display name> source=<store> pinned=<yes\|no>` |
| `game-detail-play` | Button | the page is open | `Play` |
| `game-detail-pin` | Button | the page is open | `Pin to Home` (toggles) |
| `game-detail-back` | Button | the page is open | `Back` |

`source` is the store id (`steam`, `epic`, `gog`, …), `rom` for emulated
games, or `other`.

Keys (runner hook): `-` opens the page for the focused game. On the page,
`{LEFT}` / `{RIGHT}` (or `{UP}` / `{DOWN}`) move between Play, Pin, Remove
and Back, `{ENTER}` runs the selected one, and `{ESC}` goes back. Play is
selected when the page opens.

**Responsiveness probe** (same as M63): a background runspace calls
`SendMessageTimeout(hwnd, WM_NULL, 0, 0, SMTO_ABORTIFHUNG, 1000, &r)` every
250ms. A probe that returns 0 is **hung**. Report probes, hung and max
latency.

## Setup

1. Steam installed with at least two installed games that have been played
   at least once (so `localconfig.vdf` has `LastPlayed` / `Playtime`).
   Record the Steam path and the appids.
2. Delete `%AppData%\Horton Press\HomeDeck\` and
   `%TEMP%\homedeck-m63-scan-trace.txt`. Launch `homedeck.exe
   --skip-first-run` (or set `HOMEDECK_SKIP_FIRST_RUN=1`, M69) and wait for
   the window titled `HomeDeck`. PASS precondition: on the empty Home,
   neither `game-detail-open` nor `game-detail-state` exists.
3. Focus HomeDeck and SendKeys `s` (Steam), wait until the `library.json`
   apps count is stable for 5s, then `p` (Start Menu) and wait the same way.

## PASS gates (all required)

1. **Steam game from a Library folder (UIA).** Invoke `library-open`, move
   `{RIGHT}` until `library-folder-open` names the folder with the Steam
   games, Invoke it, and `{RIGHT}` / `{DOWN}` to a played Steam game. Read
   `library-folder-page` (call it P). Invoke `game-detail-open`. PASS within
   **2s**: `game-detail-state` is
   `game=<that game> source=steam pinned=<yes|no>` (pinned matches
   `library.json` `home.slots`), `game-detail-open` and
   `library-folder-page` are hidden. Screenshot after 2s: the hero fills the
   background, the cover is on the left, and the page shows Steam, the
   install path, Last played and Play time (compare with the Steam client).
   A game Steam has no play time for shows no Play time row at all (never
   "Unknown").
2. **Pin toggle.** Invoke `game-detail-pin`. PASS within **2s**: the state
   flips `pinned=` and `library.json` `home.slots` gains / loses that id.
   Invoke it again: back to the original value. The page stays open.
3. **Back restores focus and page.** Invoke `game-detail-back`. PASS within
   **2s**: all page peers are gone and `library-folder-page` equals P
   exactly (same page, same focused game). Repeat gates 1–3 with a game on
   page 2 or later of a folder (`library-folder-next-page`) and check P is
   the page-2 Name.
4. **Key path.** With the same game focused, SendKeys `-`. PASS: the state
   peer appears with the same Name. SendKeys `{RIGHT}` `{ENTER}` (Pin):
   `pinned=` flips exactly once (read it again after 1.5s). `{ENTER}` flips
   it back. `{ESC}`: page closed, `library-folder-page` equals P.
5. **Play launches the right game, and Recents records it.** SendKeys `-`
   then `{ENTER}` (Play is selected). PASS: the page closes, the Steam game
   with that appid starts (its process, or `steam://rungameid/<appid>` in
   the scan trace / launch log), and no other game starts. Close the game
   and bring HomeDeck back. Open the Recents drawer: the game is first
   (M67). Repeat with UIA: open the page on a different Steam game and
   Invoke `game-detail-play` while the harness keeps polling UIA. PASS: that
   game starts exactly once, same as Enter. Restart the Steam client first
   if Steam refuses launches outside HomeDeck too (a stuck previous game or
   crash handler blocks every launch).
6. **Native game.** In the Start Menu folder (By console: PC / native), open
   the page for a native app via `game-detail-open`. PASS: `source=` is not
   `steam` (`other` or its store), the path line is the shortcut or exe
   path, there is no play-time line, Play launches that app only, and Back
   restores P.
7. **Home.** Pin a Steam game and a native game if they are not pinned.
   Relaunch HomeDeck (Home is the start tab). `{RIGHT}` until
   `game-art-state` names the Steam pin. SendKeys `-`. PASS:
   `game-detail-state` reads `pinned=yes`. `{ESC}`: page closed and
   `game-art-state` names the same game (focus restored). Then open it with
   `game-detail-open`, Invoke `game-detail-play`: that game launches. Repeat
   for the native pin.
8. **Remove from Library.** On a disposable native app: `-`, `{RIGHT}`
   `{RIGHT}` `{ENTER}`. PASS: the page closes and the Remove confirm shows
   (`{ENTER}` confirms). The app is gone from `library.json` and from Home.
9. **Peers hide with overlays.** With a game focused, Invoke
   `settings-open`: `game-detail-open` is gone. `{ESC}` brings it back.
10. **No hung probes.** Run the probe through gates 1–8. PASS: **hung = 0**.
    Opening the page on a Steam game must not stall the UI thread
    (`detail_info_start` / `detail_info_done` lines in the scan trace show
    the off-thread read).

CI (`tool/windows_game_detail_smoke.ps1`) runs gates 1–4, 5 (without
Recents), 7 and 10 on a Start Menu fixture of `.cmd` shortcuts on every
push. It also launches a Steam fixture through a fake `steam:` protocol
handler: UIA Play, Enter on the page and Enter on the tile each launch the
right `steam://rungameid` exactly once. Its screenshots are in the `smoke-detail` artifact.

## Regression gates (must still pass)

### M60 four gates (empty-rescan populate), run twice

Run the M60 empty-rescan harness unchanged (preserve-sawBusy), twice:

- `INVOKED_VIA=library-empty-rescan` (AutomationId Invoke, not Name
  fallback).
- `library_rescan_busy_chrome`: `sawBusy=True` during Invoke
  (`library-rescanning` / Name `Rescanning libraries...`).
- Populate within 90s of Invoke without the Epic fallback (`path=rescan`).
- No `library-rescanning` / `HomeDeckLibraryRescanningUiaPeer` at cold
  Empty, at empty rest, or in the post-smoke dump.

### M61 gates 1–3 and 6

Per `docs/proof/m61-ally-checklist.md`: cold `a` opens `Open` within 8s,
`a` after Esc, `a` after the scans and the pin, and the UI thread answers
`WM_NULL` with under 1000ms CPU per 2s sample.

### M62 autostart

Per `docs/proof/m62-ally-checklist.md` gates 2–3: toggle
`settings-autostart` on and off and check the Run value and
`window.startAtSignIn`. **Leave it off.**

### M63 no hung probes

Per `docs/proof/m63-ally-checklist.md` gates 1–2: **hung = 0** during bare
`p` and during the empty-rescan Rescan all.

### M64 automated paging

Per `docs/proof/m64-ally-checklist.md` gates 1, 2, 4 (SendKeys / Invoke
only), 5 and 6.

### M65 art state

Per `docs/proof/m65-ally-checklist.md` gates 1, 1b and 3: Steam games read
`art=steam` in a folder and on Home, and `pending` settles within 5s.

### M66 breadcrumbs

Per `docs/proof/m66-ally-checklist.md`: every empty-rescan Invoke logs
`empty_rescan_request_armed seq=N`, a request kick, and
`dart_empty_rescan_acked seq=N via=channel`.

### M67 Recents

Per the M67 checklist: launches are recorded and the Recents drawer lists
them newest first, with D-pad selection and A to relaunch.

## Report

For each gate, report PASS or FAIL and include every `game-detail-state`
and `library-folder-page` Name read with its timing, the screenshots from
gates 1, 6 and 7, the probe stats, the M60 gate lines for both runs, the
M61 Open timings, the M62 Run-value reads, the M63 probe stats, the M64
page Names, the M65 art Names, the M66 breadcrumb lines and the M67 Recents
Names, plus the harness JSON/log paths.

Do not merge.

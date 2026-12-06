# M70-core Ally X checklist: Global Search with D-pad and on-screen keyboard (iiSU parity gap 7)

Tip under test: the M70-core PR head. Record the full SHA and the EXE SHA256
in the report. Before this change, Search (Y) filtered games and folders,
but A only opened the first hit and there was no on-screen keyboard (and on
Windows most bare letters ran their scan / Add actions instead of typing).
Now a controller-opened Search shows an on-screen keyboard (letters,
digits, Space, ⌫, Clear, Done), a physical keyboard types into it, the
D-pad and LB / RB move through games and folders, A launches a game or
opens a folder, `-` opens the M68 detail page for the focused result, and B
hides the keyboard, then closes Search back on the tile that had focus. See
`docs/parity-gap.md` (gap 7) and `docs/DECISIONS.md` ("M70-core").

Everything below is automatable: UIA Invoke / Find, SendKeys through the
runner's bare-key hook, screenshots, and WM_NULL probes. Physical
controller presses are out of scope.

## Peers

Native runner peers (x slots 50–56). Find them with `TreeScope.Descendants`
under the HomeDeck window, with a fresh `FindFirst` on each poll.

| AutomationId | Type | Visible when | Name / Invoke |
| --- | --- | --- | --- |
| `search-open` | Button | Search closed and no overlay / page open | `Search`. Invoke opens Search **with the on-screen keyboard** (the controller path) |
| `search-state` | Text | Search open and on top | `query=<q> results=<n> focused=<name> keyboard=<on\|off>`, plus ` key=<k>` while the keyboard shows |
| `search-result-activate` | Button | Search open | Launches the focused game / opens the focused folder |
| `search-result-next` / `search-result-previous` | Button | Search open | Moves the focused result (same as RB / LB) |
| `search-result-detail` | Button | Search open | Opens the M68 detail page for the focused game (same as `-`) |
| `search-back` | Button | Search open | Same as B: hides the keyboard first, then closes Search |

`<k>` is the key under the keyboard cursor: a letter or digit, or `space`,
`back`, `clear`, `done`. `results=` updates about 120ms after the last
keystroke (debounce). While the M68 detail page is on top of Search, the
Search peers are hidden.

Keyboard layout (rows top to bottom; up / down keeps the column, clamped
to the shorter row; edges stop):

    1 2 3 4 5 6 7 8 9 0
    q w e r t y u i o p
    a s d f g h j k l
    z x c v b n m
    space back clear done

The cursor starts on `q`.

Keys while Search is open (runner hook): bare letters, digits, space and
`{BACKSPACE}` type into the query (they do **not** scan, add, pin or open
panels). `{UP}` / `{DOWN}` / `{LEFT}` / `{RIGHT}` move the keyboard cursor
while the keyboard shows, otherwise up / down move the focused result.
`{ENTER}` presses the key under the cursor while the keyboard shows,
otherwise opens the focused result. `{ESC}` is B. `-` opens the detail page
for the focused game. Bare `y` (Search closed) opens Search; with no
controller connected the keyboard is hidden, with the Ally's controller
connected it shows (then read `keyboard=` and `{ESC}` once to hide it if a
gate needs it hidden).

**Typing on the keyboard (the harness's D-pad path).** For each character:
read `key=` from `search-state`, send `{DOWN}` / `{UP}` until the row
matches, then `{LEFT}` / `{RIGHT}` until the key matches (wait for the Name
to change after each key), then `{ENTER}` and wait for `query=` to grow.
`tool/windows_search_smoke.ps1` (`Type-Osk`) does exactly this.

**Responsiveness probe** (same as M63): a background runspace calls
`SendMessageTimeout(hwnd, WM_NULL, 0, 0, SMTO_ABORTIFHUNG, 1000, &r)` every
250ms for the whole run. A probe that returns 0 is **hung**. Report probes,
hung, max latency and the slow (≥100ms) list.

## Setup

1. Steam installed with at least two installed games whose names share a
   word or prefix (for example two titles of one series), or any query that
   matches two or more installed games. Record the Steam path, the appids
   and the query you will type (letters, digits and spaces only). Call the
   second result's game G2.
2. Back up the real profile: stop HomeDeck and rename
   `%APPDATA%\Horton Press\HomeDeck` to `HomeDeck.m70-backup`. Restore it
   in a `finally` at the end (and before the M69 "real profile" gate).
3. Launch `homedeck.exe --skip-first-run` (or set
   `HOMEDECK_SKIP_FIRST_RUN=1`, M69). PASS precondition on the empty Home:
   `search-open` exists, `search-state` does not.
4. Focus HomeDeck and SendKeys `s` (Steam), wait until the `library.json`
   apps count is stable for 5s, then `p` (Start Menu) and wait the same way.
   Record the app count N.

## PASS gates (all required)

**Steam preflight (before gates 1 and 2).** Start
`steam://rungameid/<G2 appid>` directly (`Start-Process`), confirm the game
process starts, close it, and bring HomeDeck back. If Steam does not
launch it outside HomeDeck, restart the Steam client and repeat. A failed
preflight blocks the launch gates (owner-side), it is not a HomeDeck FAIL.

1. **Type a real Steam game on the keyboard, pick a non-first result,
   launch once, return.** Invoke `library-open`, open the Steam folder
   (`library-folder-open`) and `{RIGHT}` once. Read `library-folder-page`
   (call it P). Invoke `search-open`. PASS within **2s**: `search-state`
   ends `keyboard=on key=q`, `search-open` and `library-folder-page` are
   hidden. Type the query on the keyboard with the D-pad path above. PASS:
   `search-state` starts `query=<query> results=<n≥2> focused=<first
   match>`. Screenshot `m70_keyboard.png` (keyboard drawn, cover art on the
   result rows that have Steam art). `{ESC}`: Name ends `keyboard=off` and
   `search-state` is still there. `{DOWN}`: `focused=<G2>`. Screenshot
   `m70_second.png`. `{ENTER}`. PASS: `search-state` is gone within 2s, G2
   starts (its process, or `steam://rungameid/<appid>` in the launch log)
   exactly once, no other game starts (check again after 5s). Close G2,
   bring HomeDeck back. PASS: `library-folder-page` equals P exactly.
2. **Same through UIA.** Invoke `search-open`, type the query on the
   keyboard, Invoke `search-result-next` (Name `focused=<G2>`), then
   `search-result-activate` while the harness keeps polling UIA. PASS: G2
   starts exactly once, Search closes, P is restored.
3. **Open a folder from a result.** Invoke `library-folder-back` (Library
   root) and record the name F of the folder holding the Steam games (the
   `library-folder-open` Name when it is focused). Bare `y`, hide the
   keyboard if `keyboard=on` (`{ESC}`), then type F (lowercase) with bare
   letters. PASS: Name reads `query=<f> results=<n≥1>` and `{DOWN}` /
   `{UP}` reach `focused=F` (folders are listed before their games).
   `{ENTER}`. PASS within **2s**: `search-state` is gone and
   `library-folder-page` names folder F, focused on its first game.
   Nothing launches.
4. **B behaviour.** From a focused game in a folder (read P), Invoke
   `search-open` (keyboard on), type two letters on the keyboard. `{ESC}`:
   PASS `keyboard=off`, Search still open, query unchanged. `{ESC}`: PASS
   `search-state` gone within 1s, `library-folder-page` equals P,
   `search-open` visible again. Repeat with Invoke `search-back` twice
   instead of `{ESC}`. Repeat once from Home (focus a pin with `{RIGHT}`,
   record `game-art-state`): after the two Bs, `game-art-state` names the
   same game.
5. **`-` opens the detail page for the focused result.** Open Search, type
   the query, hide the keyboard, `{DOWN}` to G2, SendKeys `-`. PASS:
   `game-detail-state` starts `game=<G2> source=steam`, `search-state` is
   hidden. `{ESC}`: the page closes and `search-state` is back with
   `focused=<G2>`. `{ESC}` closes Search.
6. **Physical typing does not run bare-key actions.** Bare `y`, then
   SendKeys `s`, `a`, `p`, `e`, `r`, `h`, `t`, then `{BACKSPACE}` × 6 with
   300ms gaps. PASS: Name reads `query=saperht` after the letters and
   `query=s` at the end, the app count is still N, no scan ran (no new
   scan-trace lines), no `Open` dialog (class `#32770`) or other panel
   opened, no remove confirm, and `home.slots` is unchanged. `{ESC}`
   closes Search.
7. **0 hung probes while typing on the real library.** Run the probe
   through gates 1–6. PASS: **hung = 0**, and report the max latency while
   typing (each keystroke refilters the full real library after the
   debounce; it must not stall the UI thread).

CI (`tool/windows_search_smoke.ps1`) runs gates 1–2 (on a Start Menu
fixture of `.cmd` shortcuts: "moon" typed on the keyboard with arrows +
Enter, the second result launched exactly once, then Enter on the restored
tile), 3, 4, 5, 6 and 7 on every push. Its screenshots are in the
`smoke-search` artifact.

## Regression gates (must still pass, all with the bypass)

### M60 four gates (empty-rescan populate), run twice

Run the M60 empty-rescan harness unchanged (preserve-sawBusy, fresh empty
profile, `--skip-first-run`), twice:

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
`WM_NULL` with under 1000ms CPU per 2s sample. (Search is closed for all of
these, so bare `a` must still open `Open`.)

### M62 autostart on / off (leave off)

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

### M68 detail open / back

Steam preflight first (as above). Per `docs/proof/m68-ally-checklist.md`
gates 1, 3 and 4: `game-detail-open` on a Steam game in a folder, Back
restores P exactly, and the `-` / `{RIGHT}` `{ENTER}` / `{ESC}` key path
flips `pinned=` exactly once.

### M69 short

With the real profile still backed up (fresh profile, **no** bypass):
launch `homedeck.exe`; `setup-state` appears within 30s with
`step=welcome`; Invoke `setup-skip`; `library-open` appears within 20s.
Stop HomeDeck, restore the real profile, launch with no arguments:
`library-open` appears and after 5s there is no `setup-state`.

## Report

For each gate, report PASS or FAIL and include every `search-state`,
`library-folder-page`, `game-art-state` and `game-detail-state` Name read
with its timing, the preflight result, the launch evidence per launch
(process or URI log line, with counts), the screenshots from gates 1 and 3,
the probe stats (with max latency while typing), the M60 gate lines for
both runs, the M61 Open timings, the M62 Run-value reads, the M63 probe
stats, the M64 page Names, the M65 art Names, the M68 detail Names and the
M69 setup Names, plus the harness JSON/log paths.

Do not merge.

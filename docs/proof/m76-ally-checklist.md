# M76-core Ally X checklist: Home "Jump back in" row

Tip under test: the M76-core PR head. Record the full SHA and the EXE
SHA256 in the report. M76 adds a "Jump back in" strip to Home page 0: the
last five played games (M67 Recents), most recent first and larger, with
cover art and a last-played line. Up from the top pin row (or Now Playing)
enters it, Left / Right move, A / Enter relaunches through the M72 launch
path, `-` opens the detail page, Down or B (Esc) return to the same grid
tile. Settings "Show Jump back in" (default on) hides it. See
`docs/DECISIONS.md` ("M76-core").

Everything below is automatable: UIA Invoke / Find, SendKeys through the
runner's bare-key hook, screenshots and WM_NULL probes. Physical controller
presses are out of scope. Keep focus off Windows admin tools (Component
Services and the like): before every SendKeys, `SetForegroundWindow` +
`AppActivate` HomeDeck and check `GetForegroundWindow()` is HomeDeck's
HWND; a key sent to anything else is a harness FAIL, not a HomeDeck one.

## UIA peers

- `jump-back-state` (Text): Name `count=<n> focus=<id|none>
  order=<name>|<name>…`. Shown while Home page 0 is on screen with no
  overlay and Recents has been read; `count=0 … order=` when the strip is
  hidden (Recents empty or the setting off). Hidden on other tabs / pages,
  under overlays (Settings, detail page, drawer, Search) and on an empty
  library.
- `jump-back-item-0` … `-4` (Button): one per card; Invoke launches it.

## Probes and evidence

**Probe.** A background runspace calls `SendMessageTimeout(hwnd, WM_NULL,
0, 0, SMTO_ABORTIFHUNG, 1000, &r)` on the HomeDeck window every 250ms for
the whole run. Report probes, hung (returned 0) and max latency. PASS needs
**hung = 0** in every gate.

**Trace.** `%TEMP%\homedeck-m63-scan-trace.txt`. Before each launch record
the count of `launch_dispatch ` lines; report the new `launch_*` lines and
the `jump_back_peer` lines after it.

## Setup

1. Steam installed and signed in, with at least three installed games that
   launch without a launcher or EULA prompt (G1, G2, G3; record names and
   appids), plus one local app that stays open until closed (Notepad).
2. Back up the real profile: stop HomeDeck and rename
   `%APPDATA%\Horton Press\HomeDeck` to `HomeDeck.m76-backup`. Restore it
   in a `finally` at the end.
3. Launch `homedeck.exe --skip-first-run`. SendKeys `s` (Steam), wait until
   the `library.json` app count is stable for 5s, then `p` and wait again.
4. Pin G3 and Notepad to Home: Library → folder → focus → bare `h` (each
   pin lands on Home). Home slot 0 is now G3 (top row).
5. Confirm on Home: `jump-back-state` reads `count=0 focus=none order=`
   and the screenshot shows **no** strip and no gap above the grid
   (`m76_home_empty.png`).

## PASS gates (all required)

1. **Order after two launches.** Launch G1 then G2 from the Library folder
   with `{ENTER}` (close each game, bring HomeDeck back). Invoke
   `library-open` → dock Home (or LB). PASS: `jump-back-state` reads
   `count=2 focus=none order=<G2>|<G1>`; the screenshot shows G2's card
   larger on the left with cover art and "Just now" / "<n> min ago"
   (`m76_strip.png`); `recents-state` reads `first=<G2>`.
2. **D-pad in and across.** From the G3 tile (top row) `{UP}`: `focus=` is
   G2's id and the screenshot shows the ring on G2's card and none on the
   grid (`m76_strip_focus.png`). `{RIGHT}`: focus is G1's id. `{RIGHT}`
   again: unchanged (clamp). `{UP}`: unchanged.
3. **A relaunches once.** With G1's card focused, start the probe and
   SendKeys `{ENTER}`. PASS: exactly one new `launch_dispatch` (Steam:
   `path=uri thread=worker`) and one `launch_result ok=true`, one G1
   process, G1 in the foreground within 60s, 0 hung probes. Close G1,
   bring HomeDeck back. PASS: `jump-back-state` reads
   `count=2 focus=<G1 id> order=<G1>|<G2>` (focus followed the game to the
   front).
4. **B back to the same tile.** `{ESC}`. PASS: `focus=none`,
   `game-art-state` names G3, the ring is back on G3's tile, nothing
   launched (no new `launch_dispatch` within 3s). Repeat with `{UP}` then
   `{DOWN}`: same result.
5. **Details.** `{UP}` (G1's card), `-`. PASS: `game-detail-state` starts
   `game=<G1>`, `jump-back-state` is hidden. `{ESC}`: the page closes and
   `jump-back-state` is back with `focus=<G1 id>`. `{ESC}` again: back on
   G3's tile.
6. **Item peer.** Invoke `jump-back-item-1` (G2). PASS: one
   `launch_dispatch`, one G2 process, then `order=<G2>|<G1>`.
7. **Local app updates live.** Launch Notepad from its Home tile
   (`{ENTER}`); close Notepad. PASS within 5s of HomeDeck coming back:
   `order=Notepad|<G2>|<G1>`, the strip shows three cards, no relaunch.
8. **Cap at five.** Launch two more games / apps until six distinct ones
   have run. PASS: `count=5`, `jump-back-item-4` exists, `-5` does not,
   and the oldest is gone from the strip (still in the Recents drawer).
9. **Clear Recents.** With a card focused, Invoke `settings-open`, then
   `settings-clear-recents`, `{ESC}`. PASS: `count=0 focus=none order=`,
   no strip and no gap (screenshot), focus on G3's tile.
10. **Setting off / on, persisted.** Launch G1 once (strip back, count=1).
    Open Settings, focus "Show Jump back in" with `{DOWN}` until the
    screenshot shows it focused (Clear Recents is the first stop), `{ENTER}`,
    `{ESC}`. PASS: `count=0`, no strip, `library.json` has
    `"showJumpBack": false`. Restart HomeDeck: still hidden. Turn it back
    on the same way: the strip returns with G1.

## Regression gates (must still pass)

### M60 four gates (empty-rescan populate), run twice

Run the M60 empty-rescan harness unchanged (preserve-sawBusy, fresh empty
profile, `--skip-first-run`), twice:

- `INVOKED_VIA=library-empty-rescan` (AutomationId Invoke, not Name
  fallback).
- `library_rescan_busy_chrome`: `sawBusy=True` during Invoke
  (`library-rescanning` / Name `Rescanning libraries...`).
- Populate within 90s of Invoke without the Epic fallback (`path=rescan`).
- No `library-rescanning` / `HomeDeckLibraryRescanningUiaPeer` at cold
  Empty, at empty rest, or in the post-smoke dump. Also no
  `jump-back-state` at cold Empty or empty rest.

### M72 launch off the UI thread

Per `docs/proof/m72-ally-checklist.md` gates 1 (tile Enter), 2 (Enter
twice: one dispatch) and 4 (Recents drawer), each with 0 probe timeouts.

### M67 Recents

Per `docs/proof/m67-ally-checklist.md`: two launches order `recents-state`,
the drawer relaunch flips it, the order survives a restart, and
`settings-clear-recents` plus fresh-open `{DOWN}{ENTER}` clear it.

### Settings-over-Library key leak

From a focused Library folder tile, Invoke `settings-open` and SendKeys
`{ENTER}` at once: Settings stays open and nothing launches (no new
`launch_dispatch`). Then `{DOWN}{ENTER}`: still in Settings, nothing
launches; with Recents seeded it clears Recents. Five rounds each with
Recents empty and seeded (as `tool/windows_settings_focus_smoke.ps1`).
With Recents empty the first stop is now "Show Jump back in", so that
`{DOWN}{ENTER}` turns the strip off: report it and turn it back on after.
Repeat the immediate-Enter round once from Home with a strip card
focused: nothing launches.

## Report

For each gate: PASS / FAIL, the `jump-back-state` Names read (with
timings), the new `launch_*` trace lines, game process lists before and
after, probe stats, and the screenshots. Add the M60 gate lines for both
runs and the regression results, plus the harness JSON / log paths.

Do not merge.

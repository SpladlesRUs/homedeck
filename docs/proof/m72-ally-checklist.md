# M72-core Ally X checklist: launch off the UI thread

Tip under test: the M72-core PR head. Record the full SHA and the EXE SHA256
in the report. Before this change every `steam://rungameid` launch froze
HomeDeck's window for about 1s (WM_NULL probes timed out at 1002, 1006 and
1008ms for Armello, Kingdom: Classic and a Recents drawer launch), because
the runner called `ShellExecuteExW` on the UI thread. Now every launch runs
`ShellExecuteExW` on a worker thread and the result comes back to the UI
thread. One confirm still launches once, the game still gets the
foreground, and local .exe launches are still watched and restored on
exit. See `docs/DECISIONS.md` ("M72-core").

Everything below is automatable: UIA Invoke / Find, SendKeys through the
runner's bare-key hook, screenshots and WM_NULL probes. Physical controller
presses are out of scope. Do not set `HOMEDECK_LAUNCH_SYNC` or
`HOMEDECK_LAUNCH_TEST_DELAY_MS` on the Ally (CI-only knobs).

## Probes and evidence

**Launch probe.** From the moment the confirm is sent (SendKeys or UIA
Invoke) until the game window is in the foreground (or 30s, whichever is
first), call `SendMessageTimeout(hwnd, WM_NULL, 0, 0, SMTO_ABORTIFHUNG,
1000, &r)` every 100ms on the HomeDeck window, in a background runspace so
the harness's own UIA calls cannot delay it. A call that returns 0 is a
**timeout**. Report probes, timeouts, max latency and every probe at or
above 100ms with its offset from the confirm.

**Trace.** `%TEMP%\homedeck-m63-scan-trace.txt`. Record the line count
before each launch and report the new `launch_*` lines after it:

- `launch_dispatch path=uri thread=worker ms=<n>`: exactly one per launch,
  `n` under 50.
- `launch_result ok=true ms=<n>`: exactly one per launch (`n` is the time
  ShellExecuteExW took on the worker; report it, it is the stall the UI no
  longer sees).
- `launch_dropped in_flight path=<native|channel|dart>`: only for a
  confirm sent while a launch was in flight.

**One game process.** Before each launch, list processes whose image path
is under the game's `steamapps\common\<installdir>` (from its
`appmanifest_<appid>.acf`). After it, the list must gain exactly one game
process (report any helper / launcher processes too, by name and PID).

**Foreground.** The game window is in the foreground when
`GetWindowThreadProcessId(GetForegroundWindow())` is the game process (or
a process under the install dir). PASS needs it within 60s of the confirm,
and HomeDeck must not take it back (check again 5s later).

After each Steam launch: close the game (`Stop-Process` on the game
process, or its own quit), wait 5s, bring HomeDeck back
(`SetForegroundWindow` + `AppActivate`), and if HomeDeck is fullscreen
leave it (the next launch does not care).

## Setup

1. Steam installed and signed in, with at least three installed games
   that launch without a launcher or EULA prompt (G1, G2, G3; record names
   and appids). G3 is the one you will type in Search, so note a query
   (letters and spaces only) whose first or second result is G3.
2. Back up the real profile: stop HomeDeck and rename
   `%APPDATA%\Horton Press\HomeDeck` to `HomeDeck.m72-backup`. Restore it
   in a `finally` at the end (and before the M69 "real profile" gate).
3. Launch `homedeck.exe --skip-first-run`. Focus HomeDeck and SendKeys `s`
   (Steam), wait until the `library.json` apps count is stable for 5s,
   then `p` (Start Menu) and wait the same way. Record the app count N.

## Steam preflight (first)

Start `steam://rungameid/<G1 appid>` directly (`Start-Process`), confirm
the game process starts, close it, and bring HomeDeck back. If Steam does
not launch it outside HomeDeck, restart the Steam client and repeat. A
failed preflight blocks gates 1–5 (owner-side); it is not a HomeDeck FAIL.

## PASS gates (all required)

Gates 1–5 are five real Steam launches. Each needs: **0 timeouts** on the
launch probe, the trace lines above (one dispatch with `thread=worker`,
one `ok=true` result), exactly **one** new game process, and the game
window in the **foreground**.

1. **Tile Enter (runner mirror path).** Invoke `library-open`, open the
   Steam folder (`library-folder-open`), `{RIGHT}` until
   `library-folder-page` reads `focused <G1>`. Start the probe, SendKeys
   `{ENTER}`. Screenshot `m72_tile_enter.png` once the game is in front.
   PASS also: `recents-state` reads `count=1 first=<G1>` after HomeDeck
   is back.
2. **Tile Enter twice (second confirm in flight).** Focus G2 in the folder.
   Start the probe, SendKeys `{ENTER}`, then `{ENTER}` again 300ms later.
   PASS also: exactly one `launch_dispatch` for this launch, and a
   `launch_dropped in_flight` line if the second Enter arrived before
   `launch_result` (report its timing either way); one G2 process.
3. **Detail page Play (UIA).** Focus G1, Invoke `game-detail-open`, wait
   for `game-detail-state` to start `game=<G1> source=steam`. Start the
   probe, Invoke `game-detail-play` while the harness keeps polling UIA.
   PASS also: `game-detail-state` is gone within 5s of `launch_result`.
4. **Recents drawer.** Invoke `recents-open`, `{DOWN}` to G2's row (rows
   are most recent first; read the screenshot), start the probe, SendKeys
   `{ENTER}`. PASS also: the drawer closes and `recents-state` reads
   `first=<G2>`.
5. **Search result.** Invoke `search-open`, hide the keyboard (`{ESC}`
   once if `keyboard=on`), type the query with bare letters, `{DOWN}` /
   `{UP}` until `search-state` reads `focused=<G3>`. Start the probe,
   Invoke `search-result-activate`. PASS also: `search-state` is gone
   within 2s of `launch_result`.
6. **Local .exe launch: watch and restore.** In the Start Menu folder,
   focus a local app that stays open until closed (for example Notepad or
   Calculator; record its target), with HomeDeck windowed (press F11 if it
   is fullscreen). Start the probe, SendKeys `{ENTER}`. PASS: 0 timeouts;
   trace `launch_dispatch path=exe thread=worker` and `launch_result
   ok=true`; one new process of that app; HomeDeck goes fullscreen
   (Settings "Fullscreen on launch" default on) and the app is in the
   foreground. Close the app. PASS within 5s: HomeDeck is windowed again
   and in the foreground, and `recents.json`'s first entry has `endedAt`.
   Screenshots `m72_local_running.png` and `m72_local_restored.png`.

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
`WM_NULL` with under 1000ms CPU per 2s sample.

### M62 autostart on / off (leave off)

Per `docs/proof/m62-ally-checklist.md` gates 2–3. **Leave it off.**

### M63 no hung probes

Per `docs/proof/m63-ally-checklist.md` gates 1–2: **hung = 0** during bare
`p` and during the empty-rescan Rescan all.

### M64 automated paging

Per `docs/proof/m64-ally-checklist.md` gates 1, 2, 4 (SendKeys / Invoke
only), 5 and 6.

### M65 art state

Per `docs/proof/m65-ally-checklist.md` gates 1, 1b and 3.

### M66 empty-rescan kick without a UIA client

Per `docs/proof/m66-ally-checklist.md` gate 3 (same-process second
Invoke, path=rescan).

### M67 Recents short

Per `docs/proof/m67-ally-checklist.md` gates 4 (Clear) and 6 (Settings
transitions: Invoke `settings-open` and `{ENTER}` at once from a focused
tile launches nothing).

### M68 detail open / back

Per `docs/proof/m68-ally-checklist.md` gates 1, 3 and 4: Back restores the
same tile, and the `-` / `{RIGHT}` `{ENTER}` / `{ESC}` key path flips
`pinned=` exactly once.

### M69 short

With the real profile still backed up (fresh profile, **no** bypass):
launch `homedeck.exe`; `setup-state` appears within 30s with
`step=welcome`; Invoke `setup-skip`; `library-open` appears within 20s.
Stop HomeDeck, restore the real profile, launch with no arguments:
`library-open` appears and after 5s there is no `setup-state`.

### M70 Search short

Per `docs/proof/m70-ally-checklist.md` gates 4 (B order) and 6 (bare
letters type, no scan / Add).

## Report

For each gate, report PASS or FAIL with the preflight result and, per
launch: the launch probe stats (probes, timeouts, max latency, slow list),
the new `launch_*` trace lines, the game process list before and after
(names, PIDs, paths), the foreground PID reads with timings, and the UIA
Names read (`library-folder-page`, `game-detail-state`, `recents-state`,
`search-state`). Add the screenshots, the M60 gate lines for both runs and
the regression gate results, plus the harness JSON/log paths.

Do not merge.

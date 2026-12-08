# M74-core Ally X checklist: sleep / resume

Tip under test: the M74-core PR head. Record the full SHA and the EXE SHA256
in the report. Before this change HomeDeck had no `WM_POWERBROADCAST`
handling: after the Ally woke from sleep the focus ring could sit on a
tile that was no longer on screen, the menu music could stay paused,
the window could stay behind the desktop and nothing re-checked the
library. Now the runner reports suspend / resume and display off / on to
Dart. On suspend HomeDeck flushes library, Recents and prefs off the UI
thread and pauses the music. On resume, if HomeDeck was in front and no game
is: it takes the foreground back (only from the desktop / taskbar, never
from a game or the lock screen), heals the focus ring onto the last focused
tile on the same page, re-fits fullscreen, re-polls XInput and fades the
music back in. If a game was in front it is left alone and the music stays
ducked. A quiet background re-scan runs a few seconds after resume only if
the last scan is more than 10 minutes old. See `docs/DECISIONS.md`
("M74-core").

## How to sleep the Ally from the harness

Do not use `rundll32 powrprof.dll,SetSuspendState 0,1,0`. It really sleeps
the Ally (S0 Modern Standby or S3), the remote session drops, and something
physical has to wake it (power button). Use one of these, in order:

1. **Display off (safe, primary).** Modern Standby on the Ally starts with
   the console display turning off, which HomeDeck treats as a suspend.
   From the harness: `SendMessage(HWND_BROADCAST, WM_SYSCOMMAND,
   SC_MONITORPOWER, 2)` turns the panel off without sleeping the box (the
   session survives). Wake it with input: `SendInput` a mouse move or a
   `VK_F15` key press after 20s. Expect `display_off` / `display_on` in the
   trace, then `power_suspend src=display` / `power_resume src=display`.
   If the panel turns off but no `display_off` line appears, report it
   (the Ally's power policy may only dim).
2. **Scheduled wake (real sleep, only with someone at the device or a
   wake timer that is known to work).** Create a wake timer first
   (`schtasks` task with "Wake the computer to run this task", 2 minutes
   out, `powercfg /waketimers` must list it), then sleep with
   `SetSuspendState`. Expect `power_suspend src=apm` before sleep and
   `power_resume src=automatic` (and usually `src=suspend` folded into it)
   after wake. Only do this if losing the session is acceptable.
3. **Test hook (any time, no sleep).** Launch with
   `HOMEDECK_POWER_TEST=1` and post `0x80F4` (`WM_APP + 0xF4`) to the
   HomeDeck window: wParam 1 = suspend, 2 = resume, 3 = display off,
   4 = display on. This is what CI uses. Without the env var the message
   is ignored (`power_test_ignored`). Never leave it set on the Ally after
   the run.

## Probes and evidence

**Trace.** `%TEMP%\homedeck-m63-scan-trace.txt`. Record the line count
before each cycle and report the new lines after it:

- `power_register display=1` once at start.
- Per cycle exactly one `power_suspend src=<apm|display> front=<0|1>` and
  one `power_resume src=<..> count=<n> front=<0|1> game=<0|1>`.
- `power_state last=... count=... rescan=...` lines, `power_focus_heal
  result=<ok|moved|none|overlay> id=...`, `power_reclaim src=<..> ok=1`
  when HomeDeck had to take the foreground back, `power_rescan skipped
  reason=<recent|game|empty|busy|suspend|blocked>` or `power_rescan ran
  added=<n>`.

**UIA.** `power-state` (Text, `HomeDeckPowerStateUiaPeer`): Name e.g.
`last=resume count=3 rescan=skipped reason=recent heal=ok`. Absent until
the first suspend. Also read `music-state` and `library-folder-page`.

**Hung probes.** `SendMessageTimeout(hwnd, WM_NULL, 0, 0, SMTO_ABORTIFHUNG,
1000, &r)` every 100ms from just before suspend until 10s after resume, in
a background runspace. A 0 return is a **timeout**. Report probes,
timeouts and max latency.

## Setup

Back up the real profile. Fresh profile with the bypass
(`--skip-first-run`). Run Rescan all and wait for the library to settle.
Open a Library folder with at least two pages, page to page 2, move right
once. Record `library-folder-page` and `music-state`
(`playing=true ... ducked=false`).

## PASS gates

1. **Same tile.** Five display-off / wake cycles (method 1) from folder
   page 2. After each: `library-folder-page` reads the same string as
   before (page 2, same focused title), the focus ring is visible on that
   tile in a screenshot, `power-state` ends `heal=ok`.
2. **Music back within 5s.** `music-state` reads `ducked=true` while the
   display is off and the same `playing=true volume=... ducked=false` as
   before within 5s of wake.
3. **Foreground.** After each wake the HomeDeck window is foreground
   (foreground PID = HomeDeck PID) and stays fullscreen (window rect =
   monitor rect). If the desktop or taskbar had it after wake, expect a
   `power_reclaim ok=1` line.
4. **Game left alone.** Launch a Steam game, wait for it to be in front,
   run one display-off / wake cycle. The game is still foreground, no
   `power_reclaim` line, `music-state` still `ducked=true`, `power-state`
   `last=resume ... rescan=skipped reason=game heal=game`, trace
   `power_resume ... front=0 game=1`. Quit the game: HomeDeck back in
   front and music back within 5s.
5. **Rescan debounce.** On the first cycle at least 10 minutes after the
   Setup Rescan all: one `power_rescan ran added=<n>` about 5s after wake,
   no `library-rescanning` / busy overlay at any time, tiles do not
   blink empty. Cycles within 10 minutes of a scan: `reason=recent`.
6. **Responsive.** Hung = 0 across all cycles. XInput: hold no button
   across the wake; the first D-pad press after wake moves one tile (no
   ghost press, no stuck repeat).
7. **Real sleep (optional, method 2).** If run: same reads as gate 1–3
   after the scheduled wake, plus `power_suspend src=apm`.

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

Also: with the empty profile, one display-off / wake cycle must log
`power_rescan skipped reason=empty` and leave the Empty Rescan button as
it was.

### M72 launch

Per `docs/proof/m72-ally-checklist.md` gate 1: one Steam tile launch from
Library after the power cycles above, zero launch probe timeouts, one
`launch_dispatch thread=worker`, one game process, game in front.

### M63 no hung probes

Per `docs/proof/m63-ally-checklist.md` gates 1–2: **hung = 0** during bare
`p` and during the empty-rescan Rescan all.

### M68 detail open / back

Per `docs/proof/m68-ally-checklist.md` gate 1: Back restores the same tile.

## Report

For each gate, report PASS or FAIL with: the sleep method used, the new
trace lines per cycle, `power-state`, `music-state` and
`library-folder-page` before and after, foreground PID reads with timings,
window rect vs monitor rect, hung probe stats, screenshots before / after
each cycle, the M60 gate lines for both runs and the regression gate
results, plus the harness JSON/log paths. Confirm `HOMEDECK_POWER_TEST` was
not left set.

Do not merge.

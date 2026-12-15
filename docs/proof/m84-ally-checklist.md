# M84 Ally X checklist: AMD driver crash hardening (art / texture lifetime)

Tip under test: the M84 PR head. Record the full SHA, the EXE SHA256 and
the AMD driver version (`amdxx64.dll` file version; the crashes were on
32.0.32015.14001) in the report. Background and the suspected cause are in
`docs/DECISIONS.md` ("M84").

What changed for the user: the hero backdrop and the folder portrait now
change about 120 ms after focus stops moving (no change at all while
holding the D-pad), and only one old image fades out under the new one. Art
everywhere is decoded at a bounded size, with at most two decodes at a
time. Nothing else should look different.

Keep focus off Windows admin tools: never let a harness step foreground
Task Manager, Registry Editor, Services, Event Viewer or an elevated
console (read the event log with `Get-WinEvent` from the harness instead).

## Before you start

1. Close HomeDeck. Back up `%APPDATA%\Horton Press\HomeDeck` (copy, do not
   move; the long stress uses the real profile and writes nothing, but the
   regression gates below use fresh profiles).
2. Note the newest existing `homedeck.exe*.dmp` in
   `%LOCALAPPDATA%\CrashDumps` and the newest Application Error 1000 for
   homedeck.exe (Dec 14 16:19:34 expected), so new ones stand out.
3. Done for the Dec 14 dump (CDB, see DECISIONS M84): thread 20, AMD-only
   frames, read of 0x4c. For any *new* dump, repeat it. Optional: if a debugger can be installed temporarily
   (WinDbg from the Store), open `homedeck.exe.29380.dmp` and attach
   `!analyze -v`, `.ecxr`, `k 30` and `~*k 8` to the report. The thread
   that faulted (raster, io, or a worker) and the ANGLE / Impeller frames
   above `amdxx64` tell us whether this was a texture upload, a draw or a
   readback. Point the symbol path at Microsoft's server; the engine's
   symbols are not needed to see the thread names.

## PASS gates

1. **Renderer trace.** Start HomeDeck normally. `%TEMP%\homedeck-m63-scan-trace.txt`
   has a `renderer default` line. (With `--renderer=skia` it reads
   `renderer skia`; only used in gate 5.)
2. **Long stress, real profile (≥ 20 minutes).** HomeDeck closed, then:

   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File .\tool\windows_art_stress_smoke.ps1 `
     -Exe <path>\homedeck.exe -RealProfile -Minutes 25
   ```

   PASS: `ART_STRESS PASS`. Specifically `stress_process_alive`,
   `stress_no_hung_probes` (hung=0), `stress_no_application_error` (0
   entries), `stress_home_detected`, and `stress_phase_folder` /
   `stress_phase_search` with focus changes seen. The other four
   (carousel, xmb, standard, jump) either PASS with focus changes or log
   `SKIP` with a reason when the profile has nothing there (no pins, no
   recents). Report which ones skipped and why. Attach
   `smoke-art-stress\summary.txt`, the screenshots and the console log.
   The run leaves your Home layout as it found it. It never presses
   Enter / A, never scans, pins or launches, and types letters only into
   Search (default query `art`; pass `-Query <letters>` if that matches
   nothing in your library). If your library has few games with real art,
   say so. The run needs art-heavy folders to mean anything.
3. **Fixture stress (≥ 10 minutes).** Same script without `-RealProfile`
   (it deletes and rebuilds the profile, so restore your backup afterwards):
   `-Minutes 10`. It exercises 3840 px heroes and the 600×9000 / 1000×6000
   oversize art. Same PASS conditions.
4. **Settle feel.** By hand or with SendKeys: in an art-heavy Library
   folder, hold Right for about 2 s. The backdrop must not flicker through
   every game passed; it changes once, shortly after release, to the game
   focus landed on. Tap Right once: the backdrop follows within about
   ½ s. Screenshot both. Same in Carousel.
5. **A/B (only if gate 2 or 3 crashes).** Repeat the crashing run with
   `-ExtraArgs '--renderer=skia'` (or `HOMEDECK_RENDERER=skia`) at the same
   length. Report both results and both new dumps. Do not change any
   shortcut or the Run key to Skia permanently.

## Regression gates (must still pass, all with the bypass)

### M60 four gates (empty-rescan populate), run twice

Run the M60 empty-rescan harness unchanged (preserve-sawBusy, fresh empty
profile, `--skip-first-run`), twice:

1. `INVOKED_VIA=library-empty-rescan` (AutomationId Invoke).
2. `library_rescan_busy_chrome`: `sawBusy=True` during Invoke.
3. Populate within 90 s of Invoke without the Epic fallback
   (`path=rescan`).
4. No `library-rescanning` / `HomeDeckLibraryRescanningUiaPeer` at cold
   Empty, at empty rest, or in the post-smoke dump.

Do not weaken or substitute these gates. Report the time from Invoke to
populate next to the M83 numbers.

### M72 Steam launch off the UI thread

Per `docs/proof/m72-ally-checklist.md` gates 1 (tile Enter), 2 (Enter
twice: one dispatch), 3 (detail Play) and 5 (Search result) on a Steam
game: `steam://rungameid/<id>` exactly as before, one `launch_dispatch` per
press, 0 probe timeouts. Launch is unchanged by M84. A hero that is still
fading must not delay the launch.

### M77 Manage Media set / reset

Per `docs/proof/m77-ally-checklist.md` gates 3 (set cover, hero, logo,
icon), 4 (same-name cover replace: new art appears on tile, detail,
backdrop **after the 120 ms settle**), 5 (8192 px PNG with the 100 ms
WM_NULL probe: still 0 hung; the tile shows it decoded at ≤ 360×720) and 6
(reset hero only). No crash, no blank tile afterwards. Then move focus
quickly back and forth across the changed game for 30 s.

### M80 Search

Per `docs/proof/m80-ally-checklist.md` gates 1 (typo ranking) and 8
(physical Unicode typing), then `windows_search_smoke.ps1 -Layouts` five
times in a row. That run is where the Dec 14 crash happened. Result
thumbnails show the cover (now decoded at the tile size and shared with
the tile).

## What to watch

- **Any new `amdxx64.dll` Application Error** during any gate: copy the new
  dump and the event text into the report immediately, then run gate 5.
- **Thumbnails / covers** still look sharp at 1080p on tiles, Search, Jump
  back in, Recents and notifications (all now share the 360 px tile
  decode; they are drawn smaller than that).
- **Backdrop delay** is acceptable on a single press (about 120 ms + the
  280 ms fade). If it feels laggy, say so; the delay is one constant
  (`artSettleDelay`).
- **First page of a cold folder** fills in, newest-first, two decodes at a
  time: report the time until every visible cover is shown on a 100+ game
  library (the trace's `art_hop_*` lines plus a screenshot every 250 ms).
- **Probe latency** (max / slow list) during the long stress, compared with
  M83's numbers.

## Report

For each gate: PASS / FAIL, the summary line, probe stats, event-log query
result (`Get-WinEvent -FilterHashtable @{LogName='Application'; Id=1000,1001;
StartTime=<run start>}` filtered to homedeck.exe), new files in
`%LOCALAPPDATA%\CrashDumps`, renderer trace line, screenshots. Add the M60
gate lines for both runs and the regression results.

Do not merge.

# M66 Ally X checklist: empty-rescan kick reliability (M60 flake)

Tip under test: the M66 PR head. Record the full SHA and the EXE SHA256 in
the report. Before this change, the Invoke-time kick never ran. Dart only
got the empty-rescan request if a UIA client queried the busy peer after
Invoke, and if the `%TEMP%` breadcrumb file held no older
`dart_empty_rescan`. After a long session that often failed, and the
harness's Epic fallback filled the library at ~104s. Now Invoke arms a
request that the runner kicks itself until Dart acks it. See
`docs/DECISIONS.md` ("M66").

Everything below is automatable: UIA Invoke / Find, SendKeys through the
runner's bare-key hook, and WM_NULL probes. No physical controller presses.

**Breadcrumbs.** `%TEMP%\homedeck-m60-ally-breadcrumb.txt`, one
`<tick> <event>` per line. Each Invoke appends
`kick_session_begin seq=N`. The file is no longer truncated, so take each
run's tail from its last `kick_session_begin` line, or record the line
count before Invoke. A healthy tail reads like this:

```
empty_rescan_confirm_busy_before_notify
busy_peer_invoke_confirmed
kick_session_begin seq=N
empty_rescan_request_armed seq=N src=confirm
notify_empty_rescan
empty_rescan_request_already_pending seq=N src=notify
busy_peer_created_published / busy_peer_flush_published
kick_empty_rescan_invoke_method_request seq=N attempt=1 ms=…
dart_empty_rescan
dart_epic_fixture_sync added=2
dart_empty_rescan_acked seq=N via=channel|breadcrumb attempts=… ms=…
```

The first kick may be `_getobject` instead of `_request` when the harness's
busy poll gets in first. Either is fine. Any `kick_empty_rescan_skipped_*`
or `empty_rescan_request_exhausted` line goes in the report.

**Responsiveness probe** (same as M63): a background runspace calls
`SendMessageTimeout(hwnd, WM_NULL, 0, 0, SMTO_ABORTIFHUNG, 1000, &r)` every
250ms. A probe that returns 0 is **hung**. Report probes, hung, max latency
and the slow (≥100ms) list.

## PASS gates (all required)

Run the M60 empty-rescan harness unchanged (preserve-sawBusy, fresh empty
profile, `HOMEDECK_EPIC_ROOT` fixture with 2 games). **Do not delete the
breadcrumb file between runs.** A stale `dart_empty_rescan` from an earlier
run is part of the test.

1. **Five runs, path=rescan every time.** Run the harness 5 times in a row.
   For each run, PASS needs all of these:
   - `INVOKED_VIA=library-empty-rescan` (AutomationId Invoke).
   - `sawBusy=True` (`library-rescanning` seen during Invoke).
   - `library.json` has apps within **90s** of Invoke, with `path=rescan`
     and no Epic fallback.
   - No `library-rescanning` at cold empty rest or in the post-run dump.
   Report the populate ms and the breadcrumb tail for each run.
2. **Once after a long noise session.** Before run 5 (or as a sixth run),
   use one HomeDeck process for at least 10 minutes of noise, then do the
   harness's fresh-profile relaunch and Invoke:
   - Settings open and close 10× (Invoke `settings-open`, wait for
     `settings-autostart`, then `{ESC}`, then wait for `settings-open`).
   - 5 launch-and-return cycles: start `notepad.exe` and give it the
     foreground for 2s, kill it, then bring HomeDeck back. It must answer
     WM_NULL within 2s.
   - 3× Rescan all: bare `e`, `s` and `p`, waiting for each `scan_end` in
     `%TEMP%\homedeck-m63-scan-trace.txt`.
   - 20 `a` / `{ESC}` Open cycles.
   PASS: the same gate 1 criteria, and the tail has
   `dart_empty_rescan_acked seq=…` within 5s of `kick_session_begin`.
3. **Same-process second Invoke** (the stale-flag case). On a fresh
   profile with an empty Epic fixture folder, Invoke `library-empty-rescan`
   once. Wait for `scan_end rescan_all` and for `library-empty-rescan` to
   come back with apps=0. Then write the 2 Epic items and Invoke again in
   the same process. PASS: the second Invoke populates within 90s with
   path=rescan, and its tail shows `seq=2`.
4. **No UIA after Invoke.** Repeat gate 3's second Invoke, but make no UIA
   call after `Invoke()`: poll only `library.json`. PASS: populates within
   90s, and the first `kick_empty_rescan_invoke_method_*` in the tail is not
   `_getobject`.

CI (`tool/windows_empty_rescan_stress.ps1`) runs a gate 1/2-shaped Invoke
ten times on every push, each after a noise process (Settings, launch and
return, a full Rescan all) and a fresh-profile relaunch, with the breadcrumb
file kept. Every third iteration is gate 4 (no UIA after Invoke). Gate 3
needs an empty Rescan all that stays empty, which the CI runner cannot give
(its Xbox AppX packages import), so it is Ally-only.
`tool/windows_key_smoke.ps1` still runs the single M60 populate gate.

## Regression gates (must still pass)

### M61 gates 1–3 and 6

Per `docs/proof/m61-ally-checklist.md`:

1. Cold `a`: a window titled exactly `Open` appears within 8s, and Esc
   closes it.
2. `a` after Esc: Open appears within 8s.
3. `a` after the scans and the pin (`spotcheck_a`): Open appears within 8s.
6. The UI thread is not spinning between gates. The window thread answers
   `WM_NULL` (SMTO_ABORTIFHUNG, 2000ms) and uses less than 1000ms CPU per
   2s sample.

### M62 autostart on and off

Per `docs/proof/m62-ally-checklist.md` gates 2–3. Invoke `settings-open`,
then Toggle `settings-autostart` on. The Run value `HomeDeck` equals
`"<exe>" --autostart`, and `window.startAtSignIn` is `true`. Toggle it off:
the Run value is gone and `startAtSignIn` is `false`. **Leave it off.**

### M63 no hung probes

Per `docs/proof/m63-ally-checklist.md` gates 1–2: run the probe during bare
`p` and during the empty-rescan Rescan all (gate 1, run 1). PASS:
**hung = 0** for both. Report probes, max latency and the `scan_end` lines.

### M64 automated paging gates

Per `docs/proof/m64-ally-checklist.md` gates 1, 2, 4 (SendKeys / Invoke
only), 5 and 6, as in `tool/windows_library_paging_smoke.ps1`.

### M65 art state, including initial focus

Per `docs/proof/m65-ally-checklist.md` gates 1, 1b (initial focus leaves
`pending` within 5s with no focus move, on a new and on a cached folder),
3 and 7. Read `game-art-state` with a fresh `FindFirst` on each poll.

## Report

For each gate, report PASS or FAIL and include:

- the populate ms, sawBusy, path and full breadcrumb tail for every M60
  run (gates 1–4), including any `kick_empty_rescan_skipped_*` lines;
- what the noise session in gate 2 ran, and for how long;
- the M61 Open timings, M62 Run-value reads, M63 probe stats and scan
  trace, M64 page Names, and M65 `game-art-state` Names with timings;
- the harness JSON/log paths.

Do not merge.

# M63-core Ally X checklist: store scans must not block the UI thread

Tip under test: the M63-core PR head. Record the full SHA and the EXE SHA256
in the report. This slice adds no new controls and no new AutomationIds.
Library scans (bare `p`, Rescan all, empty-rescan, and the per-store keys)
now import tiles off the UI thread, so HomeDeck keeps answering input while
it scans. See `docs/DECISIONS.md`, section "M63-core Store scans must not
block the UI thread".

**Responsiveness probe.** Use a background thread (PowerShell runspace or the
C# `HdProbe` class in `tool/windows_key_smoke.ps1`). Every 250ms it calls
`SendMessageTimeout(hwnd, WM_NULL, 0, 0, SMTO_ABORTIFHUNG, 1000, &r)` on the
HomeDeck window and records the latency. A probe that returns 0 is **hung**.
Report probes, hung, max latency and the slow (≥100ms) list.

**Scan trace.** HomeDeck appends per-store timings to
`%TEMP%\homedeck-m63-scan-trace.txt`: lines
`scan_end <store> discover=…ms import=…ms total=…ms found=N added=M maxLoopLagMs=…`.
Delete the file before each gate, then attach it to the report.

Unless a gate says otherwise, start from a fresh profile. Delete
`%AppData%\Horton Press\HomeDeck\`, `%TEMP%\homedeck-m60-ally-breadcrumb.txt`
and `%TEMP%\homedeck-m63-scan-trace.txt`. Then launch `homedeck.exe` and
wait for the window titled `HomeDeck`.

Before running the gates, record the baseline counts from the previous tip
(`main` @ `a5be505`). On a fresh profile, run `p` and record the
`library.json` `apps` count. Then, on another fresh profile, run the
empty-rescan Invoke (gate 2) and record the count once
`scan_end rescan_all` is in the trace. Gate 3 compares against these.

## PASS gates (all required)

1. **No hung probes during `p`.** About 10s after launch, start the probe,
   then SendKeys `p`. Keep probing until the trace has
   `scan_end start_menu` and the `library.json` apps count has not changed
   for 5s. PASS: **hung = 0**. Also report max latency and the
   `scan_end start_menu` line.
2. **No hung probes during Rescan all.** On a fresh profile, open the
   Library tab (Empty Library). Start the probe, then Invoke AutomationId
   `library-empty-rescan`. Keep probing until the trace has
   `scan_end rescan_all`, up to 150s. PASS: **hung = 0**. Report max
   latency and every `scan_end` line. If a populated library is handy, also
   run menu **Rescan all** with the probe running. Same rule: hung = 0.
3. **Same counts as before.** The apps count after gate 1 equals the
   baseline `p` count. The count after gate 2 equals the baseline Rescan-all
   count. Library → By app shows the same store folders as before, with no
   duplicate tiles: rerunning `p` adds 0. Every tile has an
   `icons\<id>.png`.
4. **Navigation keys respond during a scan.** Start a scan with `p` on a
   fresh profile. While it runs (trace has `scan_begin start_menu` but no
   `scan_end start_menu` yet), send dock/Library navigation: `{PGDN}` (next
   dock tab), arrow keys, `{ESC}`. Each must take visible effect within
   **1s**: the focus ring moves, or the tab changes. Repeat during
   gate 2's Rescan all. Library tiles should appear in batches while the
   scan runs, not all at the end.

The CI step `tool/windows_key_smoke.ps1` runs gates 1–2 (and the count part
of gate 3) on every push. These are its `responsive_p` and
`responsive_rescan_all` checks.

## Regression gates (must still pass)

### M60 four gates (empty-rescan populate)

Run the M60 empty-rescan harness unchanged (preserve-sawBusy):

- `INVOKED_VIA=library-empty-rescan` (AutomationId Invoke, not Name
  fallback).
- `library_rescan_busy_chrome`: `sawBusy=True` during Invoke
  (`library-rescanning` / Name `Rescanning libraries...`).
- Populate within 90s of Invoke without the Epic fallback (`path=rescan`).
  The breadcrumb file must still show
  `dart_empty_rescan` followed by `dart_epic_fixture_sync added=…`.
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

## Report

For each gate, report PASS or FAIL and include:

- the probe stats (probes, hung, maxMs, slow list) for gates 1–2;
- the scan trace file;
- the apps counts, before and after;
- the navigation timings from gate 4;
- the M60 gate lines and breadcrumbs;
- the M61 Open timings;
- the M62 Run-value reads;
- the harness JSON/log paths.

Do not merge.

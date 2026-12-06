# M69 Ally X checklist: first-run setup (iiSU parity gap 5)

Tip under test: the M69 PR head. Record the full SHA and the EXE SHA256 in
the report. Before this change, a fresh profile opened on empty Home. Now it
opens a setup flow (welcome → stores → scan → pins → start at sign-in →
Home) that shows once and can be re-run from Settings. See
`docs/DECISIONS.md` ("M69-core").

Everything below is automatable: UIA Invoke / Find / Toggle, SendKeys
through the runner's bare-key hook (Enter, arrows, Esc), screenshots and
WM_NULL probes. No physical controller presses.

## Bypass (read first)

Setup would replace the empty Home that the M60 harness expects. Every
harness that starts from a deleted AppData, **including the M60 empty-rescan
harness and the M61–M67 regression runs below**, must launch HomeDeck with
one of:

- the argument `--skip-first-run` (`homedeck.exe --skip-first-run`), or
- the environment variable `HOMEDECK_SKIP_FIRST_RUN=1` in the launching
  process.

The bypass does nothing else. It does not read or write `setup.json` and
does not change any other behaviour. Only the setup gates (1–5) run without
it.

## Peers

| AutomationId | Kind | Shown |
| --- | --- | --- |
| `setup-state` | Text | while setup is up. Name `step=<welcome\|stores\|scan\|pins\|autostart> stores=<ticked> pins=<picked>` |
| `setup-next` | Button | every step except `scan` |
| `setup-back` | Button | `stores`, `pins`, `autostart` |
| `setup-skip` | Button | every step except `scan` |
| `settings-run-setup` | Button | while Settings is open |

While setup is up, `settings-open`, `settings-autostart`, `library-open`
and `library-empty-rescan` are not shown. Read `setup-state` with a fresh
`FindFirst` on every poll.

Keys while setup is up: arrows move, `{ENTER}` selects (toggles the focused
store, pick or sign-in switch, or presses the focused button), `{ESC}` goes
back a step. On `stores`, `pins` and `autostart` focus starts on the first
row, whether or not it is ticked. On `stores` that is always Epic Games,
the first row in Rescan-all order (Epic, Steam, GOG, Ubisoft, EA,
Battle.net, Xbox, ROMs, Start Menu). On `welcome`, focus starts on Get
started.

**Responsiveness probe** (same as M63): a background runspace calls
`SendMessageTimeout(hwnd, WM_NULL, 0, 0, SMTO_ABORTIFHUNG, 1000, &r)` every
250ms for the whole run. A probe that returns 0 is **hung**. Report probes,
hung, max latency and the slow (≥100ms) list.

## Profile safety

Setup needs a fresh profile. **Back up the real profile first and restore it
at the end, even on failure:**

1. Stop HomeDeck.
2. Move `%APPDATA%\Horton Press\HomeDeck` to
   `%APPDATA%\Horton Press\HomeDeck.m69-backup` (rename, do not copy).
3. Record the Run value `HKCU\Software\Microsoft\Windows\CurrentVersion\Run\HomeDeck`
   (it may be absent).
4. At the end (in a `finally`): stop HomeDeck, delete the test profile,
   rename the backup back, and restore the Run value exactly as recorded.

## PASS gates (all required)

Run setup gates 1–5 in order on real stores (no `HOMEDECK_*_ROOT`
overrides), with no bypass.

1. **Setup on a fresh profile.** With the profile moved away, launch
   `homedeck.exe` with no arguments.
   - `setup-state` appears within 30s with Name `step=welcome stores=<n> pins=0`.
   - `library-open`, `settings-open` and `library-empty-rescan` are absent.
     `setup-back` is absent, and `setup-skip` and `setup-next` are present.
   - Screenshot `m69_welcome.png`.
2. **Stores and scan.** Invoke `setup-next`. Name becomes `step=stores …`.
   - Record `stores=<n>`. It must count the stores actually installed on
     the Ally (Steam at least, plus Start Menu apps). Screenshot
     `m69_stores.png` and list which rows read Found.
   - `{ESC}` → `step=welcome`. Invoke `setup-next` → `step=stores` with
     the same `stores=<n>`.
   - The first `{ENTER}` toggles the focused first row, Epic Games. If Epic
     read Found (ticked), the count goes to `stores=<n-1>`. If it is not
     installed (unticked), it goes to `stores=<n+1>`. The second `{ENTER}`
     puts it back to `stores=<n>`. Record which way it went. Leaving Epic
     ticked on a machine without Epic is harmless, because its scan finds
     nothing.
   - Invoke `setup-next`. Name becomes `step=scan …` (`setup-next`,
     `setup-back` and `setup-skip` are hidden), then `step=pins …` without
     any input. Record the ms from Invoke to `step=pins` and the
     `library.json` app count. The probe must report **hung = 0** during
     the scan.
3. **Pin 2 games.** On `step=pins`: wait 3s, then screenshot
   `m69_pins.png` (cover art on the tiles that have Steam art).
   `{ENTER}` → `pins=1`, `{RIGHT}`, `{ENTER}` → `pins=2`. Screenshot
   `m69_pins_picked.png`. Record the two game names (the first two tiles
   in reading order).
4. **Autostart off, finish, Home.** Invoke `setup-next` → `step=autostart
   … pins=2`. Do not toggle. The Run value is absent. Invoke `setup-next`.
   - Within 20s `library-open` appears and `setup-state` is gone.
   - `setup.json` in the profile reads `"completed":true`.
   - `library.json` `home.slots` holds exactly the 2 picked ids.
     `window.startAtSignIn` is `false`. The Run value is absent.
   - `{RIGHT}` from Now Playing: `game-art-state` Name contains
     `game=<first picked name>`. Screenshot `m69_home.png`.
5. **No re-show, then Settings re-run.**
   - Stop and relaunch with no arguments. `library-open` appears, and after
     5s `setup-state` is still absent. The pins are kept.
   - Invoke `settings-open`, wait for `settings-run-setup`, and Invoke it.
     `setup-state` reads `step=welcome …`. `settings-open`,
     `settings-autostart` and `settings-run-setup` are absent.
   - Invoke `setup-next` → `step=stores`. Invoke `setup-back` →
     `step=welcome`. Invoke `setup-skip` → `library-open` within 20s, with
     the 2 pins kept.
   - Relaunch: no `setup-state` after 5s.
6. **M60 harness with the bypass.** Run the M60 empty-rescan harness
   (preserve-sawBusy, fresh empty profile, `HOMEDECK_EPIC_ROOT` fixture
   with 2 games) with `--skip-first-run` (or `HOMEDECK_SKIP_FIRST_RUN=1`).
   The run must PASS all four M60 gates (below), and `setup.json` must not
   exist in the profile afterwards.

## Regression gates (must still pass, all with the bypass)

### M60 four gates (run twice)

Run the M60 harness twice in a row with the bypass. For each run:

1. `INVOKED_VIA=library-empty-rescan` (AutomationId Invoke).
2. `sawBusy=True` (`library-rescanning` seen during Invoke).
3. `library.json` has apps within **90s** of Invoke with `path=rescan`.
4. No `library-rescanning` at cold empty rest or in the post-run dump.

Report the populate ms and the breadcrumb tail
(`%TEMP%\homedeck-m60-ally-breadcrumb.txt`, from the run's last
`kick_session_begin`).

### M61 gates 1–3 and 6

Per `docs/proof/m61-ally-checklist.md`:

1. Cold `a`: a window titled exactly `Open` appears within 8s, and Esc
   closes it.
2. `a` after Esc: Open appears within 8s.
3. `a` after the scans and the pin (`spotcheck_a`): Open appears within 8s.
6. The UI thread is not spinning between gates. The window thread answers
   `WM_NULL` (SMTO_ABORTIFHUNG, 2000ms) and uses less than 1000ms CPU per
   2s sample.

### M62 autostart on and off (leave off)

Per `docs/proof/m62-ally-checklist.md` gates 2–3. Invoke `settings-open`,
then Toggle `settings-autostart` on. The Run value `HomeDeck` equals
`"<exe>" --autostart`, and `window.startAtSignIn` is `true`. Toggle it off:
the Run value is gone and `startAtSignIn` is `false`. **Leave it off.**

### M63 no hung probes

Per `docs/proof/m63-ally-checklist.md` gates 1–2: run the probe during bare
`p` and during the empty-rescan Rescan all. PASS: **hung = 0** for both.
Report probes, max latency and the `scan_end` lines from
`%TEMP%\homedeck-m63-scan-trace.txt`.

### M64 automated paging

Per `docs/proof/m64-ally-checklist.md` gates 1, 2, 4 (SendKeys / Invoke
only), 5 and 6, as in `tool/windows_library_paging_smoke.ps1`.

### M65 art state

Per `docs/proof/m65-ally-checklist.md` gates 1, 1b (initial focus leaves
`pending` within 5s with no focus move, on a new and on a cached folder), 3
and 7. Read `game-art-state` with a fresh `FindFirst` on each poll.

### M66 breadcrumbs (request kick + channel ack)

Per `docs/proof/m66-ally-checklist.md` gate 1: in each M60 run's tail,
`kick_session_begin seq=N` is followed by
`kick_empty_rescan_invoke_method_request seq=N` (or `_getobject`),
`dart_empty_rescan`, and `dart_empty_rescan_acked seq=N via=channel` within
5s. Report any `kick_empty_rescan_skipped_*` or
`empty_rescan_request_exhausted` line.

### M67 Recents

Per `docs/proof/m67-ally-checklist.md` (once M67 is on `main`): launch a
pinned game and return, open Recents (`d` / `recents-open`), and check
`recents-state` lists it first. Clear Recents from Settings. Skip this
section if M67 has not merged into the tip under test, and say so.

## Report

For each gate, report PASS or FAIL and include:

- every `setup-state` Name seen, with timings (gates 1–5), the store rows
  read Found, the scan ms and app count, the two picked names, and the
  screenshots;
- `setup.json` contents after gates 4 and 5, `home.slots`,
  `window.startAtSignIn` and the Run value reads;
- the probe stats for the whole run (hung must be 0);
- for every M60 run: populate ms, sawBusy, path and the breadcrumb tail;
- the M61 Open timings, M62 Run-value reads, M63 probe stats and scan
  trace, M64 page Names, M65 `game-art-state` Names, M66 tails and the M67
  Recents reads;
- confirmation that the real profile and Run value were restored.

Do not merge.

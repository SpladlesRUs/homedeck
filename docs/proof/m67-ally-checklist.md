# M67 Ally X checklist: Recents (iisu parity gap #3)

Tip under test: the M67 PR head. Record the full SHA and the EXE SHA256 in
the report. M67 records every successful launch in `recents.json` (next to
`library.json`). The Recents drawer (bare `d`, or Invoke `recents-open`)
lists the last 20 games, most recent first. See `docs/DECISIONS.md`
("M67-core").

Everything below is automatable: UIA Invoke / Find, raw `keybd_event`
scan codes through the runner's bare-key hook, screenshots, and WM_NULL
probes. SendKeys cannot drive shortcuts on device; use raw scan codes for
those routes. Physical controller checks are owner-skipped.

## Recents viewport follow-up (December 2026; corrected-head device gates unrun)

Device follow-up on PR #113 at `e0a7817` failed continuous resize visibility
at 96 DPI: row 20 was clipped in 5/7 targeted 560→680 growth cycles and
recovered without input about one second later. Opening resets selection
to row 01 by design. The follow-up corrects selection bounds during viewport
layout instead of waiting for a post-frame reveal or ballistic recovery.
Repeat the growth gate at 96 DPI, sampling each resize step (including
~430 ms) and subsequent frames; delayed recovery is a FAIL. Record all
seven cycles at 560→680→800 and back, with row 20 selected throughout.
The widget regression samples completed layout before reveal callbacks,
including synthetic out-of-range scroll state; it does not qualify native
resize timing. Device revalidation on the new head remains unrun.

The original reopen expectation of retaining a lower selection was a spec
error, not a product defect. Ordinary HomeScreen D/open and Escape/D/reopen
reset selection to row 01. Lower initial selections in standalone panel
tests are injected geometry cases, not the ordinary open contract. Retention
applies only while the drawer remains open.

Record the PR head SHA, EXE SHA256, client size, system text scale and row
UIA BoundingRectangle before and after each change. Use a profile with 20
Recents entries and long two-line game titles. Gate on row/tile GEOMETRY,
not painted pixels: the animated focus sweep shifts paint by 1 px. If UIA
row geometry is not exposed, document painted bounds and screenshots as
BLOCKED-instrumentation fallback; that instrumentation limit alone is not
a product FAIL. Use the achieved system text scale (the earlier requested
250% applied as 225%), and record both requested and achieved values.

- Check client 960×600 at 144 DPI, 1280×800 at 144 DPI and 1280×800 at
  96 DPI. Ordinary open must select and reveal row 01. Select rows 10 and
  20 with arrows and confirm each is fully visible.
- Open Recents at 1280×800. Move to a lower row using arrows, then shrink
  to 1280×480 without moving selection. The selected row's entire UIA
  BoundingRectangle must stay inside the list viewport, below its header
  and above the drawer's bottom padding at every sampled step and frame.
  Repeat shrink/grow with rows 10 and 20 selected. Include the seven-cycle
  96-DPI 1280×560→680→800→680→560 growth gate above; delayed recovery fails.
- Leave a lower row selected and change live system text scaling from
  100% to 250% and back. Selection and launch count must stay unchanged;
  its rectangle must remain within the viewport after layout settles.
- Close with Escape and reopen with D at each size; selection must reset
  to row 01 and row 01 must be fully visible immediately after layout,
  without a navigation nudge or activation. Keyboard navigation must still
  work after each resize and scale change.
- Confirm the visible selection once: exactly that game launches once.
  Also tap a game row once: one tap must still launch once. Resize and
  text scaling alone must never launch anything. Close during a resize
  and reopen; no stale scroll callback or error may survive the close.
- At Library root, never use PageDown to reveal the dock: on main it
  switches to Home. Use pointer movement over the dock or its UIA route.
- Keep all Autostart smoke hardening intact: rounds 2–3 minimize runner
  and agent windows, wait for shell desktop, accept ghost foreground,
  set SPI foreground timeout to zero and restore it, and use F24 plus
  ASFW_ANY. Physical controller qualification stays owner-skipped.

Historical widget evidence against `d2f5c37`: three injected panel
open/resize/text-scale geometry cases fail; the 11 existing Recents cases
pass. The later transient-scroll regression fails on pre-correction
`e0a7817`. The permanent ordinary HomeScreen keyboard regression now covers
D, navigation to row 20, seven repeated 96-DPI-equivalent logical-size
growth/shrink cycles sampled per frame, and Escape/D resetting and revealing
row 01 without launching. It injects no scroll offset or lower initial
selection. Widget results do not qualify native UIA geometry, Windows DPI
behavior or physical controller behavior; corrected-head device revalidation
remains required. Earlier device gates passing on `e0a7817` do not erase its
continuous-growth failure or qualify the corrected head.

**Peers.**

- `recents-open` (Button): Invoke opens the drawer. It is hidden while any
  overlay is open.
- `settings-clear-recents` (Button): shown only while Settings is open;
  Invoke clears Recents.
- `recents-state` (Text): Name `count=<n> first=<name>`, for example
  `count=2 first=Hades`. It is hidden on an empty library, during scans,
  and until `recents.json` has been read.

Read the Name with a fresh `FindFirst` on each poll.

**Responsiveness probe** (same as M63):

- A background runspace calls
  `SendMessageTimeout(hwnd, WM_NULL, 0, 0, SMTO_ABORTIFHUNG, 1000, &r)`
  every 250ms during every gate.
- A probe that returns 0 is **hung**.
- Report probes, hung, max latency and the slow (≥100ms) list.

## PASS gates (all required)

1. **Two real games, order and count.** Use the Ally's real library. Pick
   two installed games, A and B, that run as local `.exe`/`.lnk` (Steam
   `steam://` games launch but have no session end).
   - Invoke `library-open` and `library-folder-open`.
   - `{RIGHT}` until `game-art-state` reads `game=<A>`, then `{ENTER}`.
   - After about 20s, close A (`taskkill /im <exe>`). HomeDeck must come
     back and answer WM_NULL.
   - Repeat for B.
   - PASS:
     - `recents-state` reads `count=2 first=<B>` (or `count=n` if
       `recents.json` already had entries; B must be first).
     - In `recents.json`, `entries[0].name` is B and `entries[1].name` is
       A, and `entries[0].endedAt` is set.
   - Take a screenshot of the drawer (bare `d`): B on top, A second, both
     with cover art where M65 has art.
2. **Drawer relaunch.**
   - Invoke `recents-open`, then `{DOWN}`, then `{ENTER}`. A launches.
   - Close A.
   - PASS: `recents-state` reads `first=<A>` with the count unchanged, and
     Home pins in `library.json` (`home.slots`) are unchanged.
3. **Persistence.**
   - Kill HomeDeck and start it again.
   - PASS: within 30s of `library-open` appearing, `recents-state` reads the
     same Name as at the end of gate 2.
4. **Clear** (FAIL @ bd112db: Clear Recents was not reachable; fixed).
   - **By UIA:** Invoke `settings-open`, then Invoke AutomationId
     `settings-clear-recents` (Button, Name `Clear Recents`, shown only
     while Settings is open). Then `{ESC}`.
   - PASS: `recents-state` reads `count=0 first=`, and
     `settings-clear-recents` is gone after `{ESC}`.
   - Launch one game again so the count is 1.
   - **Immediate Enter from a Library tile** (FAIL @ a6ab566; fixed): with
     a Library game focused, Invoke `settings-open` and send `{ENTER}` at
     once, with no wait. PASS: no game launches, `recents.json` is
     unchanged, and `recents-state` is unchanged.
   - **By keys, from a fresh Settings open:** with a Library game focused,
     Invoke `settings-open`, then `{DOWN}` then `{ENTER}` at once, with no
     settle wait (FAIL @ a6ab566; fixed).
     - Clear Recents is the first D-pad stop in Settings. Down/Up (D-pad or
       arrows) walk the rows, and Enter or A activates the focused row.
     - There is no confirm step.
     - Clear Recents is disabled (skipped by the D-pad) while Recents is
       empty.
   - PASS: `recents-state` reads `count=0 first=`.
   - `recents.json` has `"entries":[]`.
   - Kill and relaunch HomeDeck: `recents-state` still reads
     `count=0 first=`.
   - Take a screenshot after `{DOWN}`: Clear Recents shows the focus ring.
5. **No Recents work while empty.**
   - On a fresh empty profile at cold rest, there is no `recents-state` and
     no `recents.json`.
6. **Settings transitions** (FAIL @ 59b3611: `settings-clear-recents` was
   sometimes missing after opening Settings from a Library folder game, and
   one tree query hit E_UNEXPECTED with 2 WM_NULL probes over 1000 ms;
   fixed).
   - Run a background WM_NULL prober throughout (250 ms cadence, 1000 ms
     timeout).
   - In a Library folder with a game focused (`game-art-state` reads
     `game=...`), do 20 cycles: Invoke `settings-open`, poll with a
     whole-tree FindAll until `settings-open` is hidden, then `{ESC}`, and
     poll until `settings-open` is back. Then do 20 more from Home with a
     game focused.
   - PASS: every cycle opens and closes. In every FindAll where
     `settings-open` is hidden, `settings-clear-recents` is present. The
     folder and the focused game remain after each close. There are 0 UIA
     COM errors and 0 hung probes.

## Regression gates (must still pass)

### M60 four gates, run twice

Run the M60 empty-rescan harness twice, per
`docs/proof/m60-ally-checklist.md`. Do not delete the breadcrumb file
between runs. Each run needs all of these:

- AID `library-empty-rescan` Invoke.
- `library-rescanning` busy seen during Invoke.
- Populate within 90s with path=rescan (`dart_empty_rescan`, then
  `dart_epic_fixture_sync added>0`).
- No `library-rescanning` at cold empty rest.

### M61 gates 1–3 and 6

Per `docs/proof/m61-ally-checklist.md`:

- Gates 1–3: Open appears within 8s.
- Gate 6: WM_NULL answered, and less than 1000ms CPU per 2s sample.

### M62 autostart on and off

Per `docs/proof/m62-ally-checklist.md` gates 2–3.

- Toggle `settings-autostart` on: the Run value and `startAtSignIn` are
  set.
- Toggle it off: both are gone.
- **Leave it off.**

### M63 no hung probes

Per `docs/proof/m63-ally-checklist.md` gates 1–2. **hung = 0** during bare
`p` and during the empty-rescan Rescan all.

### M64 automated paging

Per `docs/proof/m64-ally-checklist.md` gates 1, 2, 4 (SendKeys / Invoke
only), 5 and 6.

### M65 art state, including initial focus

Per `docs/proof/m65-ally-checklist.md` gates 1, 1b (initial focus leaves
`pending` within 5s with no focus move, on a new and on a cached folder),
3 and 7.

### M66 breadcrumbs and same-process second Invoke

1. **Breadcrumbs.** In each M60 run's tail, from its last
   `kick_session_begin seq=N`, there must be:
   - `empty_rescan_request_armed seq=N`;
   - a `kick_empty_rescan_invoke_method_*` request kick;
   - `dart_empty_rescan_acked seq=N via=channel`.
2. **Same-process second Invoke.** Start HomeDeck with
   `HOMEDECK_STORES_FIXTURE_ONLY=1`, an empty profile, and every
   `HOMEDECK_*_ROOT` pointing at empty folders except `HOMEDECK_EPIC_ROOT`
   (2 items). The fixture-only switch turns off real store discovery, so
   the Ally's real games stay out.
   - Invoke `library-empty-rescan`. It populates via path=rescan.
   - Wait for `scan_end rescan_all`.
   - Invoke `library-open` and `library-folder-open`, then send
     `{DELETE}` `{ENTER}` (with `{LEFT}` before each later one) until
     `library-folder-page` reads `of 0`. `library.json` keeps the last
     non-empty apps on disk by design, so do not wait for it to empty.
   - `library-empty-rescan` comes back (`{ESC}` to the Library root if
     needed). Invoke it again in the same process.
   - PASS:
     - The second Invoke populates within 90s via path=rescan, and
       `library.json` gets back to 2 apps.
     - Its `kick_session_begin` seq is higher than the first's.
     - Both acks are `via=channel`.
   - Remove the fixture env afterwards and relaunch normally.

CI runs the same flows on every push: `tool/windows_recents_smoke.ps1`
(gates 1–5 with fixture games) and
`tool/windows_empty_rescan_stress.ps1` (M66 second Invoke in all 10
iterations).

## Report

For each gate, report PASS or FAIL and include:

- the `recents-state` Names with timestamps, the `recents.json` contents,
  and the drawer screenshots;
- populate ms, sawBusy, path and breadcrumb tail for every M60 run, plus
  the second-Invoke seq and ack lines;
- the M61 Open timings, M62 Run-value reads, M63 probe stats, M64 page
  Names, and M65 `game-art-state` Names with timings;
- the harness log paths.

Do not merge.

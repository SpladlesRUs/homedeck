# M75-core Ally X checklist: Carousel and XMB Home layouts

Tip under test: the M75-core PR head. Record the full SHA and the EXE
SHA256 in the report. Before this change Appearance > Layout offered only
Standard; Carousel and XMB read "Coming soon" and could not be picked. Now
all three can be picked, apply live, persist in `library.json`
(`layoutSelection`) and survive relaunch. Layouts change **Home only**; the
Library tab is the same in every layout. See `docs/DECISIONS.md`
("M75-core").

Everything below is automatable: UIA Invoke / Find, SendKeys through the
runner's bare-key hook (arrows, Enter, Esc, `-`, `y`, `d`), screenshots and
WM_NULL probes. Physical controller presses (LB / RB, Start) are out of
scope; LB / RB page jumps are covered by widget tests.

## Peers

| AutomationId | Kind | x slot | Effect |
| --- | --- | --- | --- |
| `home-layout-state` | Text | 90 | Name `layout=<standard\|carousel\|xmb> [category=<id> ]focus=<id> index=<n>/<total> game=<title>`; hidden while another tab is shown |
| `appearance-layout-standard` | Button | 91 | Home layout Standard |
| `appearance-layout-carousel` | Button | 92 | Home layout Carousel |
| `appearance-layout-xmb` | Button | 93 | Home layout XMB |

- `index` is 1-based within the row (Carousel, Standard: pinned games in
  Home slot order) or within the focused XMB column; `0` when nothing in
  it is focused (Standard: `focus=now-playing index=0/<pins>`).
- XMB `category` is `home`, `recents`, `library:<folder>` (spaces as `_`)
  or `settings`; Settings items have `focus=xmb-action:<name>` (settings,
  layout, theme, search, recents).
- The `appearance-layout-*` buttons show with the M71 `appearance-*` peers.
  Read every Name with a fresh `FindFirst` (Children scope is enough).

**Responsiveness probe** (same as M63/M71): a background runspace calls
`SendMessageTimeout(hwnd, WM_NULL, 0, 0, SMTO_ABORTIFHUNG, 1000, &r)` every
250ms for the whole run. A probe that returns 0 is **hung**. Report probes,
hung, max latency and the slow (≥100ms) list.

**Latency.** For each key in a latency run: ms from SendKeys until the
`home-layout-state` Name changes. Report median and max.

**Launch.** Before each launch, record the line count of
`%TEMP%\homedeck-m63-scan-trace.txt`; after it, exactly one new
`launch_dispatch` and one `launch_result ok=true`, and `recents-state`
`first=` names the game.

## Setup

1. Back up the real profile: stop HomeDeck and rename
   `%APPDATA%\Horton Press\HomeDeck` to `HomeDeck.m75-backup`. Restore it
   in a `finally` at the end (and before the M69 "real profile" gate).
2. Launch `homedeck.exe --skip-first-run`. Focus HomeDeck, SendKeys `s`
   (Steam) and `p` (Start Menu), waiting until the `library.json` apps count
   is stable for 5s after each.
3. Pin **at least 22** games to Home, Steam games with art first (Library
   folder → focus → Invoke `game-detail-open`, `game-detail-pin`,
   `game-detail-back`, `{RIGHT}`). Record the pinned names in Home order.
   Include at least two Steam games that launch without a launcher prompt
   (L1, L2) and one local Start Menu app that stays open (L3, e.g.
   Notepad).
4. Stop and relaunch HomeDeck so it opens on Home.

## PASS gates (all required)

1. **Standard default.** `home-layout-state` matches `^layout=standard
   focus=\S+ index=\d+/<pins> `. Screenshot `m75_standard.png`.
2. **Switch to Carousel (UIA).** Invoke `appearance-layout-carousel`.
   Within 2s: `layout=carousel ... index=1/<pins>`, and `library.json`
   `layoutSelection` is `carousel`. Screenshot `m75_carousel.png`: one row
   of large covers, the focused one bigger and centred with its title
   under it, hero of the focused game behind (M65), the M71 ring.
3. **Carousel D-pad.** `{LEFT}` at the first tile: index stays 1. `{RIGHT}`
   ×2: `index=3/<pins>` with the third pin's title. `{DOWN}`: unchanged.
   Then **Right x20 latency** from index 1: every key changes the Name,
   **0 hung**, report median / max. The row stops at the last tile (no
   wrap).
4. **Carousel launch.** Focus L1, wait 2s, `{ENTER}`: one
   `launch_dispatch`, L1 in the foreground, `recents-state first=<L1>`.
   Close it and bring HomeDeck back: `home-layout-state` still names L1.
5. **Carousel detail / search / menu.** `-` opens the detail page
   (`game-detail-state game=<L1>`); `{ESC}` returns to the same tile
   (same Name as before). `y` opens Search (`search-state` appears),
   `{ESC}` ×2 closes it back on the same tile. `{+}` opens the tile menu
   (screenshot), `{ESC}` closes it.
6. **Switch to XMB keeps focus.** Invoke `appearance-layout-xmb`:
   `layout=xmb category=home focus=<L1's id> ... game=<L1>`. Screenshot
   `m75_xmb.png`: original category glyphs (no console-maker art or names),
   the Home column's list with cover thumbnails and titles.
7. **XMB D-pad and B.** `{UP}`: index −1. `{RIGHT}`: `category=recents`
   (L1 first). `{RIGHT}`: a `category=library:` column, `{DOWN}`: index 2.
   `{RIGHT}` until `category=settings focus=xmb-action:settings`; one more
   `{RIGHT}` stays. `{LEFT}`: back on the Library column at index 2 (row
   remembered). `{ESC}`: index 1 of that column. `{ESC}`: `category=home`
   on the row it had. `{ESC}`: `category=home index=1/`. **Down x20
   latency**: report median / max, **0 hung**.
8. **XMB launch and Settings items.** On the Home column focus L2,
   `{ENTER}`: one `launch_dispatch`, `recents-state first=<L2>`. Then
   Settings column → `{DOWN}` to `focus=xmb-action:layout`, `{ENTER}`:
   the Layout panel opens (screenshot), **no** `launch_dispatch`; `{ESC}`
   closes it.
9. **Back to Standard.** Invoke `appearance-layout-standard`: the same game
   is focused (`game=<L2>`), the paged grid is back; `{RIGHT}` moves.
   Launch L3 (local app) with `{ENTER}`: one `launch_dispatch
   path=exe`, fullscreen on launch, restore on exit (M72 gate 6).
10. **Relaunch keeps the layout.** Invoke `appearance-layout-xmb`, stop
    HomeDeck, relaunch: within 15s `home-layout-state` starts
    `layout=xmb category=`; `{DOWN}` moves.
11. **Panel with keys.** Start → Customize Home → Layout selection (or the
    XMB Settings → Layout item): the three rows are Standard, Carousel, XMB
    with no "Coming soon"; `{DOWN}` + `{ENTER}` applies at once (Name
    changes while the panel is open), `{ESC}` closes it and focus lands on
    a visible tile.
12. **Library unchanged.** In Carousel and in XMB, open the Library tab:
    `home-layout-state` disappears, `library-folder-open` / paging work as
    in M64 gate 1. Back on Home, the layout and its focus are as left.

13. **Jump back in per layout (M76).** With at least two Recents: in
    Carousel the strip shows above the row; `{UP}` from the row gives
    `jump-back-state count=<n> focus=<most recent id>` with
    `home-layout-state` unchanged, `{RIGHT}` moves, `{ENTER}` relaunches
    that game once (one `launch_dispatch`, order flips, card stays
    focused), `{DOWN}` gives `focus=none` and the row tile has the ring
    again. In XMB there is no strip and no `jump-back-state`; the
    `category=recents` column lists the same games in the same order.
14. **Resume per layout (M74).** For Standard on a pin, Standard on a strip
    card, Carousel on a row tile, Carousel on a strip card and XMB on a
    Library-only game: use the `HOMEDECK_POWER_TEST` hook only (no sleep or
    display-off tests). `power-state` ends `heal=ok`, and
    `home-layout-state` / `jump-back-state` read the same as before the
    sleep. `{ENTER}` after the resume launches that same game.

15. **Collections per layout (M73).** With one collection of two games
    and one empty collection: in XMB a `category=library:<name>` column
    for the first sits after the store folders (the empty one is absent),
    `{DOWN}` walks its two games and `{ENTER}` launches once. In Carousel
    and XMB, `{+}` on a game tile shows Add to collection (and no Move /
    New page / Refresh Home), and choosing it opens the picker for that
    game (`collections-state ... ui=picker`).

**0 hung probes** over the whole run.

### Focus follow-up to the Ally failure at 8db7074

Record full SHA and the complete `home-layout-state` before and after each
transition. These checks supplement the gates above:

1. XMB with seeded Recents: visit Access at 9/23 first, move Up to Isaac
   at 7/23, Right to Recents, Right to Native Library (Access 1/N), Down
   once, Esc to Access at the top, then Esc back to Home.
   Require Isaac at 7/23, the visible ring on Isaac and Enter launching
   Isaac once; Access at 9/23 is a failure. Repeat via Settings and back.
2. In Carousel and XMB, record a Home game, open Library, enter a folder,
   select a different pinned game, then return Home through the dock.
   Require exactly the recorded Home game / index and ring; EmuDeck at
   13/23 is a failure unless it was the recorded selection. Enter must
   launch the restored game once.
3. Start / tile menu on Carousel and XMB: no Move, Reorder, New page or
   Refresh Home; Add to collection still works. Standard retains Move on
   a pin.
4. XMB Home: record a pinned game, navigate through the other columns to
   Settings → Layout, select Standard and close the panel. Require the
   recorded Home-column game, its ring and one launch on Enter; landing
   on Now Playing is a failure. Switch back to XMB and retain that game.

Keep all previously passing launch, latency (under 100ms), Collections,
Jump back in, power-hook and regression gates. M60 stays strict on both
runs: `library-empty-rescan` AutomationId, `sawBusy=True` during Invoke,
populate within 90 seconds via rescan with no Epic fallback, and no
`library-rescanning` peer at cold empty rest.

#### Follow-up after the 7af968f smoke

The exact Recents → Native Library → Down → Esc → Esc sequence above is
required, including a screenshot of the returned ring. Do not confirm if
the id/index/ring differs from Isaac. Delayed accessibility-focus callbacks
from the departing column are covered locally; keep Settings Back, both
Library dock round trips, Move gating and Settings → Standard in the smoke.

The strict 20-key latency gate includes the first key after the established
layout-settle step and requires **every sample below 100ms**, including the
maximum. Record all samples, median/max and hung probes; a settled repeat
does not replace a failing strict run. If it fails, run a separate diagnostic
repeat with `HOMEDECK_LAYOUT_TIMING=1` set before starting HomeDeck. The
shared native trace then records `layout_nudge`, Dart `layout_focus`,
`layout_frame focus_to_frame_ms`, and native `layout_peer nudge_to_peer_ms`
plus `update_ms`; `layout_focus_ignored` identifies obsolete column callbacks.
Diagnostics are off by default. Clear the variable and retain the original
untraced strict gate as the acceptance result.

M60's 7af968f harness observed busy only after Invoke returned, so its
**busy-during-Invoke gate remains unverified**. The next smoke must prewarm
an independent UIA observer thread and the Invoke thread, synchronize their
start, and record a shared monotonic clock for Invoke entry/return and each
busy observation. Require a positive `library-rescanning` observation whose
timestamp is strictly inside the Invoke interval. A post-return sample,
even while scanning continues, does not pass; if the observer cannot sample
inside that interval, report the gate unverified. Do not extend Invoke with
an artificial delay or loosen the 90-second / no-fallback / cold-rest gates.

## Regression gates (must still pass, all with the bypass)

### d220e07 follow-up: keep raw timing and split its stages

The 40 d220e07 strict samples remain FAIL. Its separate native timings
(0–32ms nudge-to-peer) do not replace the external interval (312–594ms).
The retained helpers do a fresh `FromHandle(...).FindFirst(Descendants, AID)`
and current Name read on each poll. There is no timed post-send sleep; the
old samples do not identify SendKeys versus query versus rendering cost.

Use a separate diagnostic repeat that records the full raw interval, SendKeys
call duration, every UIA query's start/end, cumulative/max query time, poll
count, remaining wait/match time and approximate observer/product CPU and
working set. `tool/windows_layout_timing.ps1` provides this measurement while
retaining the caller's original Send/Read/match strategy. Do not cache a peer,
switch to another observer or subtract query cost to manufacture a strict
pass. Preserve the original raw samples and exact all-sample <100ms gate.
CI's stage CSVs are diagnostic evidence, not the strict device acceptance.

With `HOMEDECK_LAYOUT_TIMING=1`, `layout_frame` includes an engine frame
number and `layout_raster` reports that frame's build/raster/span durations.
Join exact frame numbers; do not equate a post-frame callback with completed
raster or physical scanout. Record separate timestamped ring screenshots or
visual probes and their capture cost; a screenshot taken after state changes
does not establish the instant pixels first appeared. Compare matched runs
with the same profile, lookup strategy and workload. Keep tracing off for
strict acceptance and never replace a failed untraced run with diagnostics.

Also repeat Standard Home Armello → Search Native folder result → Esc back
to Library root → Home dock: require original Armello pin/ring and one correct
launch. This failed on main and PR83 before the scoped Search bookmark fix.
Do not conflate that inherited case with the already passing Isaac fix.

For the separate Search typing/folder/detail regression, record controller
connection state and `search-state` before Enter. A connected controller
intentionally keeps `keyboard=on`; Enter then presses its selected key
(`q` at first), even after physical typing. Back once must hide the
keyboard before Enter opens the focused result. Keep the no-controller
expectation only in a verified no-controller setup. PR80 a2cf5a0's
`query=nativeq` failure follows this different sequence; its dependent
folder/detail failures require a fresh, correctly prepared check.

Remove focus/page restoration is coordinated separately with the media
worker; M60 still requires the genuine during-Invoke proof above, without
any speculative publication or artificial Invoke delay.

### M60 four gates (run twice)

Run the M60 empty-rescan harness unchanged (preserve-sawBusy, fresh empty
profile, `--skip-first-run`), twice:

1. `INVOKED_VIA=library-empty-rescan` (AutomationId Invoke, not Name
   fallback).
2. `library_rescan_busy_chrome`: `sawBusy=True` during Invoke
   (`library-rescanning` / Name `Rescanning libraries...`).
3. Populate within 90s of Invoke without the Epic fallback (`path=rescan`).
4. No `library-rescanning` / `HomeDeckLibraryRescanningUiaPeer` at cold
   Empty, at empty rest, or in the post-smoke dump.

### M72 launch off the UI thread

Per `docs/proof/m72-ally-checklist.md` gates 1 (tile Enter), 3 (detail
Play) and 4 (Recents drawer), in **Standard** layout: 0 WM_NULL timeouts,
one `launch_dispatch thread=worker`, one game process, game in the
foreground. Repeat gate 1 once in **Carousel** (Home tile Enter).

### M71 appearance smoke

Per `docs/proof/m71-ally-checklist.md` gates 1–8 (Invoke peers) with the
layout on **Carousel**: each change shows on screen, persists and survives
relaunch; `appearance-reset` also returns the layout to Standard
(`home-layout-state layout=standard`).

### M63 no hung probes

Per `docs/proof/m63-ally-checklist.md` gates 1–2: **hung = 0** during bare
`p` and during the empty-rescan Rescan all.

### M68 detail open / back

Per `docs/proof/m68-ally-checklist.md` gates 1, 3 and 4 (Standard).

## What to watch

- Carousel / XMB focus moves are a Name change plus an `AnimatedPositioned`
  slide; on the Ally a Right x20 median should sit near the Standard grid's
  (the CI runner logs both layouts' figures). Report any key that takes
  over 500ms.
- The hero behind Carousel / XMB is the M65 crossfade; with dynamic
  borders on, the ring colour follows the focused game in both layouts.
- After a launch returns (local .exe restore), focus is still on the
  launched game in every layout.

## Report

For each gate, PASS or FAIL with the UIA Names read (`home-layout-state`,
`recents-state`, `game-detail-state`, `search-state`), the new `launch_*`
trace lines per launch, probe stats (probes, hung, max, slow list) and the
latency medians / maxes. Add the screenshots, the M60 gate lines for both
runs, the regression gate results and the harness JSON/log paths.

Do not merge.

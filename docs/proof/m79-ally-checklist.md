# M79-core Ally X checklist: Home edit mode behind a pencil icon

Tip under test: the M79-core PR head. Record the full SHA and the EXE
SHA256 in the report. Before this change Home could only be edited from the
Start tile menu (Move, Remove from Home, New Home page) or the hidden `M`
key. Now a pencil on the Home top bar opens Home edit mode. See
`docs/DECISIONS.md` ("M79-core").

Back up and restore the real profile in a `finally` block. Keep focus on
HomeDeck and test games, never on Windows admin tools. Leave autostart off.
Everything below is automatable: UIA Invoke / Find, SendKeys through the
runner's bare-key hook (arrows, Enter, Esc, Delete, PageUp / PageDown, `y`),
screenshots and WM_NULL probes. Physical controller presses (A / B / X / Y,
LB / RB) are optional extras; widget tests cover them.

## Peers

| AutomationId | Kind | x slot | Effect |
| --- | --- | --- | --- |
| `home-edit-state` | Text | 130 | Name `edit=<on\|off> picked=<id\|none> focus=<id\|pencil\|bell\|bar:<item>\|strip:<id>> page=<n> pages=<n> layout=<id> home=<slot>:<id>\|…`; shown on Home with content, hidden on other tabs, under Settings and the detail page |
| `home-edit-button` | Button | 131 | Toggles edit mode (hidden while an overlay is up) |
| `home-edit-done` | Button | 132 | Leaves edit mode (edit mode only) |
| `home-edit-remove` | Button | 133 | Removes the focused tile from Home |
| `home-edit-add-page` | Button | 134 | Appends an empty page and shows it (Standard only; absent in Carousel / XMB) |
| `home-edit-remove-page` | Button | 135 | Removes the page on screen if empty (Standard only; absent in Carousel / XMB) |
| `home-edit-media` | Button | 136 | Manage Media for the focused game (M77 panel) |
| `home-edit-layout` | Button | 137 | Appearance > Layout (M75) |

**Responsiveness probe** (as M63/M71): a background runspace calls
`SendMessageTimeout(hwnd, WM_NULL, 0, 0, SMTO_ABORTIFHUNG, 1000, &r)` every
250ms for the whole run. Report probes, hung, max latency and the slow
(≥100ms) list. **hung must be 0.**

Count launches with the runner trace (`launch_dispatch ` lines in
`%TEMP%\homedeck-m63-scan-trace.txt`) and the game process list.

## Edit-mode gates (Standard layout, real library, 20+ pins over 2+ pages)

1. **Reach the pencil.** From a top-row tile, `{UP}` (Recents empty) lands
   on the pencil: `focus=pencil`, the pencil shows a ring, the tile ring is
   gone. With Recents seeded: `{UP}` enters Jump back in, a second `{UP}`
   reaches the pencil. `{RIGHT}` → `focus=bell`, `{LEFT}` → pencil,
   `{DOWN}` → the same tile. Screenshot the focused pencil. Also click the
   pencil with the mouse/touch once.
2. **Enter / leave.** `{ENTER}` on the pencil: `edit=on`, banner "Editing
   Home — A: pick up / B: done", tiles outlined, pencil filled, focus back on
   the tile. Exactly one toggle per press (no on/off flicker over 2 s).
   `{ESC}` leaves (`edit=off`). Re-enter via `home-edit-button` Invoke, then
   leave via `home-edit-done`, and once via pencil + `{ENTER}` again.
3. **Move within a page.** `{ENTER}` picks the focused tile (`picked=<id>`,
   lifted with a thick border); `{RIGHT}{DOWN}` carries it; `{ENTER}` drops.
   `home=` and `library.json` `home.slots` show the swap at once.
4. **Move across pages.** Pick a page-1 tile in the last column; `{RIGHT}`
   carries it to page 2 column 1 on the same row; `{PGDN}` / `{PGUP}` carry
   it a page. Drop on page 2. Screenshot mid-carry.
5. **Cancel.** Pick, carry three steps, `{ESC}`: every slot is back as it
   was (compare `home=` before / after); edit mode stays on.
6. **Remove.** `{DELETE}` and `home-edit-remove` each take one tile off Home;
   the game is still in Library (and `library.json` `apps`); focus sits on
   the empty slot. Physical X does the same.
   **Controller edit-bar regression:** select a game, Up to the edit bar,
   Right to Remove, then A / Enter. Remove must stay ringed (no neighbouring
   game selected). Down returns to the exact emptied cell; B / Done leaves
   editing on that cell. Repeat for a pinned collection (it stays in Library),
   first and last top-row columns of page 1 and page 2, and a last remaining
   Home pin (Home becomes empty cleanly). Compare X removal as a control.
   Pointer Remove from the final bottom-row cell of each page must also
   keep that emptied cell selected (Up from there first navigates other rows).
   Fresh focus on the same remembered tile or another visible tile must clear
   the bar's Done / Remove selection and select that tile instead; repeat for
   game and collection accessibility focus and actual keyboard focus. A must
   pick up the tile, not run Done. Status-only redraws must keep intentional
   bar focus until a fresh tile focus event or navigation action occurs.
   Pick / move / B-cancel that tile and verify the restored position. Relaunch
   and verify removed pins stay removed. Require zero new launch dispatches
   during all editing actions.
7. **Pages.** `home-edit-add-page`: `pages` +1, the new empty page shows.
   `home-edit-remove-page` there: `pages` −1. On page 1 and on a page with a
   tile, Remove page refuses with a message and changes nothing.
8. **Media.** Focus a game, `home-edit-media` (or the bar's Media row): the
   M77 panel opens for that game (`media-state` names it); `{ESC}` returns
   to edit mode on the same tile. Bare `y`, Invoke `search-open` and the
   dock search button in edit mode open neither Search nor Media.
9. **Layout.** `home-edit-layout` opens Appearance > Layout; pick Carousel,
   then Standard; edit mode is still on.
10. **Nothing launches.** Throughout gates 2–9, and with an extra
    `{ENTER}` x10 burst on tiles (pick / drop) and on Now Playing in edit
    mode: **0 new `launch_dispatch`**, no game process starts. `-` and the
    Start menu do nothing in edit mode.
11. **Persistence.** Leave edit mode, kill and relaunch HomeDeck: `home=`,
    `pages=` and `library.json` (`home.slots`, `home.extraPages`) match the
    last edit. Then outside edit mode `{ENTER}` on a tile launches it
    exactly once.
12. **Tile menu Move.** Start / `+` on a tile → Move: `edit=on
    picked=<id>`; `{RIGHT}{ENTER}` drops it and leaves edit mode (old Move
    flow). Tile menu Remove from Home and New Home page still work.
13. **Jump back in hidden while editing.** With Recents seeded, enter edit
    mode in Standard and in Carousel: the strip is gone from the screen
    (screenshot at ≥2 s) and `jump-back-state` is absent; Done brings both
    back.
14. **Carousel / XMB.** In each layout the pencil shows and is reachable
    (Carousel: Up from the row or from the strip; XMB: Up from the top of
    the list). Edit mode offers Done / Remove / Media / Layout only, and
    `home-edit-add-page` / `-remove-page` are not in the UIA tree; A does
    nothing; `{DELETE}` removes a pinned game; nothing launches.

## Regression gates (must still pass)

### M60 four gates (empty-rescan populate), run twice

Run the M60 empty-rescan harness unchanged (preserve-sawBusy, fresh empty
profile, `--skip-first-run`), twice:

1. `INVOKED_VIA=library-empty-rescan` (AutomationId Invoke, not Name
   fallback).
2. `library_rescan_busy_chrome`: `sawBusy=True` during Invoke
   (`library-rescanning` / Name `Rescanning libraries...`).
3. Populate within 90s of Invoke without the Epic fallback (`path=rescan`).
4. No `library-rescanning` / `HomeDeckLibraryRescanningUiaPeer` at cold
   Empty, at empty rest, or in the post-smoke dump. Also no
   `home-edit-state` / `home-edit-button` at cold Empty or empty rest.

Record Invoke entry / return and the first busy observation on one clock
with a concurrent observer; do not weaken or substitute these gates.

### M72 launch off the UI thread

Per `docs/proof/m72-ally-checklist.md` gates 1 (tile Enter), 2 (Enter
twice: one dispatch) and 4 (Recents drawer), each with 0 probe timeouts,
run after leaving edit mode at least once.

### M76 Jump back in strip

Per `docs/proof/m76-ally-checklist.md`: order after two launches, `{UP}`
into the strip, `{ENTER}` relaunches once, `{ESC}` back to the same tile.
New: `{UP}` from a strip card goes to the pencil (`jump-back-state
focus=none`, `home-edit-state focus=pencil`); `{DOWN}` returns to the grid
tile. The strip is hidden while editing and back after.

### M73 collections tile menu

Per `docs/proof/m73-ally-checklist.md`: Library tile menu `+`, D-pad to Add
to collection, Enter opens the picker; pick a collection and verify
membership; rename / remove paths unchanged.

### Settings-over-Library key leak

From a focused Library folder tile, Invoke `settings-open` and SendKeys
`{ENTER}` at once: Settings stays open and nothing launches. Then
`{DOWN}{ENTER}`: still in Settings, nothing launches. Five rounds each with
Recents empty and seeded (as `tool/windows_settings_focus_smoke.ps1`).
Repeat the immediate-Enter round once from Home with the pencil focused:
nothing launches.

## Native trace acceptance (separate from device input acceptance)

- Run the synthetic native trace queue/helper and consumer completeness tests.
  A stalled sink must bound queued payload to 1 MiB / 1,024 records, join its
  worker and terminate its owned helper on shutdown. FIFO and original event
  timestamps must remain intact. These injected checks do not prove device I/O.
- For every no-launch gate, retain the `native-trace-state` snapshot and trace.
  Missing metadata/file/commits, pending or failed writes, dropped records,
  counter mismatch or changed history must fail acceptance, never count as zero.
  Capture completeness and retain the native ledger mapping while the owned
  app is alive. After confirmed exit, reconcile final counters, commit records
  and the exact verified prefix without a live UIA reader. Late dispatch,
  missing/pending/failed evidence or an incomplete ledger update must fail;
  retain the verified copy even on failure. A genuine late or early
  `HWND missing - restarting` marker must still fail the no-restart check.
- Repeat Settings-open followed immediately by Down / Enter from Home and
  Library, then clear seeded Recents and restart. Retain focus snapshots and
  persisted Recents state. The native reentrant-publication test is a synthetic
  ordering control; verify actual Windows delivery separately.

## What to watch

- Widget regressions deliberately replay retained accessibility callbacks for
  removed/off-page tiles, with fresh-focus controls. These injected checks
  do not establish native Windows UIA delivery or replace device acceptance.
- The pencil's Enter arrives twice (hook + Flutter); edit mode must toggle
  once per press. Report any press that leaves `edit=` unchanged or flips
  it twice.
- Enter right after `home-edit-button` Invoke (before Dart reports) must
  not launch the tile behind it.
- Carrying across pages: the page dots follow the carried tile; on the
  Ally a `{RIGHT}` carry step should feel as fast as a normal focus move
  (each step writes `library.json` synchronously — report any step over
  200ms).
- After removing the last pin, Home falls back to the empty call to action
  and the pencil hides (no stuck edit mode).

## Report

For each gate: PASS / FAIL, the `home-edit-state` Names read (before /
after each action, with timings), `library.json` `home` before / after,
new `launch_*` / `home_edit` trace lines, game process lists, probe stats
and screenshots. Add the M60 gate lines for both runs, the regression
results and the harness JSON / log paths.

Do not merge.

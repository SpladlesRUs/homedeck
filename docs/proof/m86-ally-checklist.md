# M86 Ally X checklist: pin a collection to Home, reorder a collection

Tip under test: the M86 PR head. Record the full SHA and the EXE SHA256 in
the report. New: a collection can be pinned to Home (a second Home slot
kind, `collection:<id>`), opened from Home with A and left with B back to
the same tile, moved and removed in Home edit mode, and its games can be
reordered with the D-pad. See `docs/DECISIONS.md` ("M86").

Coordinator runs this on the frozen PR tip. Do not merge first.

## Rules (as M83 / M85)

- Profile safety: stop HomeDeck, rename `%APPDATA%\Horton Press\HomeDeck`
  to `HomeDeck.m86-backup`, and in a `finally` stop HomeDeck, delete the
  test profile and rename the backup back. Leave autostart off and check
  that the Run key is unchanged.
- Fresh profile: every gate below starts from a fresh, empty profile, and
  every launch uses `--skip-first-run` (or `HOMEDECK_SKIP_FIRST_RUN=1`).
  Import the real library with Rescan all (or bare `s`) after the M60
  gates.
- Controller-only: drive everything with D-pad / A / B / X / Y / Start /
  `-` (SendKeys arrows / Enter / Escape / `=` / `-` through the runner
  hook) or the UIA peers below. No mouse.
- Keep focus off Windows admin tools. Never sleep the Ally or turn its
  display off.
- Responsiveness probe, the whole run: `SendMessageTimeout(hwnd, WM_NULL,
  0, 0, SMTO_ABORTIFHUNG, 1000, &r)` every 250 ms. Report probes, hung, max
  latency and the slow (≥100 ms) list. **hung must be 0.**
- Count `launch_dispatch` lines in the trace for every gate. A gate that
  does not say "launches" must add none.

## Peers (x slots 190-196; 197-199 spare)

| AutomationId | Kind | x | Shown |
| --- | --- | --- | --- |
| `collection-home-state` | Text | 190 | once `collections.json` is read (library has games, no scan running), not under Settings / full-screen pages. Name `pins=<n> slots=<i>:<id>,… focus=<id\|none> where=<home\|library\|folder\|none> pinned=<yes\|no\|-> reorder=<off\|i/n> last=<action> order="<game>"\|…` |
| `collection-home-pin` | Button | 191 | a collection is focused (Library root folder, open folder or Home tile) and not on Home |
| `collection-home-unpin` | Button | 192 | the focused collection is on Home |
| `collection-home-open` | Button | 193 | a Home collection tile is focused (not in edit mode); Enter is then one consumed confirm |
| `collection-reorder` | Button | 194 | Library, the focused collection has ≥2 games |
| `collection-reorder-drop` | Button | 195 | while a game is carried |
| `collection-reorder-cancel` | Button | 196 | while a game is carried |

The M73 `collections-state` options detail now names the row:
`ui=options row=rename|pin|unpin|reorder|delete`.

New trace lines: `collection_home_pin`, `collection_home_unpin`,
`collection_home_open`, `collection_home_back`, `collection_reorder_start`,
`collection_reorder_move`, `collection_reorder_drop`,
`collection_reorder_cancel`, and `enter_confirm
target=collection_home|collection_reorder` from the runner.

## PASS gates

Setup for 1-6: fresh profile, `--skip-first-run`, Rescan all. In the
Library, make a collection "Racing" with at least four games (detail page
→ Add to collection, or Start → Add to collection on each game), in a
known order. Pin two or three games to Home too.

1. **Pin from the folder menu.** On the Library root focus the Racing
   folder, `-`: the options sheet reads Rename / Pin to Home / Reorder
   games / Delete collection (`collections-state ... ui=options
   row=rename`). Down to `row=pin`, `{ENTER}`. The trace has one
   `collection_home_pin id=<id> slot=<n>`; `collection-home-state` reads
   `pins=1 slots=<n>:<id> ... pinned=yes last=pin`; focus stays on the
   folder; `library.json` `home.slots` has `"collection:<id>"` at index
   n. No launch. Screenshot the Library.
2. **The Home tile, A and B (Standard).** Dock Home. The Racing tile shows
   the box-art mosaic of its first four games and "Racing · <count>"
   (screenshot). D-pad onto it: `home-edit-state focus=collection:<id>`,
   `collection-home-open` present. `{ENTER}`: one `enter_confirm
   target=collection_home`, one `collection_home_open`, the Library opens
   Racing with its first game focused, 0 `launch_dispatch`. `{ESC}` (B):
   `collection_home_back id=<id> on_home=yes`, Home on the same page with
   the Racing tile focused. Repeat with `collection-home-open` Invoke.
3. **Carousel and XMB.** Appearance → Layout → Carousel: the Racing tile
   is in the row in slot order, the title reads "Racing" and the subtitle
   "Collection · N games". `{ENTER}` opens the folder, `{ESC}` returns to
   it (`home-layout-state focus=collection:<id>`). Same in XMB (Home
   column). Jump back in and the Recents drawer list games only. Back to
   Standard.
4. **Home edit mode.** Pencil (Up + `{ENTER}`), D-pad to the Racing tile,
   `{ENTER}` picks it up (`home-edit-state picked=collection:<id>`),
   Left / Right carry it, `{ENTER}` drops: `home.slots` moved. `{ENTER}`
   again, a move, `{ESC}`: the slots come back. Then `{DELETE}` (X) on it:
   `collection_home_unpin from=home_edit`, the cell is empty, Racing is
   still a Library folder. 0 `launch_dispatch` in edit mode. Pin it again
   (gate 1) before 5.
5. **Rename and delete follow.** Library → Racing → `-` → Rename, type
   "Speed", Save: the Home tile reads "Speed · <count>" with no restart.
   Then `-` → Delete collection → `{ENTER}`: `collection_home_unpin
   from=delete` (or the slot simply empties when deleted from the
   Library), Home has no Speed tile and `library.json` has no
   `collection:` slot. Relaunch: Home is unchanged.
6. **Reorder.** New collection with ≥4 games. Library root → folder → `-`
   → Reorder games (or `collection-reorder`): the folder opens, the first
   game is carried (`reorder=1/<n>`, banner "Reordering · D-pad to move ·
   A: drop · B: cancel"). Right ×2, Down ×1 where possible: each step one
   `collection_reorder_move`; the folder shows the new order. `{ENTER}`:
   `enter_confirm target=collection_reorder`, `collection_reorder_drop
   ... changed=yes`, 0 `launch_dispatch`. Relaunch: the folder keeps the
   order (`collections.json`). Start again, move, `{ESC}`:
   `collection_reorder_cancel`, the order is as before. LB / RB and `=`
   do nothing while carrying.
7. **Existing profile loads unchanged.** Restore a pre-M86 profile copy
   (the backup, read-only copy) into a temp profile and launch with
   `--skip-first-run`: Home has the same tiles in the same slots, and
   `library.json` `home` is byte-identical after a relaunch with no edits.
8. **No new image work.** With Racing pinned, walk Home ↔ Library ↔ the
   Racing folder quickly for 60 s with the D-pad: no crash, no
   `amdxx64.dll` Application Error, probe 0 hung.

## Regression gates (must still pass, all with the bypass)

### M60 four gates (empty-rescan populate), run twice

Run the M60 empty-rescan harness unchanged (preserve-sawBusy, fresh empty
profile, `--skip-first-run`), twice:

1. `INVOKED_VIA=library-empty-rescan` (AutomationId Invoke).
2. `library_rescan_busy_chrome`: `sawBusy=True` during Invoke.
3. Populate within 90 s of Invoke without the Epic fallback
   (`path=rescan`).
4. No `library-rescanning` / `HomeDeckLibraryRescanningUiaPeer` at cold
   Empty, at empty rest, or in the post-smoke dump. Also no
   `collection-home-*`, `collection-reorder*`, `notifications-*` or
   `achievement-notify-state` peer at cold Empty or at empty rest.

Do not weaken or substitute these gates. Report the time from Invoke to
populate next to the M85 numbers. M86 adds nothing to the scan path.

### M78 gates 15 and 16 (return refresh)

Per `docs/proof/m78-ally-checklist.md`: one `achievements_return` then one
`achievements_refresh why=resume` per launch, never before the game took
the front, never during a scan; `achievements_game_front exe=` names the
game's exe.

### M85 gate 4

Per `docs/proof/m85-ally-checklist.md` gate 4: the achievement
notification opens the Trophies section; the first B closes the section
onto the page, the second B returns to where the bell was opened (once
from Home, once from inside a Library folder).

### M83 notifications

Per `docs/proof/m83-ally-checklist.md`, gates 1, 2, 7, 8 and 9.

### Settings over Library

Run `tool/windows_settings_transition_stress.ps1` unchanged. Settings
opens and closes every time, the folder and focused game survive each
close, 0 UIA COM errors, 0 hung probes. `collection-home-state` is not
in the tree while Settings is open.

### Home edit (M79)

Run `tool/windows_home_edit_smoke.ps1` unchanged (pencil via Up + Enter,
carry across pages, Delete removes, pages add / remove, media peer,
relaunch keeps order, 0 `launch_dispatch` in edit mode).

## Report

For each gate: PASS / FAIL, the `collection-home-state`,
`collections-state`, `home-edit-state` and `home-layout-state` Names before
and after each step (with timings), `collection_*` and `enter_confirm`
trace lines, the `home.slots` of `library.json` and the collection's
`games` from `collections.json` before and after, probe stats,
screenshots and log paths. Add the M60 gate lines for both runs and the
regression results.

Do not merge.

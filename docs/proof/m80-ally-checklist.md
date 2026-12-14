# M80-core Ally X checklist: fuzzy Global Search and recent searches

Tip under test: the M80-core PR head. Record the full SHA and the EXE
SHA256 in the report. Before this change Global Search (Y) only matched
titles that started with or contained the query, forgot every query, and
the on-screen keyboard had Latin letters and digits only. Now ranking
tolerates typos and initials, the last 8 queries that led somewhere show
when Search opens empty, and the keyboard has an accent row. See
`docs/DECISIONS.md` ("M80-core").

Back up and restore the real profile (including the new
`%AppData%\Horton Press\HomeDeck\search_history.json`) in a `finally`
block. Keep focus on HomeDeck and test games, never on Windows admin tools.
Leave autostart off. Everything below is automatable: UIA Invoke / Find,
SendKeys through the runner's bare-key hook (letters, arrows, Enter, Esc,
Backspace, `-`, `y`), screenshots and WM_NULL probes. Physical controller
presses (A / B / X / Y, LB / RB) are optional extras; widget tests cover
them.

## Peers

`search-state` (Text, x 51) keeps its M70 slots and gains two at the end:

```
query=<q> results=<n> focused=<title or recent query> keyboard=<on|off>[ key=<k>] recent=<n> mode=<recent|results>
```

`mode=recent` while the query is empty and there are recent queries; then
`focused=` is the focused recent query and A re-runs it.

| AutomationId | Kind | x slot | Effect |
| --- | --- | --- | --- |
| `search-recent-run` | Button | 140 | Re-runs the focused recent query (results show at once; nothing launches) |
| `search-recent-remove` | Button | 141 | Removes the focused recent query (and from `search_history.json`) |
| `search-recent-next` | Button | 142 | Next recent row |
| `search-recent-previous` | Button | 143 | Previous recent row |

The four recent peers show only while Search is open, on top and in
`mode=recent`. M70 peers (50–56) are unchanged; `search-result-activate`
in `mode=recent` re-runs the focused recent query too.

**Responsiveness probe** (as M63/M71): a background runspace calls
`SendMessageTimeout(hwnd, WM_NULL, 0, 0, SMTO_ABORTIFHUNG, 1000, &r)` every
250ms for the whole run. Report probes, hung, max latency and the slow
(≥100ms) list. **hung must be 0.**

Count launches with the runner trace (`launch_dispatch ` lines in
`%TEMP%\homedeck-m63-scan-trace.txt`) and the game process list. Search
history lines are `search_history_record`, `search_history_saved n=<n>`,
`search_recent_run`, `search_recent_remove`.

## Search gates (real library, 100+ titles if available)

1. **Typo ranking.** Bare `y`, then type each query with bare letters,
   `{BACKSPACE}` back to empty between queries, and read `focused=` (the
   first result) after the debounce. Use titles from the real library;
   for each record query → first result:
   - one letter missing (e.g. `armelo` → Armello, `kindom` → Kingdom …,
     `thronfall` → Thronefall),
   - two swapped (`trubo`-style), one wrong letter, one extra,
   - two words with a typo (`bindng isaac` → The Binding of Isaac),
   - initials (`boi` → The Binding of Isaac, `hl2` → Half-Life 2),
   - a later word (`isaac`),
   - an accent-free query for an accented title (`pokemon` → Pokémon) if the
     library has one.
   PASS: the intended game is first each time, and any title that is an
   exact or prefix match for a query is above every fuzzy hit. Screenshot
   two of them.
2. **Keystroke latency.** With the biggest library you have, type a
   9-letter query with bare letters at ~10 keys/s. `search-state` must
   follow every key; time from the last key to the final `results=` ≤ 250ms
   (120ms debounce + filtering). Report max WM_NULL latency during typing;
   no probe ≥ 100ms attributable to filtering.
3. **Recent list.** Fresh `search_history.json` (delete it): Search opens
   with `recent=0 mode=results` (the M70 list). Launch a game from a
   misspelt query (`{ENTER}`), reopen Search: `mode=recent
   focused=<that query> recent=1`, the "Recent searches" list is on screen
   (screenshot). Open a folder from a second query and a detail page (`-`)
   from a third: `recent=3`, newest first. Only launch / folder / detail
   record; a query you clear by hand does not.
4. **Navigate and re-run.** In `mode=recent`: `{DOWN}` / `{UP}` move
   `focused=` through the rows and stop at the ends; `{ENTER}` re-runs the
   row (`query=<it> … mode=results`), **0 new `launch_dispatch`** for that
   Enter; a second `{ENTER}` ≥ 0.5s later launches the first result exactly
   once. Also `search-recent-next` / `-previous` / `-run`.
5. **Remove / clear.** `search-recent-remove` drops the focused row;
   `search_history.json` no longer has it (wait ≤ 2s). Physical X (keyboard
   hidden) does the same; the row's × with mouse/touch once. Settings →
   "Clear recent searches (n)" (under Recents / Show Jump back in; only
   shown while there are some) empties the list; the button is gone after.
6. **Cap and persistence.** Record 10 distinct queries: `recent=8`, the two
   oldest gone. Kill and relaunch HomeDeck: the same 8 in the same order.
   A repeated query (different case / spacing) moves to the top instead of
   duplicating.
7. **Accent row.** Open Search from the controller (`search-open`):
   the keyboard shows a sixth row `É È Ê Ë À Á Â Ä Ö Ü Ñ Ç` below
   Space / ⌫ / Clear / Done. `{DOWN}` from the bottom letter row reaches the
   action row in one step as before; one more `{DOWN}` reaches the accent row; `{ENTER}` on
   `É` types `é` (`key=é`, `query=…é`). `{UP}` goes back to the action row.
   Screenshot the keyboard. The collection name sheet (M73) shows the same
   row, shrunk to fit, with no overflow stripes.
8. **Physical Unicode typing** (fixed after FAIL @ b44c6d7). Either run
   `tool/windows_search_smoke.ps1 -Layouts` (it loads Spanish / French /
   Polish programmer for the run, restores HomeDeck's layout and unloads
   only what it loaded), or by hand with a second layout installed for the
   run only:
   - Spanish: `ñ` (key right of L), `´` then `a` → `á`, `¨` (Shift + ´)
     then `u` → `ü`.
   - French AZERTY: `é` (2 key), `è` (7), `ç` (9), `à` (0); Shift + 2 →
     `2` (that is the AZERTY digit, correct); `^` then `e` → `ê`; `^` then
     Backspace types nothing and deletes nothing.
   - AltGr: Polish programmer AltGr + a → `ą` (or any layout with AltGr
     letters).
   - Caps Lock + é types `É` shown as `é` in the query (Search ignores
     case).
   - Symbols (`;`, `!`, `$`) type nothing; `-` still opens details; no
     scan, Add dialog or panel opens. Ctrl / Alt shortcuts do not type.
   Skip the manual part (and say so) if adding a layout is not allowed.

## M70 behaviour (must be unchanged)

- B / `{ESC}` hides the keyboard first, then closes Search, back on the
  same tile (`library-folder-page` / tile focus as before).
- `-` on a result opens the M68 detail page; `{ESC}` returns to Search;
  Play there launches once.
- A / `{ENTER}` on a result launches exactly once; a late second
  `{ENTER}` does not launch the tile focus went back to.
- Run `tool/windows_search_smoke.ps1` on the Ally once with the controller
  connected: SEARCH_SMOKE PASS, 0 hung probes. The log says "controller
  connected: bare y opens the on-screen keyboard; {ESC} hides it" and the
  `*_keyboard_hidden` checks pass (Ally FAIL @ b44c6d7 typed `q` there).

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
   `search-recent-*` peers and no `search_history.json` write
   (`search_history_saved`) before the populate finishes.

Record Invoke entry / return and the first busy observation on one clock
with a concurrent observer; do not weaken or substitute these gates.

### M72 launch off the UI thread

Per `docs/proof/m72-ally-checklist.md` gates 1 (tile Enter), 2 (Enter
twice: one dispatch) and 4 (Recents drawer), each with 0 probe timeouts.
Add one launch from Search after a recent re-run: one dispatch, 0 probe
timeouts.

### M79 edit mode blocks Search

Enter Home edit mode (pencil or `home-edit-button`). Bare `y`, Invoke
`search-open` and the dock search button open neither Search nor Media;
`search-state` and every `search-recent-*` peer stay absent; trace has
`home_edit search_blocked`. Leave edit mode: `y` opens Search (on the
recent list if there is history).

### Settings-over-Library key leak

From a focused Library folder tile, Invoke `settings-open` and SendKeys
`{ENTER}` at once: Settings stays open and nothing launches. Then
`{DOWN}{ENTER}`: still in Settings, nothing launches. Five rounds each with
Recents empty and seeded (as `tool/windows_settings_focus_smoke.ps1`), and
once more with search history seeded (the "Clear recent searches" button
shown): the first D-pad stop is unchanged (Clear Recents when enabled).

## What to watch

- Fuzzy noise: report any query where an unrelated title shows above the
  intended one, or more than ~10 fuzzy hits for a 4–5 letter query.
- Enter on a recent row arrives twice on some paths (hook + Flutter); it
  must re-run the query only, never also launch the first result.
- The accent row makes the keyboard taller; on 1280×800 the result list
  must still show at least 3 rows with the keyboard up (screenshot).
- `search_history.json` must not be written during a scan or while the
  library is empty (same gate as `recents.json`).

## Report

For each gate: PASS / FAIL, the `search-state` Names read (before / after
each action, with timings), `search_history.json` before / after, new
`launch_*` / `search_*` trace lines, game process lists, probe stats and
screenshots. Add the M60 gate lines for both runs, the regression results
and the harness JSON / log paths.

Do not merge.

# M82-core Ally X checklist: per-game Game settings

Tip under test: the M82-core PR head. Record the full SHA and the EXE
SHA256 in the report. New: a "Game settings" panel from the game detail
page (action after Manage Media) and the Start / `+` tile menu. Rename,
hide (Settings → Show hidden games), Library folder, launch options
(arguments, working folder, start maximized; Steam launch options;
read-only for other stores), reset. Settings live in `library.json`
`gameOverrides` and `showHiddenGames`. See `docs/DECISIONS.md`
("M82-core").

Everything below is automatable: UIA Invoke / Toggle / Find, SendKeys
through the runner's bare-key hook (Enter, arrows, Esc, Backspace, `-`,
`=`), SendInput `KEYEVENTF_UNICODE` for paths, screenshots and WM_NULL
probes. Physical controller presses are optional extras; widget tests
cover them. Keep focus off Windows admin tools: never let a harness step
foreground Task Manager, Registry Editor, Services or an elevated console.

## Bypass

Every harness that starts from a deleted AppData, including the M60
empty-rescan harness, launches with `--skip-first-run` or
`HOMEDECK_SKIP_FIRST_RUN=1` (unchanged by M82).

## Peers (x slots 160-169)

| AutomationId | Kind | x | Shown |
| --- | --- | --- | --- |
| `game-settings-state` | Text | 160 | panel open. Name `game=<id> ui=<open\|keyboard> row=<name\|hidden\|folder\|args\|cwd\|maximized\|reset\|back> hidden=<0\|1> max=<0\|1> folder=<store:x\|console:x> kind=<local\|shortcut\|rom\|steam\|store> field=<none\|name\|args\|cwd> text="<keyboard>" cwd="<..>" name="<..>" args="<..>"` (`\` and `"` escaped) |
| `game-settings-open` | Button | 161 | a game tile focused with nothing open, or a detail page open (panel closed) |
| `game-settings-rename` | Button | 162 | panel: name keyboard |
| `game-settings-hide` | Button | 163 | panel: toggle hidden |
| `game-settings-folder` | Button | 164 | panel: next folder |
| `game-settings-args` | Button | 165 | panel: arguments keyboard (store games: shows "Set in …") |
| `game-settings-cwd` | Button | 166 | panel: working folder keyboard (local / shortcut / ROM only) |
| `game-settings-reset` | Button | 167 | panel: reset all of this game's settings |
| `game-settings-done` | Button | 168 | panel: keyboard Done (save), else close the panel |
| `settings-show-hidden` | Toggle | 169 | Settings open |

Keys on the panel: `{UP}`/`{DOWN}` rows, `{LEFT}`/`{RIGHT}` change the
folder / hide / maximized / working folder (Default ↔ the game's own
folder), `{ENTER}` runs a row (one consumed confirm), `{ESC}` closes the
keyboard (nothing saved), then the panel. While the keyboard is open the
hook types letters, digits, printable symbols, space and Backspace into
it; `{ENTER}` presses the on-screen key under the cursor (Done when
untouched).

**Responsiveness probe** (as M63): `SendMessageTimeout(hwnd, WM_NULL, 0, 0,
SMTO_ABORTIFHUNG, 1000, &r)` every 250ms for the whole run. Report probes,
hung, max latency and the slow (≥100ms) list. **hung must be 0.**

## Profile safety

Stop HomeDeck, rename `%APPDATA%\Horton Press\HomeDeck` to
`HomeDeck.m82-backup`, and in a `finally` stop HomeDeck, delete the test
profile and rename the backup back. Leave autostart off.

Fixture: a folder `%TEMP%\m82\bin` with `ArgvFixture.exe` (a C# exe that
appends `args=<a|b> cwd=<folder>` to `%TEMP%\m82\argv.txt`; see
`tool/windows_game_settings_smoke.ps1`), a Start Menu shortcut "M82 Argv"
to it, and a working folder `%TEMP%\m82\cwd`.

## PASS gates (real library, real Steam)

1. **Open both ways.** Focus a Steam game in a Library folder: Invoke
   `game-settings-open` → `ui=open row=name … kind=steam`. `{ESC}` closes
   it, focus is on the same tile. Bare `-` opens the detail page;
   `{RIGHT}` x4 then `{ENTER}` opens the panel (the detail peers hide while
   it is up); `{ESC}` returns to the page with Play still working. Start /
   `=` → `{DOWN}` to "Game settings" → `{ENTER}` opens it once. Screenshot
   each.
2. **Rename.** `game-settings-rename`, `{BACKSPACE}` a few letters, type a
   new name, `{ENTER}` (Done). The tile, the detail page title, Search
   (`y` + part of the new name), Recents, Jump back in and a collection
   holding the game all show the new name without a restart. Kill and
   relaunch: still renamed. Rename again with Clear + Done: the store name
   is back and `gameOverrides.<id>.name` is gone.
3. **Hide / show hidden / unhide.** `game-settings-hide` on a game pinned
   to Home: it leaves its Library folder (focus moves to the game that took
   its cell), Search, Recents, Jump back in, collections, and its Home slot
   is empty. Settings shows "Show hidden games"; toggle
   `settings-show-hidden`: the game is back in Library and Search (not on
   Home). Unhide from its panel, toggle the setting off: the game is back
   everywhere, on Home in the same slot.
4. **Folder.** On a Start Menu app (Native / "PC" in By app),
   `game-settings-folder` until `folder=store:steam`; By app (`X` at the
   Library root) shows it in Steam. On a ROM, `{RIGHT}` on Library folder
   moves it to another console (By console). Relaunch keeps both.
5. **Local launch options.** On "M82 Argv": arguments `-alpha --beta=2`,
   working folder `%TEMP%\m82\cwd` (typed through the hook; record the
   `text=` before Done), Start maximized on. `{ENTER}` on the tile once:
   `argv.txt` gets exactly one line `args=-alpha|--beta=2 cwd=…\m82\cwd`;
   the trace has one `launch_dispatch path=exe thread=worker … cwd=… max=1`;
   0 probe timeouts. Repeat via the detail page Play.
6. **Bad working folder.** Set the working folder to a missing path,
   `{ENTER}`: the launch error toast shows (`launch_failure` traced), no
   fixture line, no hung probe, `{ESC}` dismisses it, Enter again shows it
   again (no stuck in-flight launch).
7. **Steam launch options.** On a small Steam game, Steam launch options
   `-novid`: `{ENTER}` dispatches `steam://run/<id>//-novid/` once (trace
   `launch_dispatch path=uri`). Record whether Steam shows its "launch
   with arguments" confirmation and what the game received (in-game
   console / log if visible). Clear the text: the next launch is the plain
   `steam://rungameid/<id>`.
8. **Store read-only.** On an Epic / Xbox game the arguments row reads
   "Set in Epic" (or the store) and does nothing on Enter; no working
   folder / maximized rows.
9. **Rescan keeps everything.** Rescan all (Start / `=` → Rescan all), then
   `s` and `p`: `gameOverrides` in `library.json` is byte-for-byte the same,
   no duplicate tiles, every renamed / hidden / moved game unchanged.
10. **Reset.** `game-settings-reset` on the M82 Argv game: `args="" cwd=""
    max=0 name="<store name>"`, the next Enter launches with no arguments
    from the shortcut's own folder.

## Re-smoke after the 369d55d fixes

- **G10 again.** On the "M82 Argv" Start Menu game (shortcut "Start in"
  `%TEMP%\m82\cwd`): Reset, `{ENTER}`: `argv.txt` gets `cwd=…\m82\cwd`
  (the shortcut's folder), never HomeDeck's folder. Delete the "Start in"
  folder and launch again: it starts in the `.exe`'s folder (no error
  toast). A Game settings working folder that is missing still shows the
  toast. Also check a hand-picked `.exe` (Add) starts in its own folder.
  Note: games scanned before this build have no `startIn`; rescan (remove
  and re-add, or a fresh profile) to pick it up.
- **Typing scope.** Name field: type `Half-Life: Alyx` with the physical
  keys (and `=`, `\`): all characters land. Panel open, no field: bare
  `=`, `-`, `s`, `p`, `a`, Delete do nothing behind it (trace
  `game_settings_key_blocked vk=…`), Start does not open the tile menu.
  Open the panel and press `{ENTER}` after 200ms, 350ms and 600ms (three
  runs): each acts once.
- **Hidden pinned game.** Hide a game pinned mid-page: the later tiles move
  back one slot (no blank). Show hidden games on: it is back in its slot,
  dimmed with the hidden badge, and in Library / Search / Recents / Jump
  back in. Off: gone again, page closed up. Hide two pinned games, unhide
  them in the other order: both back where they were. In edit mode with
  Show hidden games on, carry a tile over the hidden one (report).
- **Steam hint.** A Steam game's panel shows "Steam asks to confirm launch
  options; use the touchscreen or mouse".

## Regression gates (must still pass, all with the bypass)

### M60 four gates (empty-rescan populate), run twice

Run the M60 empty-rescan harness unchanged (preserve-sawBusy, fresh empty
profile, `--skip-first-run`), twice:

1. `INVOKED_VIA=library-empty-rescan` (AutomationId Invoke).
2. `library_rescan_busy_chrome`: `sawBusy=True` during Invoke.
3. Populate within 90s of Invoke without the Epic fallback
   (`path=rescan`).
4. No `library-rescanning` / `HomeDeckLibraryRescanningUiaPeer` at cold
   Empty, at empty rest, or in the post-smoke dump. Also no
   `game-settings-*` / `settings-show-hidden` peer on the empty library.

Do not weaken or substitute these gates.

### M72 Steam launch off the UI thread

Per `docs/proof/m72-ally-checklist.md` gates 1 (tile Enter), 2 (Enter
twice: one dispatch), 3 (detail Play) and 4 (Recents drawer) on a Steam
game with **no** Game settings: `steam://rungameid/<id>` exactly as before,
0 probe timeouts. Then gate 1 again on a game with Steam launch options.

### M68 detail page

Per `docs/proof/m68-ally-checklist.md`: open with `-` and
`game-detail-open`, pin toggle, B back to the same tile and page, Play.
The action row now reads Play, Pin, Add to collection, Manage Media, Game
settings, Remove, Back: Remove is five `{RIGHT}` from Play.

### M73 collections

Per `docs/proof/m73-ally-checklist.md` gates for add from the tile menu
and the detail page, and launch from a collection. A renamed game shows
its new name inside the collection; a hidden game is not in it until
unhidden.

### M79 Home edit mode

Per `docs/proof/m79-ally-checklist.md` gates 1–3, 6 and 10: the pencil,
pick / drop, remove, nothing launches. With a hidden pinned game, its slot
reads empty in edit mode and dropping onto it does not lose the pin
(report what happens).

### M80 Search

Per `docs/proof/m80-ally-checklist.md` gates 1 and 8: typo ranking finds a
renamed game by its new name (not the old one), physical Unicode typing
still works in Search after typing in the Game settings keyboard.

## What to watch

- **Hook typing scope.** Symbols (`-`, `=`, `\`, `:`) type into the panel
  keyboard only while it is open. With it closed, bare `-` / `=` must still
  open the detail page / tile menu, and bare `a` / `s` / `p` keep their
  actions. Report any key that leaks either way.
- **Enter once.** One `{ENTER}` on a row or key acts once (folder steps
  once, a key types once).
- **Steam confirmation dialog.** Steam may pop "allow launch with
  arguments" on `steam://run/…//args/`. Report whether it takes the
  foreground from HomeDeck and whether the controller can answer it.
- **Shortcut working folder.** The Start Menu scan already resolves a
  shortcut to its `.exe` (a local game). A game kept as a `.lnk` (script /
  odd targets, or picked by hand) with a working folder launches the
  shortcut's resolved target. Report any whose shortcut cannot be resolved
  (UWP / URL shortcuts): the working folder then has no effect.
- **Folder heal.** After hide / folder move from inside a folder, focus
  lands on a visible tile; an emptied folder closes to the Library root.

## Report

For each gate: PASS / FAIL, the `game-settings-state` Names read (before /
after each action, with timings), `library.json` `gameOverrides` /
`showHiddenGames` before / after, `argv.txt`, the trace `launch_*` lines,
probe stats and screenshots. Add the M60 gate lines for both runs, the
regression results and the harness JSON / log paths.

Do not merge.

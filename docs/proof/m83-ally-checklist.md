# M83-core Ally X checklist: local Notifications

Tip under test: the M83-core PR head. Record the full SHA and the EXE
SHA256 in the report. New: the bell (top bar, and bare `T`) lists events
HomeDeck saw — "N new games added" after a scan, "Game removed", launch
failures with the game, scan and setup errors — newest first with time and
an icon or the game's cover. Unread badge on the bell; opening reads all;
D-pad / A / X / Clear all / B; the last 50 persist in
`%APPDATA%\Horton Press\HomeDeck\notifications.json`. Nothing ever opens by
itself. See `docs/DECISIONS.md` ("M83-core").

Everything below is automatable: UIA Invoke / Find, SendKeys through the
runner's bare-key hook (Enter, arrows, Esc, `t`, `p`, `s`, Delete),
screenshots and WM_NULL probes. Physical controller presses are optional
extras (deferred by the owner); widget tests cover them. Keep focus off
Windows admin tools: never let a harness step foreground Task Manager,
Registry Editor, Services or an elevated console.

## Bypass

Every harness that starts from a deleted AppData, including the M60
empty-rescan harness, launches with `--skip-first-run` or
`HOMEDECK_SKIP_FIRST_RUN=1` (unchanged by M83).

## Peers (x slots 170-175)

| AutomationId | Kind | x | Shown |
| --- | --- | --- | --- |
| `notifications-state` | Text | 170 | the library has games and `notifications.json` has been read. Name `open=<0\|1> unread=<n> count=<n> focus=<id\|clear\|none> kind=<games-added\|game-removed\|launch-failed\|scan-error\|setup-error\|achievement\|none> first=<same>` |
| `notifications-open` | Button | 171 | panel closed, no other overlay |
| `notifications-activate` | Button | 172 | panel open: A on the focused row (Clear all when that is focused) |
| `notifications-dismiss` | Button | 173 | panel open and a row (not Clear all) focused |
| `notifications-clear` | Button | 174 | panel open: Clear all |
| `notifications-close` | Button | 175 | panel open: close |

Keys on the panel: `{UP}` / `{DOWN}` rows then Clear all, `{ENTER}` = A
(one consumed confirm), `{ESC}` = B. Bare `x` reaches Flutter only when the
hook passes it; use `notifications-dismiss` for X in the harness.

**Responsiveness probe** (as M63): `SendMessageTimeout(hwnd, WM_NULL, 0, 0,
SMTO_ABORTIFHUNG, 1000, &r)` every 250ms for the whole run. Report probes,
hung, max latency and the slow (≥100ms) list. **hung must be 0.**

## Profile safety

Stop HomeDeck, rename `%APPDATA%\Horton Press\HomeDeck` to
`HomeDeck.m83-backup`, and in a `finally` stop HomeDeck, delete the test
profile and rename the backup back. Leave autostart off.

Fixture (as `tool/windows_notifications_smoke.ps1`): `%TEMP%\m83\bin` with
a tiny exe copied as `NotifGameAlpha.exe` … `NotifGameBroken.exe` (each
appends a line to `launches.txt`) and Start Menu shortcuts "Notif Alpha",
"Notif Bravo" (later "Notif Charlie", "Notif Broken").

## PASS gates (real library, real Steam)

1. **Quiet on empty.** Fresh profile, empty library: no
   `notifications-state` / `notifications-open` peer, no badge (screenshot
   the top bar). Then the M60 empty rescan: once populated,
   `notifications-state` reads `open=0 unread=1 count=1 …
   first=games-added`; the bell shows a red `1` (screenshot).
2. **Opening reads all, A goes to the games.** Invoke
   `notifications-open` (and once with bare `t`): `open=1 unread=0
   kind=games-added`, the badge is gone, the row reads "N new games added"
   with the first names, "Just now" and the cover (or the + icon).
   `{ENTER}`: the panel closes, Library opens on the folder holding the new
   games with one of them focused (`game-art-state`), no fixture launch,
   no `launch_dispatch` in the trace. Report the folder and the game.
3. **Real Steam scan.** With a Steam game installed since the last scan
   (or the fixture shortcuts), bare `s` (or `p`): one new entry per scan
   run, never one per store, never one for a scan that added nothing.
   Rescan all from the tile menu: one entry for the whole run.
4. **Launch failure.** Delete a fixture exe (or point a game's Game
   settings working folder at a missing folder), focus it, `{ENTER}`: the
   error toast as before (`launch_failure` traced), and
   `first=launch-failed unread=1`. The panel did not open by itself;
   `{ESC}` closes the toast. Press Enter again within a minute: still one
   entry for that game (it moves to the top). Open the panel, `{ENTER}` on
   it: the game's detail page opens. Screenshot the row.
5. **Removed.** Remove a game (Delete → confirm): "Game removed" with its
   name; A on it opens the Library root.
6. **Scan error.** If a store errors on this machine (locked GOG index,
   unreadable Steam folder), the entry reads "<Store> scan failed" with
   the error; A opens Settings. Otherwise report "not reproducible" (the
   widget tests cover it).
7. **D-pad / X / Clear all.** With at least three entries: `{DOWN}` moves
   `focus=` through the ids and then `focus=clear`, stopping at both ends.
   `notifications-dismiss` (X) removes only the focused row; `{ENTER}` on
   Clear all (or `notifications-clear`) empties the panel ("No
   notifications"). `{ESC}` closes; focus is back where it was.
8. **Persistence.** Kill and relaunch: the same entries, read
   (`unread=0`), in the same order; `notifications.json` holds at most 50.
   After Clear all, a relaunch shows `count=0`.
9. **Never during a game.** Launch a Steam game. While it is in front,
   trigger events from a second harness thread where possible (a fixture
   rescan via `HOMEDECK_POWER_TEST` resume after 10 min, or a removal
   through UIA): HomeDeck must not come to the front, the game keeps
   focus, no panel. Back in HomeDeck the badge shows them. Record
   `GetForegroundWindow` before / after.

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
   `notifications-*` peer at cold Empty or at empty rest.

Do not weaken or substitute these gates. Report the time from Invoke to
populate next to the M82 numbers (the scan batch adds a list append per
chunk and one post at the end; no IO).

### M72 Steam launch off the UI thread

Per `docs/proof/m72-ally-checklist.md` gates 1 (tile Enter), 2 (Enter
twice: one dispatch), 3 (detail Play) and 4 (Recents drawer) on a Steam
game: `steam://rungameid/<id>` exactly as before, 0 probe timeouts, and no
notification for a successful launch.

### M79 Home edit mode

Per `docs/proof/m79-ally-checklist.md` gates 1–3, 6 and 10: Up to the
pencil, Right to the bell (`notifications-chrome-focus` ring; the badge
sits on the bell), A on the bell opens the panel, B returns to the bell;
pick / drop, remove, nothing launches.

### M80 Search

Per `docs/proof/m80-ally-checklist.md` gates 1 and 8: typo ranking and
physical Unicode typing still work; bare `t` while Search is open types
"t", it does not open Notifications.

### M82 Game settings

Per `docs/proof/m82-ally-checklist.md` gates 1, 5 and 6: open both ways;
local launch options launch once; a bad working folder shows the toast and
now also a `launch-failed` notification (one per minute per game).

## What to watch

- **Enter once.** One `{ENTER}` on a row acts once: the folder opens and
  the game under focus does not launch (the runner's `launchFocused` and
  Flutter's own Enter are one press).
- **Focus after A.** After A on "N new games added" the focused game is
  the one `game-art-state` names and Enter launches exactly it.
- **Badge legibility** at 1080p / 120% scaling on the Ally screen, and
  over a bright hero.
- **Rescan all** produces one entry, not one per store; the background
  rescan after resume (M74) too.
- **Nothing pops.** Over a long session (scans, failures, removals) the
  panel never opens and focus never jumps on its own.

## Report

For each gate: PASS / FAIL, the `notifications-state` Names read (before /
after each action, with timings), `notifications.json` before / after,
trace `notification_*` / `launch_*` lines, probe stats and screenshots.
Add the M60 gate lines for both runs, the regression results and the
harness JSON / log paths.

Do not merge.

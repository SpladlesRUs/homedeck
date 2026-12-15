# M85 Ally X checklist: achievement-unlocked notifications

Tip under test: the M85 PR head. Record the full SHA and the EXE SHA256 in
the report. New: when an achievements refresh after a return from a game
(`why=resume`) or a rescan (`why=rescan`) finds Steam achievements unlocked
since the last snapshot, the bell gets one entry per game, "<Game>: N new
achievements" with "Newest: <name>". A on it opens that game's Trophies
(achievements) section. The first sight of a game seeds silently. The same
unlocks never post twice, across restarts too. See `docs/DECISIONS.md`
("M85").

Coordinator runs this on the frozen PR tip. Do not merge first.

## Rules (as M78 / M83)

- Profile safety: stop HomeDeck, rename `%APPDATA%\Horton Press\HomeDeck`
  to `HomeDeck.m85-backup`, and in a `finally` stop HomeDeck, delete the
  test profile and rename the backup back. Leave autostart off and check
  that the Run key is unchanged.
- Bypass: every fresh-profile launch uses `--skip-first-run` or
  `HOMEDECK_SKIP_FIRST_RUN=1`.
- Steam files: never copy the Ally's Steam stats files off the device or
  into the repo. HomeDeck only reads them. Before and after the run, hash
  `<Steam>\appcache\stats\*_290340.bin` and `*_368230.bin`; HomeDeck must
  not have changed them (Steam itself may rewrite them while a game runs).
- Keep focus off Windows admin tools. Never sleep the Ally or turn its
  display off.
- Responsiveness probe, the whole run: `SendMessageTimeout(hwnd, WM_NULL,
  0, 0, SMTO_ABORTIFHUNG, 1000, &r)` every 250 ms. Report probes, hung, max
  latency and the slow (≥100 ms) list. **hung must be 0.**

## Fixture unlock (no real Steam unlock needed)

Set `HOMEDECK_ACHIEVEMENTS_UNLOCKS=%TEMP%\m85\unlocks.json` in HomeDeck's
environment for every launch below. Create the folder with no file in it:
a missing file changes nothing. To "unlock" an achievement, write the file
while the game is running (or before a rescan):

```json
{"368230": {"unlock": 1}}
```

This marks Kingdom: Classic's first locked achievement (schema order) as
unlocked, on top of what Steam reports. The harness never needs the api
names. To unlock one more later, raise it to `{"unlock": 2}`. A list of api
names works too. Delete the file at the end.

## Peer (x slot 180; 181-184 spare)

| AutomationId | Kind | x | Shown |
| --- | --- | --- | --- |
| `achievement-notify-state` | Text | 180 | after the first achievements read of the session, while the library has games. Name `snapshot=<games> seeded=<n> posted=<n> last=<appid>:<n>\|none why=<tab\|rescan\|resume\|game_exit\|session_end> save=<ok\|failed>` (seeded / posted count this session) |

New trace lines: `achievement_notify_seed app=<id>`,
`achievement_notify app=<id> new=<n>`, `achievement_notify_absorbed`
(tab read, nothing posted), `achievement_notify_save_failed`.

## PASS gates

1. **Fresh profile seeds silently.** Fresh profile with the overlay
   variable set and no overlay file. Rescan all (or bare `s`) imports the
   real library. Before any achievements read, `achievement-notify-state`
   is absent. Launch Kingdom: Classic (368230) from its tile, play
   ~30 s, exit. On the return the trace shows `achievements_return`, then
   `achievements_refresh why=resume`, then one `achievement_notify_seed
   app=<id>` per Steam game with achievement data. The peer reads
   `seeded=<that count> posted=0 why=resume`. `notifications-state` has
   no `achievement` entry (`first=games-added`).
   `%APPDATA%\Horton Press\HomeDeck\achievement_snapshot.json` exists
   (report its size only).
2. **A fixture unlock posts once after a launch return.** Launch
   Kingdom: Classic again. While the game is in front, write
   `{"368230": {"unlock": 1}}`. Exit the game. On the return, the trace
   shows exactly one `achievement_notify app=368230 new=1`. The peer reads
   `posted=1 last=368230:1 why=resume`. `notifications-state` reads
   `open=0 unread=1 ... first=achievement`. The panel did not open and
   HomeDeck took no focus while the game was in front (record
   `GetForegroundWindow` before and after the write). Screenshot the
   badge.
3. **No repost in session.** Launch and exit Kingdom: Classic again
   without touching the file. The return refreshes (`why=resume`), there
   is no new `achievement_notify` line, and the peer still has
   `posted=1`. Bare `s` (rescan refresh, `why=rescan`): same result.
4. **The Trophies section opens.** Invoke `notifications-open` (or bare
   `t`): `kind=achievement`. The row reads "Kingdom: Classic: 1 new
   achievement" and "Newest: <name>", with the game's cover; screenshot
   it. `{ENTER}`: the panel closes and `game-achievements-state` reads
   `game=368230 unlocked=<u+1> total=<t> state=ready section=open`. The
   newly unlocked achievement is the first row, with the overlay time.
   There is no `launch_dispatch`. The first B closes the section onto
   the game's page (`section=closed`, Achievements action selected,
   `game-detail-state` still present). The second B closes the page and
   returns to where the bell was opened, with the same tile focused. Run
   it once from Home and once from inside a Library folder (the folder
   stays open, its tile focused). Gate 4 FAILed @ 55321d9 when one B
   skipped the page.
5. **A restart does not repost.** Wait for `notifications_saved` in the
   trace, kill HomeDeck and relaunch it with the same variable and file.
   Launch and exit Kingdom: Classic once and run bare `s`: no
   `achievement_notify` line, peer `seeded=0 posted=0`, and the
   `notifications-state` count is the same as before the kill.
6. **Rescan posts.** Raise the file to `{"368230": {"unlock": 2}}` and run
   bare `s`. One new entry ("1 new achievement") with
   `achievements_refresh why=rescan` and
   `achievement_notify app=368230 new=1`, posted after the scan ended,
   never during it.
7. **Hidden achievement (if Kingdom: Classic or Armello has a locked
   hidden one).** Point the file at that api name only if it is already
   known from HomeDeck's own UI (the detail section lists hidden ones as
   "Hidden achievement"). Otherwise use `{"unlock": n}` with n reaching
   it. After the post, the row and the section show the real name. Report
   "not applicable" if the library has no locked hidden achievement. The
   widget and unit tests cover it.
8. **Rescan all burst.** Fresh profile again, then Rescan all with the
   whole library (the 57-game case). Then open Trophies (`c`): every game
   seeds (`achievement_notify_seed` × games with data), nothing posts, and
   the probe has 0 hung. Then walk Home and Library quickly for 60 s with
   the D-pad / arrows: no crash, no `amdxx64.dll` Application Error in
   the event log. M85 adds no image work at scan_end, and notifications
   never decode achievement icons.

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
   `notifications-*` and no `achievement-notify-state` peer at cold Empty
   or at empty rest.

Do not weaken or substitute these gates. Record Invoke entry and return
and the first busy observation on the same clock using a concurrent
observer. Report the time from Invoke to populate next to the M83 numbers.
M85 adds nothing to the scan path.

### M78 gates 15 and 16 (return refresh)

Per `docs/proof/m78-ally-checklist.md`:

- 15: Kingdom rapid double Enter, two Recents launches, Armello tile,
  Jump back in and detail Play. Each launch gets one
  `achievements_await_return`, then `achievements_game_front` once the game
  is in front, then exactly one `achievements_return src=foreground` (or
  `game_exit`) and `achievements_refresh why=resume`, about 3 s after
  HomeDeck is back in front. Never before the game window took over,
  never during a scan.
- 16: `achievements_game_front exe=<game exe>` names the game's exe
  (never steam.exe / steamwebhelper.exe).
- Run 15 once *without* opening the Trophies tab first. M85 changes this:
  the return now refreshes (no `skipped=not_loaded`).

### M83 notifications

Per `docs/proof/m83-ally-checklist.md`, gates 1 (quiet on empty, then
games-added after the M60 rescan), 2 (opening reads all, A opens the
folder), 7 (D-pad / X / Clear all), 8 (persistence across a relaunch) and
9 (never during a game).

### Settings over Library

Run `tool/windows_settings_transition_stress.ps1` unchanged (Settings
opened from a focused Library folder game and from Home, open / close
×20 each). Settings opens and closes every time, and
`settings-clear-recents` is findable whenever Settings is open. The
folder and the focused game survive each close. The FindAll timings stay
within the script's gates, with 0 UIA COM errors and 0 hung probes.

## Report

For each gate: PASS / FAIL, the `achievement-notify-state` and
`notifications-state` Names before and after each step (with timings),
trace `achievement_notify*` / `achievements_*` / `notification_*` lines,
`achievement_snapshot.json` size before and after (not its contents), the
Steam stats hashes, probe stats, screenshots and log paths. Add the M60
gate lines for both runs and the regression results.

Do not merge.

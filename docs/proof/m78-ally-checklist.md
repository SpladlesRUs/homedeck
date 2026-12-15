# M78 Ally checklist — Steam achievements (offline)

Coordinator runs this on the frozen PR tip; do not merge first. Back up and
restore the real profile in a finally block. Keep focus on HomeDeck and test
games; keep it off Windows admin tools. Never sleep the Ally or turn its
display off; power tests use only HOMEDECK_POWER_TEST. Leave autostart off
and verify the Run key is unchanged. Never copy the Ally's Steam stats files
off the device or into the repo; record only UIA Names, counts and
screenshots. HomeDeck only reads Steam's files: before and after the run,
hash `<Steam>\appcache\stats\*_290340.bin` and `*_368230.bin` and confirm
they are unchanged by HomeDeck (Steam itself may rewrite them while a game
runs).

## Achievements gates

1. Real library: Rescan all (or bare `s`) so Armello (290340) and Kingdom:
   Classic (368230) are in the Library. Bare `c` / the cup opens the
   Achievements tab. `achievements-state` reaches `state=ready` within 10 s
   with `games=<number of Steam games>`; Steam games are listed most
   recently played first. Screenshot. Compare the unlocked / total and the
   percentage for both games with the Steam client's achievements page;
   they must match.
2. Recent unlocks column: the newest unlock times match Steam's. Names,
   descriptions and icons are shown (a trophy glyph is acceptable only for
   icons Steam has not cached; note how many).
3. D-pad: Up / Down walk the games column (window follows the focus past
   six rows), Left goes to Recent unlocks, Right back. `focus=` and `col=`
   follow every press. A on Armello opens its detail page in the
   achievements section: `game-achievements-state` reads
   `game=290340 unlocked=<u> total=<t> state=ready section=open`. Unlocks are
   newest first with their unlock time; locked ones are greyed; locked
   hidden ones read "Hidden achievement" (no spoiler). D-pad scrolls the
   whole list. B returns to the tab on the same row. Zero `launch_dispatch`
   during the whole gate.
4. A Steam game with no achievements (or never run) reads
   "No achievement data" in the tab and `state=none` on its page. An Epic /
   GOG / ROM game: detail page unchanged (no Achievements fact or action,
   no `game-achievements-state`); not listed on the tab.
5. Refresh: launch Kingdom: Classic from Home, unlock or progress something
   if practical (else just play a minute), exit the game. When HomeDeck is
   back in front, the trace shows `achievements_refresh why=resume` (or
   `game_exit`) and the tab's last played order and counts update without a
   restart. Run Rescan all: `achievements_refresh why=rescan` once after the
   scan finishes, never during it.
6. Responsiveness: WM_NULL probe at 100 ms (2 s timeout) while opening the
   tab cold, walking every row and opening / closing three detail
   sections: 0 hung probes.
7. Detail page from a tile: View / `-` on Armello shows the Achievements
   fact (`<u> / <t> unlocked · <p>%`, bar, newest icons) and an
   Achievements action after Remove. A on it opens the section
   (`section=open`); B goes back to the page (`section=closed`); B again
   to the same tile.

## Re-smoke after the @ 8e4d26f fixes

8. Dates: Armello Kingslayer, Art of War and Hyena in the Pack now read
   `Jul 30, 2026 @ 7:48pm` (or exactly what the Steam client shows) in both
   the Recent unlocks column and the detail section; Kingdom: Classic still
   matches. Copy the trace lines `achievements_game app=290340 ...` and
   `app=368230 ...` into the report: `times_json` > 0 means the client's
   library cache was found; `time_diff` counts achievements whose stats
   file time differed by more than 2 minutes. If a date is still wrong,
   report those lines and whether
   `<Steam>\userdata\<account>\config\librarycache\290340.json` exists
   (existence and size only; do not copy it).
9. Percent: Kingdom: Classic 6 / 34 reads 18%; Armello 8 / 50 reads 16%.
10. Manage Media from a Steam game's page: `game-achievements-state`
    disappears while the panel and the browser are open and returns
    (`section=closed`) after B.
11. Trophies list at 1920x1080 with the Ally's Windows scaling: D-pad down
    to the last game and the last recent unlock; each focused row is fully
    visible (screenshot). Same for the last achievement in Armello's
    section.
12. Icons: `icons=` in the trace is expected to be 0 on the Ally (Steam
    keeps no achievement icons on disk there); the trophy glyph shows.

## Re-smoke after the @ 3c0766c fixes

13. Kingdom: Classic "Day XX" reads the same minute as the Steam client
    (seconds now round). Armello's three dates read Steam's local cache
    (Jul 27) and may differ from the Steam page after a re-sync: expected,
    documented, not a FAIL.
14. Launch a Steam game, return after under a minute: the trace shows
    `achievements_return src=...` and `achievements_refresh why=resume`
    on that first return. Repeat three times with short and long runs;
    every return refreshes.

15. Return refresh (@ fa3b896 FAIL): repeat Kingdom rapid double Enter,
    two Recents launches, Armello tile, Jump back in and detail Play. For
    each launch the trace has one `achievements_await_return`, then
    `achievements_game_front` once the game is in front, then exactly one
    `achievements_return src=foreground` (or `game_exit`) followed by
    `achievements_refresh why=resume`, about 3 s after HomeDeck is back in
    front, never before the game window took over, never during a scan.

16. Gate 15 again @ the Steam-neutral fix: on every launch
    `achievements_game_front exe=<game exe>` names the game's exe (never
    steam.exe / steamwebhelper.exe) and comes after the game window took
    the front; then exactly one `achievements_return` and
    `achievements_refresh why=resume`.

## Required regressions

- Run M60 empty-rescan twice with fresh empty profiles and preserve-sawBusy:
  `INVOKED_VIA=library-empty-rescan` by AutomationId; `sawBusy=True` during
  Invoke; population <=90 s with `path=rescan` and no Epic fallback; no
  `library-rescanning` / `HomeDeckLibraryRescanningUiaPeer` at cold Empty,
  empty rest or post-smoke dump. Do not weaken or substitute these gates.
  Record Invoke entry/return and first busy observation on the same clock
  using a concurrent observer. Post-return observations do not establish
  the required in-flight gate; preserve failed timing evidence honestly.
- M72: tile Enter, rapid double Enter and Recents launch each dispatch once
  per confirm, with 0 hung probes; scans remain responsive. Also: focus a
  Home tile, press `c`, then Enter on the Achievements tab — it opens the
  focused row's section and does not launch the Home tile.
- M68: View / `-` opens the correct game; B restores the same tile/page;
  Play, Pin and Remove still work without duplicate launches. On a
  non-Steam game, five Rights from Play select Remove (M82 added Game
  settings before it); on a Steam game, six Rights select Achievements.
- M77: Manage Media from the detail page: set a cover and reset it on a
  Steam game; `media-state` and `game-art-state` behave as in M77, and
  `game-achievements-state` is hidden while Manage Media is open and back
  after B.
- M75 / M76: Carousel and XMB Home still open details with `-`; Jump back in
  order, A launch and B return are unchanged.

## Report

Record frozen full SHA, PASS/FAIL per gate, UIA Names before/after each
step, Steam client vs HomeDeck counts for both games, WM_NULL probe
totals/timeouts, new trace lines (`achievements_*`, `enter_confirm
target=achievements`), screenshots and log paths. Include both M60 runs.
Do not merge.

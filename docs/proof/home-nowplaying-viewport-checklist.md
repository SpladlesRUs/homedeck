# Home Now playing small viewport device checklist

Status: pending device qualification. Mac widget tests use synthetic records,
the silent menu-music player and the fake platform adapter. They do not
qualify native Windows input, device rendering, UIA, real launches or
responsiveness.

This change is independent of Search (#104) and the Library pager work. It
fixes the Home "Now playing" tile, which overflows on its own at physical
960×600 with Windows display scaling at 150% (logical 640×400). Home edit
(pencil) behavior and the #100 Remove focus rule are unchanged.

## Cause

`HomeDeckMetrics.scale` floors at 0.72, so at logical 640×400 the tile's rows
keep sizes meant for a 576px-tall window. `TileFace` is square
(side = min(width, height)), so the tile is only about 220px, or about 102px
when a played game puts the Jump back in strip above the grid. The tile's
content Column had fixed rows (label, a title allowed three 28·scale lines,
subtitle, index) and 36·scale+16 controls. Without a game it overflowed the
bottom by 15–20px. With the strip it overflowed the bottom by up to 238px and
the controls row overflowed the right by up to 85px. 1280×800 at 100% and
150% fit on main, but they overflowed as soon as the window was resized to
960×600/150%.

## Change

`NowPlayingFit` measures each row against the tile's padded content box:

- Content already fits (1280×800 at 100% and 150%, with or without a played
  game): the original layout. Every rect matches main exactly (96 rects
  compared: both scales, short and long titles, with and without a game,
  focused and unfocused).
- Otherwise the header and controls always stay. Controls shrink only to the
  box. The title keeps the whole lines that fit (1–3) and gets an ellipsis
  only when the text overflows. Then the subtitle is kept if it fits, and
  then the index line.
- 960×600/150% without a game: two-line title budget, all rows, full-size
  controls.
- 960×600/150% with a played game (Jump back in shown) depends on the tab
  dock, which idle-hides `HomeScreen.dockIdleHideDelay` (2.5 s) after the
  last input and gives its height back to the grid:
  - Dock hidden (the steady state after a launch): a tile about 165 logical
    tall (about 179 at the 1.08 focus scale) with the label, one title line,
    subtitle, index and full-size controls (36·scale+16, about 42 logical).
  - Dock visible (right after the launch, and from about 0.3 s to 2.2 s after
    a dock reveal, once the 220 ms dock animation settles and before the next
    idle hide): a constrained tile about 102 logical tall with the label and
    one title line. The subtitle and index are dropped and the controls
    shrink to about 32 logical (30 layout, painted at the 1.08 focus scale).
- The label ellipsizes only when wider than the header row allows. The full
  track title stays in the tile's semantics label and in the top bar when
  Now playing is focused.

## Automated evidence

`test/ui/home_nowplaying_viewport_test.dart` covers physical 960×600 at 150%
and 1280×800 at 150% and 100%. Each size runs with the shortest and longest
playlist titles, without a game and with one intentional fake launch (Jump
back in shown). It reaches the tile only by controller Left. A separate 960×600/150% case
with one fake launch pumps past `HomeScreen.dockIdleHideDelay` and checks the
dock-hidden layout, then reveals the dock through the native
`dock-reveal-hit` peer callback and through the bottom strip and checks the
constrained layout at 0.3 s and 2.2 s, and the return to the dock-hidden
layout after the next idle hide. It checks:

- no framework exception (overflow stripe)
- the `homeLayoutPeerStatus` UIA peer reports `focus=now-playing`
- the tile's focus node and focused styling
- the painted (1.08-scaled) tile inside the view, and every shown part inside
  the painted tile
- ellipsis only on real overflow, and the full title in semantics
- the unchanged three-line budget and full-size controls where content fits
- focused resize through all three sizes, Right/Left return, and A toggling
  music
- launch count stays 0, or exactly the one intentional launch

A unit test sweeps `NowPlayingFit` across box sizes and scales. On main 11 of
the 12 widget cases fail; all 14 tests pass with the fix. The dock-hidden /
dock-reveal case was added later (15 tests in the file).

## Device gates

Record the tested commit, executable SHA256, device, client size, DPI and
input method for each result, with screenshots. Use an approved test profile.
Do not change the M60 harness, smoke gates or any existing pass thresholds.

Client sizes: 960×600 at 144 DPI (150%), 1280×800 at 144 DPI (150%),
1280×800 at 96 DPI (100%).

- [ ] At each client size, open Home with no game played this session.
      Confirm there is no overflow stripe anywhere on Home and the Now playing
      tile shows its label, title, subtitle, index and both controls.
- [ ] Let the playlist reach a long title (Next control) and a short one.
      Confirm the title ends in an ellipsis only when it does not fit, and the
      1280×800 tiles look as they do on main.
- [ ] Keyboard route: from the first pinned tile press Left. Confirm the
      focus ring is on Now playing and the whole tile, ring and controls are
      visible. Press Right, then Left, and confirm focus returns to it.
- [ ] UIA route: confirm the layout peer reports `focus=now-playing` and the
      tile's name is `Now playing <full title>` even when the visible title is
      shortened. Confirm the existing `detail_open_hidden_on_now_playing` and
      `art_peer_hidden_on_now_playing` smoke checks still pass.
- [ ] With Now playing focused, resize the client between the three sizes.
      Confirm focus stays on a fully visible tile and no stripe appears.
- [ ] Press A on Now playing. Confirm music pauses/resumes and nothing
      launches.
- [ ] With-game case: launch one synthetic game only under separately
      authorized launch qualification, return to HomeDeck so Jump back in
      shows, and repeat the size, keyboard, UIA and resize gates. At
      960×600/144 DPI, with the dock idle-hidden (steady state), confirm the
      tile shows the label, one title line, subtitle, index and full-size
      controls. Reveal the dock (bottom strip click or UIA Invoke on
      `dock-reveal-hit`) and, within about 2 s, confirm the tile shows the
      label, one title line and smaller controls (no subtitle or index).
      No stripe in either state, and focus stays on Now playing.
- [ ] Open Home edit (pencil) and confirm its behavior and the #100 Remove
      focus rule are unchanged.
- [ ] Zero unintended launches: the launch log shows no launch except the one
      authorized with-game launch.
      A single mouse click or touch tap on a game tile both selects and
      launches it (existing main behavior, kept), and controller A / Enter
      launches the focused tile, so do not click, tap or press A on a game
      tile outside the authorized launch. A click on Now playing toggles music
      and a click on the dock reveal strip shows the dock; neither launches.

All device gates above remain unrun until an authorized device pass.

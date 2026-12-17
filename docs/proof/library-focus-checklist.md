# Library focus ownership: handheld device checklist

Status: not run on a device; physical controller validation remains deferred
by the owner. This change was reproduced and checked on Orca Mac with widget
tests. No Ally access, release, or merge is part of this work.

Automated reproduction on base `ca89408`: the Back regression reported
`Expected: <0>, Actual: <1>` for the fake adapter's launch count. The fix's
focused Library paging tests pass, along with the collections, layout focus
restoration, and game detail regressions. Full-suite and CI results are
recorded on the pull request; `flutter analyze --no-fatal-infos` reports
only the seven existing informational notices in unchanged files.

Record the PR head SHA and executable SHA256 before a future authorized
device pass. Use a disposable profile and restore the existing profile and
autostart state afterward. Leave the M60 harness and its gates unchanged.
Use a local fixture library with at least 14 games in one folder; use a
harmless fixture executable to count launches.

- Open Library, open the fixture folder, focus its fourth game, then B.
  The root folder must have the selection ring; A reopens the folder with
  zero game launches. Repeat with keyboard Escape / Enter and UIA focus.
- Queue a game accessibility-focus callback, B back, then deliver the old
  callback before the transition frame and after the row detaches. A must
  still reopen the folder, with zero launches. Reopen the same folder and
  deliver the old callback again: selection stays on its first game.
- In the folder, Down three rows reaches page two and game 10. Deliver a
  delayed page-one game callback. The page and selection stay on game 10;
  A launches only game 10 once. Return to page one; old callbacks remain
  ignored, while a fresh UIA focus on a visible game still selects it.
- On the root, retain a folder focus callback, switch to Home and back,
  then select Add. Deliver the old callback: A opens Add, never a folder
  or game. Repeat the tab round trip with Standard, Carousel, and XMB Home.
- With enough folders for two root pages, repeat the late-focus page test
  on root folders. Change By console / By app and verify that callbacks
  from the previous grouping cannot select a folder in the new grouping.
- Open Settings or a game detail page over Library. Late focus from the
  covered Library must not move its remembered selection. Back returns to
  the same visible tile; a deliberate fresh focus still works.

For each no-launch step, record zero additional `launch_dispatch` entries.
During a Windows pass retain the existing WM_NULL responsiveness probes;
report hung probes, maximum latency, focus/page peer state, and screenshots.
Do not claim physical controller timing or native UIA queue delivery is
proven by the widget tests, which explicitly inject the delayed callbacks.

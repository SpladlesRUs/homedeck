# M95 Settings "Motion": Ally X device checklist

Status: waiting for a device pass. The Mac widget tests drive the rows, the
page transitions and the settle delays with a memory gamepad, synthetic
records and the fake platform adapter. Windows CI
(`tool/windows_motion_smoke.ps1`) drives the rows, the state peer, a
Library folder page turn and persistence through UIA on a hosted runner.
Neither one shows how the motion looks on the Ally X's panel and GPU.

## What changed

iiSU's Settings → Appearance → Motion lets the user choose a page
transition (iiSU: Pop), whether heroes animate, and an asset settle delay
(iiSU: 350 ms). HomeDeck used fixed values. Settings gains a **Motion**
heading after Controller with three rows:

- **Page transition** — Off (default) / Slide / Pop. Standard Home pages,
  the Library root and every folder grid play a 220 ms transition when the
  page changes (D-pad off the edge, right stick, page chevrons or the UIA
  page peers). Slide comes in 8 % of the width from the side paged toward;
  Pop scales up from 92 %; both fade in from 40 %. Opening a folder,
  switching grouping or layout never animates. The motion is paint-only:
  layout, hit testing and UIA rectangles are the settled page's from the
  first frame.
- **Animate heroes** — On (default) / Off. Off switches the Home / Library
  backdrop and the folder portrait at once, with no crossfade.
- **Art settle** — Standard (default: 0.12 s backdrop / 0.35 s folder
  portrait, the pre-M95 values) / Calm (0.4 s / 0.6 s) / Slow (0.9 s /
  1 s). How long focus must rest before hero art follows it.

The defaults reproduce pre-M95 HomeDeck exactly. Only non-default values
are saved (`pageTransition`, `animateHeroes`, `artSettle` in
`library.json`).

## UIA handles (native peers, x slots 230-233; 234 spare)

x 212-214 belong to M91, 215-218 to M92, 220-222 to M93 and 223-229 to M94
(ROM folders); none is used here.

| AutomationId | Type | Shown | Name |
| --- | --- | --- | --- |
| `settings-page-transition` | Button (Invoke) | while Settings is open | `Page transition: Off` / `Slide` / `Pop` |
| `settings-animate-heroes` | Button (Invoke) | while Settings is open | `Animate heroes: On` / `Off` |
| `settings-art-settle` | Button (Invoke) | while Settings is open | `Art settle: Standard` / `Calm` / `Slow` |
| `motion-state` | Text | always on Home / Library (not during first-run setup) | `transition=<off\|slide\|pop> heroes=<on\|off> settle=<standard\|calm\|slow> played=N last=<none\|home page=P/N style=S\|library-root page=P/N style=S\|library-folder page=P/N style=S>` |

Invoke on a row peer does exactly what A on that row does. `played=` counts
the page transitions this process started; `last=` is the latest one.

## Rules for this pass

- Use keyboard + UIA for every gate. Gates marked **record-only** need the
  Ally's own controller or a human eye on motion; physical controller
  input is not authorized, so write "not run (record-only)" unless the
  owner authorizes it. They never decide pass / fail.
- Synthetic fixtures only: the CI Epic manifest fixture (14 games, Library
  only) as `tool/windows_motion_smoke.ps1` builds it. No real games and no
  real store libraries.
- **Never send Enter or A while a game tile is focused.** No mouse or touch
  on game tiles: a single click or tap selects **and launches**. This pass
  expects 0 launches (`native-trace-state` dispatches=0).
- Read focus / UIA before every shortcut and after every Escape.
- Geometry gates compare UIA rectangles against build A (the pre-M95
  build), never centre tolerances between elements of different heights.
  The Motion rows change their value text by design: gate them on
  containment (the whole row inside the Settings viewport), not on text
  width.

Record for each result: tested commit, `homedeck.exe` SHA256, device, client
size, DPI and a screenshot. Client sizes: 1280×800 at 96 DPI and 960×600 at
144 DPI (150%).

## Gates

- [ ] **Fresh default.** `motion-state` reads `transition=off heroes=on
      settle=standard played=0 last=none`; `library.json` has none of the
      three keys.
- [ ] **Rows present and contained.** Invoke `settings-open`. The three row
      peers appear with the default Names. Scroll to the Motion heading
      (keyboard Down). Each row, description included, is fully inside the
      Settings viewport when focused, at each client size.
- [ ] **Every value stays contained.** With each row focused, Invoke its
      peer through every value (3 / 2 / 3 values). After each Invoke the
      row's UIA rectangle is inside the Settings viewport and its height
      is unchanged. Settings stays open; nothing launches.
- [ ] **Saved.** Leave Pop / Off / Calm. `library.json` has
      `"pageTransition": "pop"`, `"animateHeroes": false`,
      `"artSettle": "calm"`. `{ESC}` closes Settings (read UIA: row peers
      gone, `settings-open` back). Restart: `motion-state` reads
      `transition=pop heroes=off settle=calm played=0 last=none`.
- [ ] **Folder page turn.** Library → `library-folder-open` →
      `library-folder-next-page`: `library-folder-page` page 2 and
      `motion-state` `played=1 last=library-folder page=2/2 style=pop`.
      The focused tile's UIA rectangle equals build A's for the same page
      (paint-only motion; take it 1 s after the Invoke).
- [ ] **record-only: how it looks.** Screen-record the page turn with Pop
      and with Slide; note any tearing, flicker or a visible jump at the
      end.
- [ ] **record-only: controller.** D-pad off the last row and the right
      stick both play the transition; A after the turn launches nothing
      unless a tile is chosen (do not press A on a tile).
- [ ] **Back to defaults.** Invoke the rows back to Off / On / Standard:
      the three keys are gone from `library.json`.
- [ ] **Zero launches.** `native-trace-state` shows `dispatches=0` in every
      process.
- [ ] **Cleanup.** Restore the backed-up profile folder.

None of the gates above has been run yet. Each one waits for an authorized
device pass.

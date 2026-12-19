# Carousel focus lifetime follow-up

Status: **Mac injected-callback coverage only; Windows and physical device
checks pending authorization.** Widget tests replay saved production
accessibility callbacks using temporary profiles and `FakePlatformAdapter`.
They do not establish native UIA delivery, controller timing, driver behavior
or a real launch on the Ally X.

## Reproduced in the synthetic test before the fix

On main `c7991bf`, pin three synthetic games and select Carousel. Retain the
accessibility-focus callback from Tile 3, switch to Library, render the root,
then deliver the retained callback and press A. The root remains visible,
but its selection changes from the folder to `app-3` and the fake adapter
records one launch of Tile 3 instead of opening the folder. Without the
callback there are zero launches. Standard and XMB reject the same replay.
Returning Home before delivering the old callback also replaces the
restored Tile 1 selection with Tile 3.

`test/ui/carousel_focus_lifetime_test.dart` permanently covers departure,
return visits, overlays, layout changes, pin replacement and repinning.
Fresh callbacks still select intentionally, and assertions name the exact
fake launch target. One pointer tap and controller navigation remain
covered, along with return from Pencil to the remembered game. Existing
Home edit and layout tests cover Pencil editing, Standard and XMB.

Independent review also reproduced callback revival after Pencil → edit →
B or Done without changing any pin or the library state object. A monotonic
edit epoch now retires callbacks on entry and exit, even when every visible
surface value returns to its original value. Permanent B/Done controls
separate no injection, pre-edit replay, in-edit replay and fresh post-edit
focus, and check the exact fake launch target. Entry selection, B cancel
and a synthetic controller pin replacement during edit also have
fresh-focus controls. The unchanged independent reviewer pair failed before
this correction and passes afterward; it remains injected timing evidence, not native input.

After rebasing onto M89 (Settings "Start on"), a Library start builds
Carousel for the first time mid-session, after the start page focused the
first Library folder. Three more controls cover it: a callback retained on
that first Home visit and delivered at the Library root leaves the folder
focused, hands the runner no launch target and A opens the folder (zero
launches); delivered on a return visit it is ignored (A launches the
remembered Tile 1); fresh focus on the return visit still selects Tile 3.

Only the delayed callback **after rendering** reproduced the unseen-game
launch in the exploratory timing tests. A replay before the first redraw
did not reproduce a launch in that test. Neither result is a native timing
qualification.

## Ally X device checklist (keyboard + UIA only, not run)

Status: every box below is pending until an authorized device pass. This
pass checks that native input never revives a departed Carousel selection.
It cannot force a stale callback the way the widget tests do. Record any
late native focus you see on its own, apart from the injected tests.

### Rules for this pass

- **Keyboard + UIA only.** No controller, no physical buttons, no mouse,
  touch or pen. One tap or click on a tile, or A, selects **and launches**
  it.
- **No game activation, ever.** Never send `{ENTER}` or `{SPACE}` while
  Home is shown or a Library game tile is focused: the runner's Enter hook
  launches the mirrored tile. Never call Invoke, `DoDefaultAction`, Toggle or
  Select on a tile element. Only named peers (the AutomationIds below) are
  Invoked. A tile may get UIA `SetFocus` and nothing else.
- **Read UIA after every Escape.** After each `{ESC}`, read
  `home-layout-state`, `start-page-state`, `home-edit-state` and
  `notifications-state` (whichever exist) with a fresh `FindFirst` before the
  next step. Wait for each Name to stay the same for 1 s.
- Synthetic fixtures only: the Start Menu fixture from
  `tool/windows_start_page_smoke.ps1` (FocusCounter `.lnk` shortcuts that
  append to `launches.txt`). No real games, stores, accounts or services.
- Record for each gate: tested commit, `homedeck.exe` SHA256, client size,
  DPI, the UIA Names read and a screenshot.

### UIA handles used

| AutomationId | Use |
| --- | --- |
| `home-layout-state` | Text `layout=carousel focus=<id> index=<n>/<pins> game=<title>`; hidden off Home |
| `start-page-state` | Text `start=<home\|library> tab=<tab>` |
| `home-edit-state` | Text `edit=<on\|off> ... focus=<...>`; Home only |
| `notifications-state` / `notifications-open` / `notifications-close` | overlay round trip |
| `library-open`, `library-folder-open`, `library-folder-page`, `library-folder-back` | Library root / folder |
| `game-detail-open`, `game-detail-pin`, `game-detail-back` | pinning without launching |
| `settings-open`, `settings-start-page`, `appearance-layout-carousel` / `-standard` / `-xmb` | Settings |
| `home-edit-button`, `home-edit-done` | Pencil |
| `native-trace-state` | must show `dispatches=0` throughout |

### Setup

1. Back up `%APPDATA%\Horton Press\HomeDeck`, then delete it (fresh
   profile). Build the fixture as `tool/windows_start_page_smoke.ps1`
   does, set `HOMEDECK_STORES_FIXTURE_ONLY=1` and the `HOMEDECK_*_ROOT`
   variables, start `homedeck.exe --skip-first-run`.
2. Invoke `library-open`, then `library-empty-rescan`. Wait until
   `library-rescanning` is gone.
3. Pin every fixture app (at least two, P1 and P2) without launching: Invoke
   `library-folder-open`, then for each game: `{RIGHT}` to it (read
   `library-folder-page` `focused <game>`), Invoke `game-detail-open`,
   `game-detail-pin`, `game-detail-back`. Invoke `library-folder-back`.
4. Invoke `settings-open`, then `appearance-layout-carousel`. `{ESC}`, read
   UIA. `{PGUP}` / `{PGDN}` until `start-page-state` reads `tab=home`.
   `home-layout-state` reads `layout=carousel focus=<P1> index=1/<pins>`.

### Gates

- [ ] **Keys and UIA focus agree.** `{RIGHT}` moves to `index=2` (P2) and
  the ring sits on P2 (screenshot). `{LEFT}` goes back to P1. Find the P2
  tile element by Name and call `SetFocus` only. If it is supported,
  `home-layout-state` reads `focus=<P2>`. If not, record "SetFocus
  unsupported" and use `{RIGHT}` instead. `launches.txt` is still empty.
- [ ] **Home → Library root.** With P2 selected, `{PGDN}` until
  `start-page-state` reads `tab=library`. `home-layout-state` is gone.
  `library-folder-open` Name is `Open <first folder>` and
  `library-folder-page` is absent. Wait 3 s and read again: nothing changed,
  and the ring is on the folder, not a game (screenshot). Do not press
  Enter.
- [ ] **Library → Home return.** `{PGUP}` back to `tab=home`.
  `home-layout-state` reads `focus=<P2>` (the remembered pin), stable for
  3 s. `{LEFT}` / `{RIGHT}` still move normally.
- [ ] **Overlay round trip.** Invoke `notifications-open`
  (`notifications-state` `open=1`), then `{ESC}` and read UIA:
  `open=0`, `home-layout-state` still names the pin selected before the
  panel. Repeat with `notifications-close` instead of Escape. After each, set
  `SetFocus` on the other pin: the selection follows it.
- [ ] **Layout round trip.** Invoke `settings-open`,
  `appearance-layout-standard`, `{ESC}`, read UIA (`layout=standard`).
  Repeat with `appearance-layout-xmb`, then `appearance-layout-carousel`.
  Read UIA after each Escape. Back on Carousel the selection is a
  current pin, and fresh `SetFocus` still selects.
- [ ] **Pencil, Escape exit.** Invoke `home-edit-button`
  (`home-edit-state` `edit=on`). Change nothing. `{ESC}`, read UIA:
  `edit=off`, and `home-layout-state` names the pin from before edit.
  Fresh `SetFocus` on the other pin selects it.
- [ ] **Pencil, Done exit.** Invoke `home-edit-button`, then
  `home-edit-done`. Read UIA as above: `edit=off`, remembered pin,
  fresh `SetFocus` works.
- [ ] **Start on Library.** Invoke `settings-open`, then
  `settings-start-page` until its Name is `Start on: Library`. `{ESC}`,
  read UIA. Restart HomeDeck. `start-page-state` reads
  `start=library tab=library`, the ring is on the first folder and
  `home-layout-state` is absent. `{PGUP}` / `{PGDN}` to Home:
  `layout=carousel focus=<P1>`. `{RIGHT}` to P2, then go back to Library:
  the root still has `Open <first folder>` and no `library-folder-page`
  after 3 s. Go back to Home: `focus=<P2>`. Finally set Start on back to
  Home (`settings-start-page` Name `Start on: Home`), `{ESC}`, read UIA.
- [ ] **Small viewports.** Repeat the first three gates at 1280×800 / 144
  DPI and 960×600 / 144 DPI.
- [ ] **Zero launches.** `launches.txt` is missing or empty, and
  `native-trace-state` reads `dispatches=0` in every process of the pass.
- [ ] **Cleanup.** Restore the backed-up profile folder.

Launch behavior (one tap or A launches the current pin exactly once) stays
covered by the widget tests and the existing Windows CI smokes. This pass
does not exercise it.

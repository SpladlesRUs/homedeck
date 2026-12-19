# M89 Settings "Start on" — Ally X device checklist

Status: pending device qualification. Mac widget tests use synthetic records
and the fake platform adapter. Windows CI (`tool/windows_start_page_smoke.ps1`)
drives the same flow with keys and UIA on a hosted runner. Neither qualifies
the Ally X display, its UIA timing or its sign-in start.

## What changed

Settings has a new **Start on** row (after "Start HomeDeck at sign-in"),
matching iiSU's "Default launch page" (Settings → General). It shows
**Home** (the default) or **Library**. A / Enter / a tap on the row switches
between them. The choice is saved in `library.json` (`"startPage":
"library"`; Home writes no key) and takes effect the **next time HomeDeck
starts**: a normal launch or the sign-in Run key. Library opens on the
Library root with the focus ring on the first folder. An empty library opens
on the Library Rescan view.

What does not change: switching the row never changes the current tab or
focus. Resume from sleep keeps the tab you were on. Finishing first-run
setup (at first launch or after "Run setup again") always lands on Home.
Autostart stays OFF by default. Settings still ignores Enter / A until a
row is focused.

## UIA handles (native peers, x slots 205-206; 207-209 spare)

Stock Flutter Windows is MSAA-only, so Flutter Semantics identifiers never
become AutomationIds. The row has native `SettingsUiaPeer` HWNDs:

| AutomationId | Type | Shown | Name |
| --- | --- | --- | --- |
| `settings-start-page` | Button (Invoke) | while Settings is open | `Start on: Home` / `Start on: Library` |
| `start-page-state` | Text | always on Home / Library (not during first-run setup) | `start=<home\|library> tab=<home\|games\|achievements\|friends\|library>` |

`start=` is the saved page and `tab=` is the tab on screen now. Invoke on
`settings-start-page` does exactly what A on the row does.

## Rules for this pass

- Keyboard + UIA only. No physical buttons, no controller, no mouse or touch
  on game tiles (a single click or tap on a Library game tile selects **and
  launches** it).
- Synthetic fixtures only: the CI Start Menu fixture (two `.lnk` shortcuts
  to a FocusCounter exe that appends a line to `launches.txt`). No real games
  and no real store libraries.
- **Never send Enter / A while a game tile is focused.** This checklist needs
  no launch at all; the launch counter must stay at 0 throughout.
- Read UIA (`start-page-state`, `settings-open`, `settings-start-page`)
  after **every** Escape before the next step.
- Text should never show an ellipsis unless it really overflows. The value
  ("Home" / "Library") is short and must show in full at every size below.

Record for each result: tested commit, `homedeck.exe` SHA256, device, client
size, DPI, and a screenshot. Client sizes: 1280×800 at 96 DPI, 1280×800 at
144 DPI (150%), and 960×600 at 144 DPI.

## Setup

1. Back up the profile folder `%APPDATA%\Horton Press\HomeDeck`, then delete
   it (a fresh profile).
2. Build the Start Menu fixture as `tool/windows_start_page_smoke.ps1` does
   (or run that script once and keep its `%TEMP%\homedeck-start-page`
   folder) and set `HOMEDECK_STORES_FIXTURE_ONLY=1` plus the
   `HOMEDECK_*_ROOT` variables to the fixture folders.
3. Start HomeDeck. Invoke `library-open`, then `library-empty-rescan`. Wait
   until `library.json` lists 2 apps and `library-rescanning` is gone.

## Gates

- [ ] **Fresh default.** `start-page-state` reads `start=home tab=library`
      (you are on Library after `library-open`). `library.json` has no
      `startPage` key.
- [ ] **Row present.** Invoke `settings-open`. `settings-start-page` appears
      with Name `Start on: Home`. In the panel, the row reads "Start on" with
      the value "Home" in full (no ellipsis) at each client size.
- [ ] **Enter before focus does nothing.** With Settings just opened (no row
      focused), send `{ENTER}` once. `settings-start-page` still reads
      `Start on: Home`; the launch counter is 0.
- [ ] **Switch to Library.** Invoke `settings-start-page`. Within 2 s the
      Name is `Start on: Library`, the row shows "Library",
      `start-page-state` reads `start=library tab=library`, and
      `library.json` has `"startPage": "library"`. Settings stays open.
- [ ] **Keyboard route.** Send `{DOWN}` until the focus ring is on the
      Start on row (screenshot), then `{ENTER}`: the value goes back to
      "Home"; `{ENTER}` again: "Library". No launch.
- [ ] **Escape.** Send `{ESC}`. Read UIA: `settings-start-page` is gone,
      `settings-open` is back, `start-page-state` still reads
      `start=library tab=library` (the tab did not change).
- [ ] **No tab switch by itself.** Send `{PGDN}` until `start-page-state`
      reads `start=library tab=home`. Home is on screen.
- [ ] **Restart opens Library.** Close HomeDeck (Alt+F4 or end the process)
      and start it again. `start-page-state` reads
      `start=library tab=library`; `library-open` is absent;
      `library-folder-open` is present (its Name is the first folder); no
      `library-folder-page` (you are on the root, not inside a folder).
      The focus ring is on the first folder (screenshot). The dock shows
      Library highlighted, then idle-hides as usual; `dock-reveal-hit`
      brings it back.
- [ ] **Navigation still normal.** `{RIGHT}` / `{LEFT}` move between folders;
      `{PGUP}` / `{PGDN}` change tabs. Do not press Enter on a folder's game
      tiles. Read `start-page-state` after each Escape you send.
- [ ] **Sign-in start (optional, only if the owner approves turning
      autostart on for the pass).** Turn on "Start HomeDeck at sign-in",
      sign out and in. HomeDeck opens fullscreen on Library
      (`start=library tab=library`). Turn autostart back **off** afterwards
      and confirm `HKCU\...\Run\HomeDeck` is gone.
- [ ] **Run setup again lands on Home.** Settings → `settings-run-setup`,
      walk setup with `{ENTER}` (defaults; no stores ticked beyond what is
      detected, no pins). When Home appears, `start-page-state` reads
      `start=library tab=home`.
- [ ] **Back to Home.** Invoke `settings-open`, then `settings-start-page`:
      Name `Start on: Home`, `library.json` has no `startPage` key. `{ESC}`,
      read UIA. Restart: `start-page-state` reads `start=home tab=home` and
      `library-open` is present.
- [ ] **Zero launches.** `launches.txt` does not exist or is empty, and the
      `native-trace-state` peer shows `dispatches=0` in every process.
- [ ] **Cleanup.** Restore the backed-up profile folder; autostart is off.

All gates above stay unrun until an authorized device pass.

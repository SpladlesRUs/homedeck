# M96 Settings "Display": Ally X device checklist

Status: waiting for a device pass. The Mac widget tests toggle both rows with
a memory gamepad, keyboard events and the peers, and measure every chrome
rectangle. Windows CI (`tool/windows_display_smoke.ps1`) drives the native
peers, restarts, and compares UIA bounds on a hosted runner. Neither one
proves the Ally X's screen, its DPI or its own controller.

## What changed

iiSU's Settings → Appearance has "Button Hints" and "Show System Status".
HomeDeck always drew both. Settings now has a **Display** heading after
Motion with two switches:

- **Button hints** (on by default) shows or hides the hint pills in the
  bottom corners of Home and Library: `(B) Back  (-) Details` on the left,
  `(A) Select  (+) Menu` on the right. The dock, the grid and the empty band
  under the dock do not move when they are hidden.
- **System status** (on by default) shows or hides the top bar's clock,
  date, battery and FULLSCREEN readout. The notifications bell stays, on a
  small round chip, exactly where it was. The pencil, title pill, profile
  cluster and RT / HomeDeck mark do not move.

Only an "off" is saved (`showButtonHints: false`, `showSystemStatus: false`
in `library.json`).

## UIA handles (native peers, x slots 241-244; 245-249 spare)

x 240 is `native-trace-state`; 230-233 belong to M95 (Motion) and 223-229
to M94. None of them is used here.

| AutomationId | Type | Shown | Name |
| --- | --- | --- | --- |
| `display-state` | Text | always | `hints=<on\|off> status=<on\|off>` |
| `settings-button-hints` | Button (Invoke) | while Settings is open | `Button hints: On` / `Button hints: Off` |
| `settings-system-status` | Button (Invoke) | while Settings is open | `System status: On` / `System status: Off` |
| `display-geometry` | Text | always | `bell=L,T,W,H title=T,H profile=… pencil=… search=… back=… select=…` (logical px, or `none` when not on screen) |

Each Invoke is one A press on that row: it toggles the value. Focus, tab and
Settings stay; nothing launches.

Flutter semantics nodes used for geometry (UIA Name): `Open notifications`
(bell), `Open search` (dock), `Open details` and `Open menu` (the corner
hints; absent while hints are hidden), `Show tabs` / the dock tabs.

## Rules for this pass

- Keyboard + UIA decide every gate. Gates marked **record-only** use the
  Ally's own buttons. Physical controller input is not authorized: write
  "not run (record-only)" and move on. Record-only gates never decide pass
  or fail.
- **Never send Enter or A while a game tile is focused.** Do not click or
  tap game tiles: one click or tap selects **and launches**. This pass
  expects 0 launches.
- Send keys as raw scan codes. Read the focus (UIA focused element) before
  every key, and read UIA again after every Escape.
- Geometry gates use UIA BoundingRectangles relative to the HomeDeck
  window, never centre tolerances. "Unmoved" means every edge within 1 px
  at 96 DPI and 2 px at 144 DPI.

Record for each result: tested commit, `homedeck.exe` SHA256, device, client
size, DPI and a screenshot. Client sizes: 1280×800 at 96 DPI and 960×600 at
144 DPI (150%).

## Setup

1. Back up the profile folder `%APPDATA%\Horton Press\HomeDeck`, then delete
   it to start from a fresh profile.
2. Start HomeDeck with a synthetic fixture library (no real games). Wait for
   Home, then open Library (`library-open`).

## Gates

- [ ] **Fresh.** `display-state` = `hints=on status=on`; `library.json` has
      neither key; both row peers are absent while Settings is closed.
      Record the baseline UIA bounds of `Open notifications`, `Open search`,
      `Open details` and `Open menu`.
- [ ] **Rows.** Invoke `settings-open`. Walk to "Button hints" with raw
      Down scan codes (focus read before each). The whole row (title,
      description, switch) is inside the Settings viewport. Enter toggles
      it: `Button hints: Off`, `display-state` `hints=off`. The row keeps
      its height and stays fully inside the viewport. Repeat for "System
      status". Settings is still open.
- [ ] **Peers.** Invoke `settings-button-hints` and `settings-system-status`
      twice each: Names flip On / Off / On; the focused row stays fully
      inside the viewport after every Invoke.
- [ ] **Hidden geometry.** With both off, Esc (read UIA after it). `Open
      details` / `Open menu` are absent. `Open notifications` and `Open
      search` match the baseline. The clock, date and battery are not drawn
      (screenshot); the bell sits on its own round chip. Nothing is clipped
      at either client size.
- [ ] **Restart keeps both off.** Close HomeDeck, start it, open Library:
      `display-state` = `hints=off status=off`; geometry as above.
- [ ] **Back on.** Settings → both on → Esc. Keys gone from `library.json`.
      `Open details` / `Open menu` are back at their baseline bounds.
- [ ] **record-only: controller.** With the Ally's D-pad and A, toggle both
      rows twice. Not run unless the owner's physical-controller pass is
      authorized.
- [ ] **Zero launches.** The `native-trace-state` peer shows `dispatches=0`
      in every process.
- [ ] **Cleanup.** Restore the backed-up profile.

None of the gates above has been run yet. Each one waits for a device pass.

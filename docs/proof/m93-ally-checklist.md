# M93 Settings "Right stick pages": Ally X device checklist

Status: waiting for a device pass. The Mac widget tests drive the page turns
with a memory gamepad, synthetic records and the fake platform adapter.
Windows CI (`tool/windows_right_stick_smoke.ps1`) drives the row, the state
peer and persistence with keys and UIA on a hosted runner that has no XInput
pad. Neither one proves the Ally X's own right stick.

## What changed

iiSU binds the right stick to Scroll (Settings → Input). HomeDeck had no
controller way to jump a page: a 300-game Steam folder (9 games a page)
took about 100 D-pad presses to reach the end. The right stick now turns
whole pages where HomeDeck pages:

- **Library root and every folder grid**: Down / Right is the next page,
  Up / Left the previous one. The row and column stay (clamped to the last
  game on a short last page), like the page chevrons.
- **Standard Home**: the next / previous Home page, same row and column
  (Now playing counts as row 1, column 1).
- **Carousel Home**: a page of tiles (5), like LB / RB, but it never
  switches tabs at either end.

It does nothing at the first / last page, in any overlay (Settings,
Search, menus, detail page, Recents, Notifications …), in Home edit / move /
collection reorder modes, on XMB, with focus on the Home chrome or Jump back
in, and in first-run setup. It never launches and never changes tabs. A
push pages once; holding the stick pages again after 450 ms and then every
260 ms. The dead zone (24000 of 32767) is larger than the left stick's.

Settings → **Controller** gains **Right stick pages** under "Swap A/B and
X/Y". It is on by default (iiSU's default). Off makes the right stick do
nothing. Only a disabled stick is saved (`"rightStickPaging": false` in
`library.json`).

## UIA handles (native peers, x slots 220-221; 222 spare)

x 212-214 belong to M91 and 215-219 to M92 (Custom music); neither is used.

| AutomationId | Type | Shown | Name |
| --- | --- | --- | --- |
| `settings-right-stick` | Button (Invoke) | while Settings is open | `Right stick pages: On` / `Right stick pages: Off` |
| `right-stick-state` | Text | always on Home / Library (not during first-run setup) | `paging=<on\|off> last=<none\|library-root page=P/N\|library-folder page=P/N\|home page=P/N\|carousel tile=I/N>` |

Invoke on `settings-right-stick` does exactly what A on the row does. `last=`
is the last page turn the right stick made in this process.

## Rules for this pass

- Use keyboard + UIA for every gate. Gates marked **record-only** use the
  Ally's own right stick. Do them only if the owner's physical-controller
  pass is authorized. Otherwise write "not run (record-only)" and move on.
  They never decide pass / fail of the keyboard + UIA gates.
- Use synthetic fixtures only: the CI Start Menu fixture (two `.lnk`
  shortcuts to a FocusCounter exe that appends a line to `launches.txt`),
  plus, for the record-only paging gates, a fixture with at least 20
  shortcuts so the Start Menu folder has three pages. No real games and no
  real store libraries.
- **Never send Enter or A while a game tile is focused.** No mouse or touch
  on game tiles: a single click or tap on a tile selects **and launches**
  it. This pass expects 0 launches.
- Read UIA (`right-stick-state`, `settings-open`, `settings-right-stick`,
  `library-folder-page`) after **every** Escape and every stick push before
  the next step.
- Text should never show an ellipsis unless it really overflows.

Record for each result: tested commit, `homedeck.exe` SHA256, device, client
size, DPI and a screenshot. Client sizes: 1280×800 at 96 DPI, 1280×800 at
144 DPI (150%), and 960×600 at 144 DPI.

## Setup

1. Back up the profile folder `%APPDATA%\Horton Press\HomeDeck`, then delete
   it to start from a fresh profile.
2. Build the Start Menu fixture as `tool/windows_right_stick_smoke.ps1`
   does (or run that script once and keep its `%TEMP%\homedeck-right-stick`
   folder). Set `HOMEDECK_STORES_FIXTURE_ONLY=1` and the `HOMEDECK_*_ROOT`
   variables to the fixture folders.
3. Start HomeDeck. Invoke `library-open`, then `library-empty-rescan`. Wait
   until `library.json` lists the fixture apps and `library-rescanning` is
   gone.

## Gates

- [ ] **Fresh default.** `right-stick-state` reads `paging=on last=none`.
      `library.json` has no `rightStickPaging` key.
- [ ] **Row present.** Invoke `settings-open`. `settings-right-stick`
      appears with Name `Right stick pages: On`. In the panel, scroll to the
      Controller heading. The switch and its hint are fully visible below
      "Swap A/B and X/Y" at each client size, with no clipped panel edge
      (screenshot at 960×600/150%).
- [ ] **Turn off.** Invoke `settings-right-stick`. Name `Right stick pages:
      Off`, `right-stick-state` reads `paging=off last=none`, `library.json`
      has `"rightStickPaging": false`, and Settings stays open.
- [ ] **Keyboard Esc.** Send `{ESC}`. Read UIA: `settings-right-stick` is
      gone, `settings-open` is back, `right-stick-state` still reads
      paging=off. The tab did not change.
- [ ] **Restart keeps it.** Close HomeDeck and start it again.
      `right-stick-state` reads `paging=off last=none`.
- [ ] **record-only: off means off.** Open the Start Menu folder (Invoke
      the folder peer, not Enter on a tile) and read `library-folder-page`.
      Push the right stick down once: `library-folder-page` and
      `right-stick-state` are unchanged.
- [ ] **Turn on.** Invoke `settings-open`, then `settings-right-stick`:
      Name `Right stick pages: On`, and `library.json` has no
      `rightStickPaging` key. Send `{ESC}` and read UIA.
- [ ] **record-only: folder pages.** In the 20+ game folder, read
      `library-folder-page` (page 1). Push the right stick down once: page
      2, same row / column, `right-stick-state` `last=library-folder
      page=2/N`. Push right: page 3. Push down at the last page: nothing
      moves and the dock does not take focus. Push up / left back to page 1.
      Hold the stick down: pages keep turning about four times a second and
      stop at the last page. Nothing launches.
- [ ] **record-only: Home pages.** On Standard Home with a pinned fixture
      tile focused (D-pad, read `home-layout-state`), push right: the next
      Home page, `last=home page=2/N`; push left: back to the same tile.
      The tab stays Home.
- [ ] **record-only: overlays ignore it.** With Settings, Search and the
      Start menu open in turn, push the stick in all four directions: the
      overlay does not move, nothing behind it pages, `right-stick-state`
      `last=` is unchanged.
- [ ] **record-only: resting stick.** Leave the Ally untouched for 60 s on a
      folder page: `right-stick-state` `last=` does not change (no drift).
- [ ] **Zero launches.** The `native-trace-state` peer shows `dispatches=0`
      in every process, and `launches.txt` is empty.
- [ ] **Cleanup.** Restore the backed-up profile folder.

None of the gates above has been run yet. Each one waits for an authorized
device pass.

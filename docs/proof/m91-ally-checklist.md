# M91 Settings "Swap A/B and X/Y": Ally X device checklist

Status: waiting for a device pass. The Mac widget tests drive the remap with
a memory gamepad, synthetic records and the fake platform adapter. Windows
CI (`tool/windows_swap_buttons_smoke.ps1`) drives the row, the state peer
and persistence with keys and UIA on a hosted runner that has no XInput
pad. Neither one proves the Ally X's own buttons.

## What changed

Settings has a new **Controller** heading after the Volume slider. Under it
is a **Swap A/B and X/Y** switch, matching iiSU's Settings → Input "Swap
A/B and X/Y". It is off by default. With it on:

- the controller's **B** button selects, opens and launches
- the controller's **A** button goes back and closes
- **X** opens Search
- **Y** switches Library By console / By app

LB / RB, LT / RT, the D-pad, Start (+) and View (−) do not change. The
on-screen hints name the physical button: `(B) Select` / `(A) Back` in the
corners, an `X` badge under the dock's Search icon, a `Y` badge next to
the Library grouping chips. First-run setup ("Run setup again") uses the
same buttons and hints.

Keyboard keys keep their meaning (Enter selects, Esc goes back, bare Y
opens Search), and so do the UIA peers. Only an enabled swap is saved
(`"swapFaceButtons": true` in `library.json`). Toggling never changes the
tab or focus, never closes Settings and never launches anything.

## UIA handles (native peers, x slots 212-213; 214 spare)

| AutomationId | Type | Shown | Name |
| --- | --- | --- | --- |
| `settings-swap-buttons` | Button (Invoke) | while Settings is open | `Swap A/B and X/Y: Off` / `Swap A/B and X/Y: On` |
| `face-buttons-state` | Text | always on Home / Library (not during first-run setup) | `swap=off select=A back=B search=Y group=X` / `swap=on select=B back=A search=X group=Y` |

Invoke on `settings-swap-buttons` does exactly what A on the row does.

## Rules for this pass

- Use keyboard + UIA for every gate. Gates marked **record-only** use the
  Ally's own buttons. Do them only if the owner's physical-controller pass
  is authorized. Otherwise write "not run (record-only)" and move on. They
  never decide pass / fail of the keyboard + UIA gates.
- Use synthetic fixtures only: the CI Start Menu fixture (two `.lnk`
  shortcuts to a FocusCounter exe that appends a line to `launches.txt`).
  No real games and no real store libraries.
- **Never send Enter, A or (with the swap on) B while a game tile is
  focused,** except in the one record-only launch gate, which expects
  exactly 1 fixture launch. No mouse or touch on game tiles: a single
  click or tap on a tile selects **and launches** it.
- Read UIA (`face-buttons-state`, `settings-open`, `settings-swap-buttons`)
  after **every** Escape and every physical B / A press before the next
  step.
- Text should never show an ellipsis unless it really overflows.

Record for each result: tested commit, `homedeck.exe` SHA256, device, client
size, DPI and a screenshot. Client sizes: 1280×800 at 96 DPI, 1280×800 at
144 DPI (150%), and 960×600 at 144 DPI.

## Setup

1. Back up the profile folder `%APPDATA%\Horton Press\HomeDeck`, then delete
   it to start from a fresh profile.
2. Build the Start Menu fixture as `tool/windows_swap_buttons_smoke.ps1`
   does (or run that script once and keep its
   `%TEMP%\homedeck-swap-buttons` folder). Set
   `HOMEDECK_STORES_FIXTURE_ONLY=1` and the `HOMEDECK_*_ROOT` variables to
   the fixture folders.
3. Start HomeDeck. Invoke `library-open`, then `library-empty-rescan`. Wait
   until `library.json` lists 2 apps and `library-rescanning` is gone.

## Gates

- [ ] **Fresh default.** `face-buttons-state` reads `swap=off select=A
      back=B search=Y group=X`. `library.json` has no `swapFaceButtons`
      key. The corner hints read `(A) Select` and `(B) Back`.
- [ ] **Row present.** Invoke `settings-open`. `settings-swap-buttons`
      appears with Name `Swap A/B and X/Y: Off`. In the panel, scroll to the
      Controller heading. The switch and its hint are fully visible at each
      client size, with no clipped panel edge (screenshot at 960×600/150%).
- [ ] **Turn on.** Invoke `settings-swap-buttons`. Name `Swap A/B and X/Y:
      On`, `face-buttons-state` reads `swap=on select=B back=A search=X
      group=Y`, `library.json` has `"swapFaceButtons": true`, and Settings
      stays open. The corner hints behind the panel read `(B) Select` /
      `(A) Back`.
- [ ] **Keyboard unchanged.** Send `{ESC}`. Read UIA: `settings-swap-buttons`
      is gone, `settings-open` is back, `face-buttons-state` still reads
      swap=on. The tab did not change.
- [ ] **Hints on Home and Library.** Screenshot Home: corner hints
      `(B) Select` / `(A) Back`, Search badge `X` under the dock icon (show
      the dock with `{PGDN}` / `{PGUP}` if it is hidden). Move to Library with
      `{PGDN}`: the grouping chips show a `Y` badge.
- [ ] **Restart keeps it.** Close HomeDeck and start it again.
      `face-buttons-state` reads swap=on.
- [ ] **record-only: physical buttons with the swap on.** On Home, use the
      D-pad to move focus onto a fixture tile and read `home-layout-state`
      (focus=…) before each press. Press **A** once: nothing launches
      (launch counter unchanged). Press **X** once: Search opens. Press
      **A** twice: Search closes. Press **Y** on the Library root: the
      grouping switches. Press **B** once on a fixture tile, which is the one
      allowed launch: exactly 1 new line in `launches.txt`. Return to
      HomeDeck.
- [ ] **record-only: cannot get stuck.** Open Settings with **Start** →
      Settings. D-pad down to the Swap row, press **B** (Select now): the
      switch turns off and Settings stays open. Press **B** again (Back
      now): Settings closes.
- [ ] **Turn off.** Invoke `settings-open`, then `settings-swap-buttons`:
      Name `Swap A/B and X/Y: Off`, and `library.json` has no
      `swapFaceButtons` key. Send `{ESC}` and read UIA. Restart:
      `face-buttons-state` reads swap=off.
- [ ] **Zero launches.** The `native-trace-state` peer shows `dispatches=0`
      in every process that did not run the record-only launch gate, and
      `launches.txt` holds only that gate's line (or nothing).
- [ ] **Cleanup.** Restore the backed-up profile folder.

None of the gates above has been run yet. Each one waits for an authorized
device pass.

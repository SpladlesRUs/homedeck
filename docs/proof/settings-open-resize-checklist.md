# Settings after open and resize — Ally X device checklist

Status: pending device qualification. The Mac widget tests
(`test/ui/settings_resize_test.dart`) use synthetic records and the fake
platform adapter. They do not qualify the Ally X display, its DPI changes
or its UIA timing.

## What changed

Two observations from the Ally smoke of #109 at ace05fb:

1. **Enter toggled "Show Jump back in" on a fresh profile.** Not reproduced
   in code. No open route focuses a Settings row: the menu row, Ctrl+, , the
   `settings-open` UIA Invoke (`_openSettingsFromNative`), the XMB item and a
   reopen after a row was focused all leave primary focus on Home's root
   `Focus` node. The Settings `FocusScope` autofocus is dropped because Home
   already holds focus in the enclosing scope, so the first row is only
   focused by an arrow / D-pad (`_moveSettingsFocus`). Enter / A run
   `_activateSettingsRow`, which does nothing unless a row is focused. The
   runner's Enter hook never reaches a row on its own: while Settings is
   open, or for `kSettingsOpeningMs` after the `settings-open` Invoke, it
   posts `WM_HOMEDECK_CONFIRM`, which runs the same check. Dart ignores
   `launchFocused` while an overlay is open. With Recents empty, "Clear
   Recents" is disabled, so the **first D-pad stop is "Show Jump back in"**:
   any one Down / nudge that reaches Settings before the Enter toggles that
   row, as designed. The M71 rule still holds. A widget test pins it with
   Recents empty, and the gate below re-checks it on the device.
2. **Resizing with Settings open hid the focused row.** Fixed. Focus moves
   already scrolled their row into view, but a resize kept the old scroll
   offset, so shrinking to 960×600 at 144 DPI could push the focused row
   (Start on) out of the panel. Settings now scrolls the focused row (or
   the last row focused) back into view after the window changes size. If
   no row has been focused, it stays at the top.

## Rules for this pass

- Keyboard + UIA only. No physical buttons, no controller, no mouse or touch
  on game tiles (a single click or tap on a Library game tile selects **and
  launches** it).
- Synthetic fixtures only: the CI Start Menu fixture from
  `tool/windows_start_page_smoke.ps1`. No real games and no real store
  libraries.
- **Never send Enter / A while a game tile is focused.** This checklist needs
  no launch; the fixture launch counter must stay at 0 throughout.
- Read UIA (`settings-open`, `settings-start-page`, `settings-clear-recents`,
  `start-page-state`) after **every** Escape before the next step.

Record for each result: tested commit, `homedeck.exe` SHA256, device, client
size, DPI and a screenshot. Client sizes: 1280×800 at 96 DPI, 1280×800 at
144 DPI (150%), and 960×600 at 144 DPI.

## Setup

1. Back up `%APPDATA%\Horton Press\HomeDeck`, then delete it (a fresh
   profile, Recents empty).
2. Build the Start Menu fixture as `tool/windows_start_page_smoke.ps1` does
   and set `HOMEDECK_STORES_FIXTURE_ONLY=1` plus the `HOMEDECK_*_ROOT`
   variables to the fixture folders.
3. Start HomeDeck and stay on **Home**. Do not populate or focus any game
   tile. Note `showJumpBack` in `library.json` (absent means on).

## Gates — Enter before a row is focused (observation 1)

- [ ] **UIA open, then Enter.** On Home, Invoke `settings-open`. Wait for
      `settings-clear-recents` to appear. Send `{ENTER}` once. Settings stays
      open, `library.json` `showJumpBack` is unchanged, launch counter 0.
- [ ] **Escape.** `{ESC}`. Read UIA: `settings-open` is shown again and
      `settings-start-page` is gone.
- [ ] **Keyboard open, then Enter.** On Home, send `^,` (Ctrl+,). Send
      `{ENTER}` once. Same result as above. `{ESC}`, then read UIA.
- [ ] **Reopen after a focused row.** Invoke `settings-open`, send `{DOWN}`
      once (focus on "Show Jump back in"), `{ESC}`, read UIA, Invoke
      `settings-open` again, then `{ENTER}`. `showJumpBack` is unchanged.
      `{ESC}`, then read UIA.
- [ ] **One Down, then Enter (expected toggle).** Invoke `settings-open`,
      send `{DOWN}` then `{ENTER}`. `showJumpBack` flips (first stop with
      Recents empty). Send `{ENTER}` again to restore it. `{ESC}`, then read
      UIA.
- [ ] If any gate above toggles without a Down, save the runner trace
      (`%TEMP%\homedeck-m63-scan-trace.txt`) and list every key and UIA call
      sent since the last Escape.

## Gates — focused row after resize (observation 2)

- [ ] **Start on in view after shrink.** At 1280×800, 96 DPI, Invoke
      `settings-open`. Send `{DOWN}` until the focus ring is on "Start on"
      (the row shows in full). Without closing Settings, resize the client
      to 960×600 and set 144 DPI. Within one second the "Start on" row is
      fully inside the panel with the focus ring on it. Screenshot.
- [ ] **Row still runs.** Invoke `settings-start-page`: the Name reads
      `Start on: Library`. Invoke it again to restore `Start on: Home`.
- [ ] **Grow back.** Resize to 1280×800 at 144 DPI, then 96 DPI. The row
      stays in view at each step.
- [ ] **No row focused.** `{ESC}`, read UIA, Invoke `settings-open`, then
      resize to 960×600 at 144 DPI without pressing a key. The panel stays
      at the top (Recents heading visible). `{ENTER}` does nothing.
      `{ESC}`, then read UIA.
- [ ] Restore the profile backup.

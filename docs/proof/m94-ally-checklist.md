# M94 Settings "ROM folders": Ally X device checklist

Status: waiting for a device pass. The Mac widget tests drive the browser and
the Remove button with a memory gamepad, keyboard events, a fake disk and the
fake platform adapter. Windows CI (`tool/windows_rom_folders_smoke.ps1`)
drives the native peers and the keyboard on a hosted runner that has no
XInput pad and no microSD card. Neither one proves the Ally X's own
controller or its card slot.

## What changed

iiSU's Settings → Library has "Add game library folder" and lists the linked
folders. HomeDeck scanned one ROM folder, picked with the Windows folder
dialog. Settings now has **ROM folders**:

- Each linked folder is a row: its path and a **Remove** button. The first
  folder is still saved as `romRoot`, the rest as `extraRomFolders` in
  `library.json` (at most 8).
- **Add ROM folder** opens a controller folder browser over Settings. It
  lists the same starting places as setup (drives, home, Documents,
  Downloads). Inside a folder, "Add this folder" and "Up" come first. D-pad
  moves, A opens or adds, B / Esc goes up one level, and closes the browser
  at the starting places. Settings stays open. A new folder is saved and a
  ROM scan starts. A folder that is already linked, or inside a linked
  folder, is refused with the reason, and the browser stays open.
- **Remove**: the first press arms it ("Press again: remove + N games").
  Moving focus away disarms it. The second press unlinks the folder and
  removes the games found only in that folder from the Library, Home,
  Recents and collections. ROM files are never touched.
- One ROM scan (Settings, keyboard R, Rescan all) walks every linked folder.

## UIA handles (native peers, x slots 223-229; 230-239 spare)

x 212-214 belong to M91, 215-218 to M92 (Custom music) and 220-222 to M93.
None of them is used here.

| AutomationId | Type | Shown | Name |
| --- | --- | --- | --- |
| `rom-folders-state` | Text | while Settings is open | `folders=N armed=<i\|none> scan=<idle\|busy> last=<none\|added\|duplicate\|inside\|full\|busy\|removed games=N> browse=<closed\|roots\|folder> [path=P focus=<use\|up\|folder> items=N busy=<bool>] paths=P1\|P2` |
| `settings-rom-add` | Button (Invoke) | Settings open, browser closed | `Add ROM folder` |
| `settings-rom-remove` | Button (Invoke) | Settings open, browser closed, a folder linked | `Remove ROM folder: P` / `Confirm remove ROM folder: P (N games)` |
| `rom-browse-down` / `-open` / `-up` / `-use` | Button (Invoke) | browser open | `Next folder` / `Open folder` / `Up` / `Add this folder` |

`settings-rom-remove` presses the armed folder's Remove, otherwise the last
folder's. Each Invoke is one press.

## Rules for this pass

- Keyboard + UIA decide every gate. Gates marked **record-only** use the
  Ally's own buttons. Physical controller input is not authorized: write
  "not run (record-only)" and move on. Record-only gates never decide pass
  or fail.
- Use synthetic fixtures only. Make two fixture folders of empty ROM-named
  files, one on the internal drive and, if a microSD card is inserted, one
  on the card (for example `D:\HomeDeckFixture\Roms` with `Alpha.gba`).
  Otherwise use a second internal folder. Never link a folder that holds
  real games.
- **Never send Enter or A while a game tile is focused.** Do not click or
  tap game tiles: one click or tap selects **and launches**. This pass
  expects 0 launches.
- Send keys as raw scan codes. Read `rom-folders-state` (the focus) before
  every key, and read UIA again after every Escape.
- After every add, remove or browser close, the focused Settings button
  (Add, or a Remove) must be fully inside the Settings viewport. Whenever a
  folder row is focused, added, armed or disarmed, the whole row (path and
  Remove button) must be inside the viewport. Measure with UIA rectangles
  of the panel, the path and the button, never with centre tolerances.
- Text shows an ellipsis only when it really overflows.

Record for each result: tested commit, `homedeck.exe` SHA256, device, client
size, DPI and a screenshot. Client sizes: 1280×800 at 96 DPI, 1280×800 at
144 DPI (150%), and 960×600 at 144 DPI.

## Setup

1. Back up the profile folder `%APPDATA%\Horton Press\HomeDeck`, then delete
   it to start from a fresh profile.
2. Make the fixture folders above. Set `HOMEDECK_ROM_BROWSE_ROOTS` to the
   parent of the fixture folders so they are listed first. Leave
   `HOMEDECK_ROM_ROOT` **unset**: it overrides every linked folder.
3. Start HomeDeck. Wait for Home.

## Gates

- [ ] **Fresh.** Invoke `settings-open`. `rom-folders-state` starts with
      `folders=0 armed=none scan=idle last=none browse=closed`.
      `settings-rom-remove` is absent. The ROM folders section shows Add ROM
      folder and Scan ROM folder and no folder rows.
- [ ] **Open the browser.** Invoke `settings-rom-add`. Within 2 s
      `rom-folders-state` reads `browse=roots` with focus on the first
      starting place. `settings-rom-add` is hidden and the four
      `rom-browse-*` peers are shown. WM_NULL probes answer within 2 s.
      If a probe falls entirely inside the Windows "Please wait" text-scale
      cover, it is record-only.
- [ ] **Keyboard browse.** Using raw scan codes (Down, Enter), read the
      focus before each key and reach the first fixture folder. Enter on
      "Add this folder": `last=added`, `browse=closed`, `folders=1`, and
      `scan=busy` then `scan=idle`. The fixture ROMs are in Library (By
      console). The Add button is fully inside the Settings viewport.
- [ ] **Second folder (card).** Add the second fixture folder the same way:
      `folders=2`, `library.json` has `extraRomFolders`, and both folders'
      ROMs are in Library. The button reads "Scan ROM folders".
- [ ] **Refused picks.** Browse to the first folder again and choose "Add
      this folder": `last=duplicate`, the browser stays open with "That
      folder is already linked." A subfolder of it gives `last=inside`.
- [ ] **Escape walks up.** Send Esc once per level and read UIA after each
      one. Each Esc goes up one folder. At the starting places, Esc closes
      only the browser: `browse=closed`, `settings-rom-add` back, Settings
      still open.
- [ ] **Restart keeps both.** Close HomeDeck, start it, open Settings:
      `folders=2` and both paths are listed.
- [ ] **Remove arms.** Invoke `settings-rom-remove`: `armed=1` and the Name
      reads `Confirm remove ROM folder: <second> (N games)`. The button shows
      "Press again: remove + N games". Nothing is removed yet.
- [ ] **Remove.** Invoke it again: `folders=1`,
      `last=removed games=N`, only the second folder's games are gone,
      `extraRomFolders` is absent, and the fixture files still exist. Focus
      is on Add, fully inside the viewport.
- [ ] **Text scale.** At 960×600 / 150% (and after changing Windows text
      size with Settings open), open the browser in a folder with 20+
      subfolders and walk to the last one: the selected row stays fully
      inside the browser list. The Settings row focused afterwards is fully
      inside the viewport.
- [ ] **record-only: controller.** With the Ally's D-pad and A / B, repeat
      Open the browser → add → Remove (twice). Not run unless the owner's
      physical-controller pass is authorized.
- [ ] **Zero launches.** The `native-trace-state` peer shows `dispatches=0`
      in every process.
- [ ] **Cleanup.** Delete the fixture folders file by file. Restore the
      backed-up profile.

None of the gates above has been run yet. Each one waits for a device pass.

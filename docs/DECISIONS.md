# HomeDeck decisions (milestone 1)

## Open product questions

These stay unresolved on purpose. The data model is not narrowed around either
answer.

1. **Library scope.** Is HomeDeck limited to games and emulators, or does it
   include general applications? Records already support an optional `category`
   and a free-form display name. Milestone 1 does not filter the library.
2. **Manual add vs discovery.** Manual Add remains the primary path (native
   `.exe` / `.lnk` / store URI, or emulator + ROM + `{rom}` args). Windows
   Steam library scan feeds Library via `PlatformAdapter.discover()` →
   `LibraryController.importDiscovered`. Humans use Settings → Scan Steam or
   Library `+` → Rescan Steam;
   Ally Phase2 uses bare **S** (WH_KEYBOARD_LL → `WM_HOMEDECK_SCAN_STEAM` →
   Dart `scanSteam`, same as the Settings button — no Settings UIA). Optional
   `HOMEDECK_STEAM_ROOT` points the scanner at a fixture Steam tree. Start Menu
   Programs scan uses `discoverStartMenu()` → `importStartMenu` (same import
   path). Humans use Settings → Scan Start Menu or Library `+` → Rescan Start
   Menu; Ally uses bare **P** (`WM_HOMEDECK_SCAN_START_MENU` →
   `scanStartMenu`). Optional `HOMEDECK_START_MENU_ROOT` points at a fixture
   Programs tree. Pinning a focused Library tile to Home: humans use Menu /
   Details → Add to Home; Ally uses bare **H** (`WM_HOMEDECK_PIN_HOME` →
   `pinFocusedToHome`, same `LibraryController.pinToHome` — menu UIA is not
   required). Unpin / Library remove: humans use Menu / Details; Ally uses
   bare **Delete** / **Backspace** (`WM_HOMEDECK_REMOVE` → `removeFocused`,
   same `_requestRemove` — menu UIA is not required). Library confirm Enter is
   `WM_HOMEDECK_CONFIRM` (not ShellExecute). ROM-folder discovery uses
   `discoverRoms()` → `importRoms`. Humans use Settings → Choose ROM folder /
   Scan ROM folder or Library `+` → Rescan ROM folder; Ally uses bare **R**
   (`WM_HOMEDECK_SCAN_ROMS` → `scanRoms`). Optional `HOMEDECK_ROM_ROOT` /
   `HOMEDECK_EMULATOR` fixture the folder and emulator. Epic Games scan uses
   `discoverEpic()` → `importEpic`. Humans use Settings → Scan Epic Games or
   Library `+` → Rescan Epic Games; Ally uses bare **E**
   (`WM_HOMEDECK_SCAN_EPIC` → `scanEpic`). Optional `HOMEDECK_EPIC_ROOT`
   points at a fixture Manifests / Data tree. GOG Galaxy scan uses
   `discoverGog()` → `importGog`. Humans use Settings → Scan GOG or Library
   `+` → Rescan GOG; Ally uses bare **G** (`WM_HOMEDECK_SCAN_GOG` →
   `scanGog`). Optional `HOMEDECK_GOG_ROOT` points at a fixture Games /
   install tree. Ubisoft Connect scan uses `discoverUbisoft()` →
   `importUbisoft`. Humans use Settings → Scan Ubisoft Connect or Library
   `+` → Rescan Ubisoft Connect; Ally uses bare **U**
   (`WM_HOMEDECK_SCAN_UBISOFT` → `scanUbisoft`). Optional
   `HOMEDECK_UBISOFT_ROOT` points at a fixture Games / install tree
   (`ubisoftgame-*.info`). EA App / Origin scan uses `discoverEa()` →
   `importEa`. Humans use Settings → Scan EA App or Library `+` → Rescan
   EA App; Ally uses bare **O** (`WM_HOMEDECK_SCAN_EA` → `scanEa`).
   Optional `HOMEDECK_EA_ROOT` points at a fixture Games / install tree
   (`__Installer\installerdata.xml`). Battle.net scan uses
   `discoverBattlenet()` → `importBattlenet`. Humans use Settings → Scan
   Battle.net or Library `+` → Rescan Battle.net; Ally uses bare **N**
   (`WM_HOMEDECK_SCAN_BATTLENET` → `scanBattlenet`). Optional
   `HOMEDECK_BATTLENET_ROOT` points at a fixture Games / Agent
   `product.db` / install tree (`battlenetgame-*.info`). Xbox /
   Microsoft Store / Game Pass PC scan uses `discoverXbox()` →
   `importXbox`. Humans use Settings → Scan Xbox / Microsoft Store or
   Library `+` → Rescan Xbox / Microsoft Store; Ally uses bare **W**
   (`WM_HOMEDECK_SCAN_XBOX` → `scanXbox`). Optional `HOMEDECK_XBOX_ROOT`
   points at a fixture XboxGames / GamingRoot / install tree
   (`xboxgame-*.info` or `MicrosoftGame.config`). Prefer `msxbox:` /
   `xbox:` / `ms-windows-store:` when a product id is known; else AppX
   AUMID (`shell:AppsFolder\{PFN}!{AppId}`); else resolved `.exe`.
   UWP/Game Pass limits: WindowsApps is often ACL-locked; raw `.exe`
   launch frequently fails — URI/AUMID is best-effort. Games-only
   filtering of Steam tools/redistributables, Start Menu entries, Epic
   manifests, GOG info files, Ubisoft installs, EA installs, Battle.net
   installs, or Xbox installs is left open with library scope (Epic skips
   incomplete installs only; Battle.net skips Agent/client component
   uids only).

## Official app icon

Tre supplied `assets/branding/homedeck-icon.png` (1254×1254). That file is stored
unaltered. Windows `windows/runner/resources/app_icon.ico` is generated from it
with 16, 24, 32, 48, 64, 128, and 256 px layers for the window and taskbar
(via `IDI_APP_ICON` in the runner). The in-app header, settings/about, and
README use the same PNG.

## Windows icon extraction

`WindowsAdapter.resolveIcon` extracts icons on Windows primarily through the
runner MethodChannel (`homedeck/win32` → `extractIcon`): C++ resolves `.lnk`
targets via `IShellLinkW`, pulls PE/Shell icons (`PrivateExtractIconsW` /
`ExtractIconExW` / `SHGetFileInfoW`), and encodes PNG with WIC. A Dart FFI
path remains as a secondary fallback. Bytes are written with sync IO into
`icons/<id>.png` (relative `iconRef`) — the same [IconCache] format as
generated tiles.

Ally M2 icon add (through 1676362): `_homedeck_ready.png` PASS but
**zero** `icons/<id>.png`; `apps=[]`; harness **`Open dialog not found`**.
Root causes stacked: (1) Phase2 never Confirms the in-app Add sheet —
Windows empty-slot / Dart `A` still one-shot `addFromPicker`. (2)
`file_selector` IFileDialog is not FindWindow-able. (3) SendKeys `a`
often never reaches Flutter Shortcuts, so MethodChannel `pickOpenFile`
never ran and classic OFN never appeared. Fix: runner `WH_KEYBOARD_LL`
on `A` posts `WM_HOMEDECK_ADD` → UI-thread `GetOpenFileNameW` with
**window class `#32770`**, **window title exactly `Open`** (OK button
label only is `Add to HomeDeck`; title is force-set in `CDN_INITDONE`),
then `addPickedPath` → Dart `addRecord` + `icons/<id>.png`. Optional
`HOMEDECK_ADD_PATH` bypasses the modal. Ally Phase2 Open wait (do not change harness):
`Wait-WindowTitle -Title 'Open' -TimeoutSec 8` with exact
`(Get-WindowTitle $h) -eq 'Open'` (visible windows; no class filter).
Dialog title is forced to exact `Open` on WM_INITDIALOG and CDN_INITDONE;
OK button may still read `Add to HomeDeck`. Ready seed and tile adds share
`IconCache.writeBytesSync`. `addFromPicker` refuses success without a
durable tile PNG.

When extraction is unavailable (non-Windows host, store URI, missing file,
or any Win32 failure), the placeholder / generated tile already on disk
remains. Extraction never blocks adding a game.

## Steam Deck validation pending

Linux support must include the Steam Deck as a handheld Linux profile. That
work has not started. Pending before calling Linux "done":

- Display scaling at Deck native resolution and in docked TV modes
- Controller navigation through the existing intent set
- Launching games/apps from SteamOS (desktop entries, Steam, Flatpak)

Do not treat Deck as a separate app.

## Platform limits (milestone 1)

| Area | Status |
| --- | --- |
| Windows `.exe` launch via `Process.start` (detached) | Implemented; **not verified on a real Windows PC in this environment** |
| Windows `.lnk` / store URI launch via `cmd /c start` | Implemented as best-effort; **not verified on real Windows** |
| Restore HomeDeck when local game exits | Implemented for tracked `.exe`/`.lnk` (`ShellExecuteEx` + wait); store URIs best-effort launch only (no Steam overlay / session hooks) |
| Emulator + ROM launch with `{rom}` args | Implemented; **not verified on real Windows** |
| Windows PE / `.lnk` icon extraction | Runner MethodChannel + WIC (Dart FFI fallback); generated tile fallback |
| Steam library scanner (Windows) | Implemented; Settings → Scan Steam library |
| Start Menu Programs scanner (Windows) | Implemented; Settings → Scan Start Menu / bare **P** |
| Pin focused Library tile to Home | Implemented; UI Add to Home / bare **H** |
| Unpin / remove focused tile | Implemented; UI Remove / bare **Delete**/**Backspace** |
| ROM-folder scanner | Implemented; Settings → Scan ROM folder / bare **R** |
| Epic Games scanner (Windows) | Implemented; Settings → Scan Epic Games / bare **E** |
| GOG Galaxy scanner (Windows) | Implemented; Settings → Scan GOG / bare **G** |
| Ubisoft Connect scanner (Windows) | Implemented; Settings → Scan Ubisoft Connect / bare **U** |
| EA App / Origin scanner (Windows) | Implemented; Settings → Scan EA App / bare **O** |
| macOS / Android launch | Not implemented |
| Linux / Steam Deck launch | Not implemented |
| Accounts, cloud sync | Out of scope |

## How to run on Windows

Requirements: Flutter stable (3.50.x) with the Windows desktop toolchain
(Visual Studio 2022 with "Desktop development with C++").

```bat
flutter config --enable-windows-desktop
flutter pub get
flutter run -d windows
```

Release build:

```bat
flutter build windows --release
```

The executable is under `build\windows\x64\runner\Release\homedeck.exe`.

Add an app with the on-screen **Add** tile or keyboard **A**. On Windows, **A**
(and empty Add slots) one-shot open a classic `GetOpenFileName` dialog
(window title **Open**, OK label **Add to HomeDeck**) and persist + pin to
Home immediately — Ally Phase2 SendKeys `a` expects a FindWindow-able
`Open` / `#32770` dialog and checks `library.json` after it closes (it never
Confirms an in-app sheet). Tip `bdd3ba1` failed because `file_selector`'s
`IFileDialog` was not FindWindow-able; tip `82a5a20` still failed because
SendKeys `a` never reached Flutter Shortcuts / MethodChannel `pickOpenFile`,
so classic OFN never ran (`Open dialog not found` → `apps=[]`). The runner
`WH_KEYBOARD_LL` hook now posts `WM_HOMEDECK_ADD` on bare **A** (same path as
F11/Enter), shows OFN on the UI thread, then notifies Dart via
`addPickedPath` (which also lands `icons\<id>.png`). Optional
`HOMEDECK_ADD_PATH` (absolute `.exe` / `.lnk`) bypasses the modal and still
lands a pinned tile — **if Ally sets it, skip the FindWindow Open wait** and
assert `library.json` / Enter only. Emulated / URI add uses Menu → Add game
(sheet). Then press Enter (or click) to launch. Layout is stored in the
application support directory provided by `path_provider` (typically under
`%AppData%`) as `library.json`. Cached icons live next to it in `icons\`
(PE / `.lnk` extract via the runner, with a placeholder PNG guaranteed before
upgrade). `PreferencesRepository` seeds `library.json` on first load and
saves with a flushed direct write (temp copy + final overwrite + apps
round-trip check) under `%AppData%\Horton Press\HomeDeck\`. Empty `apps[]`
writes never clobber a non-empty on-disk library. `LibraryController`
serializes commits and persists the live `_state` at write time. Windows
launches use the runner `homedeck/win32` MethodChannel (`ShellExecuteW`), then
Dart FFI / CreateProcess / `cmd /c start`. Ally Phase2 drives keys with
`WScript.Shell.SendKeys` (not top-level `WM_KEYDOWN`), so the runner installs
a `WH_KEYBOARD_LL` hook for F11 chrome, Enter→focused path, A→classic Open,
S→Steam scan, P→Start Menu scan, R→ROM-folder scan, E→Epic Games scan,
G→GOG Galaxy scan, U→Ubisoft Connect scan, O→EA App / Origin scan,
H→pin focused Library tile to Home, and
Delete/Backspace→unpin / Library remove while HomeDeck is foreground; Dart
mirrors the focused launch target,
handles a native `launchFocused` fallback when the mirror is empty, and
persists native `addPickedPath` results. While Library remove confirm is
pending, Enter is `confirmFocused` (not ShellExecute). Dart FFI FindWindow remains a fallback
for F11 because `window_manager` 0.7 often never binds the stock Flutter
window.

### Ally M4 Start Menu smoke

1. Optional fixture: set `HOMEDECK_START_MENU_ROOT` to a Programs-like tree of
   `.lnk` files (or use the real Start Menu on the Ally box).
2. Launch HomeDeck; bare SendKeys **`p`** (no Settings UIA) runs
   discoverStartMenu → importStartMenu.
3. Open Library → By app; new tiles appear (Other / matching store). Pin one
   with Add to Home; focus it; SendKeys Enter launches.
4. SendKeys **`p`** again: `apps.length` unchanged (no duplicate targets).
5. Bare **`s`** and Manual Add (**`a`**) remain unchanged.

### Ally M5 pin-to-Home smoke

1. Scan or open Library with apps present; focus a Library tile (not a folder).
2. Bare SendKeys **`h`** (no Menu / Add to Home UIA) → `home.slots` gains that
   app id; UI switches to Home with the pinned tile focused and the Enter
   launch mirror refreshed (same `pinToHome` as UI Add to Home).
3. SendKeys Enter launches that app (UIA dock → Home keeps the pin focus —
   does not steal to Now Playing).
4. Spot-check bare **`s`** / **`p`** / **`a`** unchanged.

### Ally M6 ROM-folder smoke

1. Set `HOMEDECK_ROM_ROOT` to a fixture folder with 1–2 fake ROMs (or real if
   present). Optional `HOMEDECK_EMULATOR` points at an emulator `.exe`.
2. Launch HomeDeck; bare SendKeys **`r`** (no Settings UIA) runs
   discoverRoms → importRoms.
3. Open Library → By console / Emulated; new ROM tiles appear. If
   `HOMEDECK_EMULATOR` (or a single obvious library emulator) is set, pin one
   with **`h`** and SendKeys Enter launches. If no emulator is configured,
   tiles still import but Enter shows the existing missing-file / incomplete
   launch error until the user finishes the emulator path via Manual Add /
   edit — that is expected.
4. SendKeys **`r`** again: `apps.length` unchanged (no duplicate ROM paths).
5. Spot-check bare **`s`** / **`p`** / **`h`** / **`a`** unchanged.

### Ally M8 restore-on-exit smoke

1. Fullscreen-on-launch ON (default); pin notepad (or another short-lived
   `.exe`); SendKeys Enter → HomeDeck enters fullscreen.
2. Exit notepad → HomeDeck returns to the foreground and leaves fullscreen
   (windowed chrome). Menu music unducks.
3. Settings → turn OFF “Return to HomeDeck when game exits” → launch notepad
   again, exit → HomeDeck does **not** force restore (stays background /
   launch fullscreen as left).
4. Spot-check F11 and bare **`s`** / **`p`** / **`r`** / **`h`** / **`a`**.
5. Store URI / `steam://` tiles still launch; restore is best-effort only
   (no process wait / Steam overlay hooks) — do not FAIL the smoke if a
   Steam session does not auto-return.

### Ally M9 unpin / Library remove smoke

1. Pin a launchable app (e.g. notepad) to Home; focus it; SendKeys **Delete**
   (or **Backspace**) → tile unpinned (`home.slots` / UI). No Menu UIA.
2. Library: focus a removable tile; **Delete** → confirm overlay; **Enter** →
   app gone from `library.json` / UI (**no** accidental launch).
3. **Escape** on confirm cancels; spot-check F11 and **`s`** / **`p`** /
   **`r`** / **`h`** / **`a`**.

### Ally M10 Epic Games smoke

1. Optional fixture: set `HOMEDECK_EPIC_ROOT` to a folder of 1–2 fake
   `*.item` manifests (or a Data root with `Manifests/`), or use a real Epic
   Games Launcher install on the Ally box.
2. Launch HomeDeck; bare SendKeys **`e`** (no Settings UIA) runs
   discoverEpic → importEpic.
3. Open Library → By app → Epic; new tiles appear. Focus one; bare **`h`**
   pins to Home; SendKeys Enter launches (URI via
   `com.epicgames.launcher://apps/…` when present — best-effort if Epic is
   not installed; else resolved `.exe`).
4. SendKeys **`e`** again: `apps.length` unchanged (no duplicate targets).
5. Spot-check F11 and bare **`s`** / **`p`** / **`r`** / **`h`** / **`a`** /
   Delete.

### Ally M11 GOG Galaxy smoke

1. Optional fixture: set `HOMEDECK_GOG_ROOT` to a Games-like tree of 1–2
   folders each with `goggame-*.info` (or a single install folder), or use a
   real GOG Galaxy install on the Ally box.
2. Launch HomeDeck; bare SendKeys **`g`** (no Settings UIA) runs
   discoverGog → importGog.
3. Open Library → By app → GOG; new tiles appear. Focus one; bare **`h`**
   pins to Home; SendKeys Enter launches (URI via
   `goggalaxy://openGameView/…` when present — best-effort if Galaxy is not
   installed; else resolved `.exe`).
4. SendKeys **`g`** again: `apps.length` unchanged (no duplicate targets).
5. Spot-check F11 and bare **`s`** / **`p`** / **`r`** / **`e`** / **`h`** /
   **`a`** / Delete.

### Ally M12 Ubisoft Connect smoke

1. Optional fixture: set `HOMEDECK_UBISOFT_ROOT` to a Games-like tree of 1–2
   folders each with `ubisoftgame-*.info` (or a single install folder), or use
   a real Ubisoft Connect install on the Ally box.
2. Launch HomeDeck; bare SendKeys **`u`** (no Settings UIA) runs
   discoverUbisoft → importUbisoft.
3. Open Library → By app → Ubisoft Connect; new tiles appear. Focus one; bare
   **`h`** pins to Home; SendKeys Enter launches (URI via
   `uplay://launch/…` when present — best-effort if Connect is not
   installed; else resolved `.exe`).
4. SendKeys **`u`** again: `apps.length` unchanged (no duplicate targets).
5. Spot-check F11 and bare **`s`** / **`p`** / **`r`** / **`e`** / **`g`** /
   **`h`** / **`a`** / Delete.

### Ally M13 EA App / Origin smoke

1. Optional fixture: set `HOMEDECK_EA_ROOT` to a Games-like tree of 1–2
   folders each with `__Installer\installerdata.xml` (or a single install
   folder), or use a real EA App / Origin install on the Ally box.
2. Launch HomeDeck; bare SendKeys **`o`** (no Settings UIA) runs
   discoverEa → importEa.
3. Open Library → By app → Origin / EA app; new tiles appear. Focus one; bare
   **`h`** pins to Home; SendKeys Enter launches (URI via
   `origin://launchgame/…` when present — best-effort if EA App is not
   installed; else resolved `.exe`).
4. SendKeys **`o`** again: `apps.length` unchanged (no duplicate targets).
5. Spot-check F11 and bare **`s`** / **`p`** / **`r`** / **`e`** / **`g`** /
   **`u`** / **`h`** / **`a`** / Delete.

### Ally M14 Battle.net smoke

1. Optional fixture: set `HOMEDECK_BATTLENET_ROOT` to a Games-like tree of
   1–2 folders each with `battlenetgame-*.info` (or an Agent `product.db`
   / install folder), or use a real Battle.net install on the Ally box.
2. Launch HomeDeck; bare SendKeys **`n`** (no Settings UIA) runs
   discoverBattlenet → importBattlenet.
3. Open Library → By app → Battle.net; new tiles appear. Focus one; bare
   **`h`** pins to Home; SendKeys Enter launches (URI via
   `battlenet://…` when present — best-effort if Battle.net is not
   installed; else resolved `.exe`).
4. SendKeys **`n`** again: `apps.length` unchanged (no duplicate targets).
5. Spot-check F11 and bare **`s`** / **`p`** / **`r`** / **`e`** / **`g`** /
   **`u`** / **`o`** / **`h`** / **`a`** / Delete.

### Ally M15 Xbox / Microsoft Store smoke

1. Optional fixture: set `HOMEDECK_XBOX_ROOT` to an XboxGames-like tree of
   1–2 folders each with `xboxgame-*.info` or `MicrosoftGame.config` (or
   a real Xbox / Game Pass PC install / GamingRoot on the Ally box).
2. Launch HomeDeck; bare SendKeys **`w`** (no Settings UIA) runs
   discoverXbox → importXbox.
3. Open Library → By app → Xbox / Microsoft Store; new tiles appear.
   Focus one; bare **`h`** pins to Home; SendKeys Enter launches (URI via
   `msxbox:` / `xbox:` / `ms-windows-store:` or AUMID when present —
   best-effort for UWP/Game Pass; raw `.exe` often fails).
4. SendKeys **`w`** again: `apps.length` unchanged (no duplicate targets).
5. Spot-check F11 and bare **`s`** / **`p`** / **`r`** / **`e`** / **`g`** /
   **`u`** / **`o`** / **`n`** / **`h`** / **`a`** / Delete.

### Ally M16 animated focus smoke

Visual check (widget tests cover ring presence / scale / spin; Ally confirms
motion on device). Focused Home / Library / folder tiles — including empty
Home slots — use a spinning cyan→cyanDeep→gold gradient ring plus a slight
scale-up (`TileFace`); unfocused tiles stay calm (no ring).

1. Launch HomeDeck; move focus across Home tiles (filled + empty) — focused
   tile shows the animated ring / scale (not a static outline).
2. Library folder: focus games — same focus treatment; folder hero still
   settles / crossfades after ~350 ms.
3. Spot-check Enter launch, Delete / unpin, F11, and bare
   **`s`** / **`p`** / **`r`** / **`e`** / **`g`** / **`u`** / **`o`** /
   **`n`** / **`w`** / **`h`** / **`a`** unchanged.

### Ally M17 auto-hide tab dock smoke

The bottom tab dock auto-hides after **2.5s** idle on Home and Library root
(and the placeholder tabs). Activity (D-pad / keys / pointer while visible)
resets the timer; it does not unhide a already-hidden dock. LB / RB,
PageUp / PageDown, next/prev-tab intents, dock tab taps, and the bottom
`dock-reveal-hit` strip force the dock visible again (slight slide; no
opacity fade so Ally UIA keeps tab Semantics during the entrance and across
tab switches). A show-epoch cancels in-flight idle hides so force-show /
PageDown cannot be immediately re-hidden. Inside a Library folder the dock
stays on the existing hide + `_dockForced` path (down-edge / LB-RB /
PageUp-PageDown / bottom hit). The first LB/RB or PageUp/PageDown while the
folder dock is down only force-reveals TabDock (stay in folder; Ally UIA
sees 5 tabs again); a second press then exits and advances the tab. Never
skip dock tabs when cycling.

1. On Home: wait idle → dock hides (removed from tree; bottom hit strip remains).
2. SendKeys PageDown or gamepad RB → dock returns; tab advances (Home→Games
   on PageDown / RB; LB wraps Home→Library).
3. Open a Library folder → dock hidden; PageDown / LB/RB / bottom hit
   remounts TabDock while staying in the folder (`_dockForced`).
4. Spot-check Enter, Delete, F11, focus ring, and bare
   **`s`** / **`p`** / **`r`** / **`e`** / **`g`** / **`u`** / **`o`** /
   **`n`** / **`w`** / **`h`** / **`a`**.

### Ally M18 title-pill page dots smoke

On Home the centered title pill shows WiiSU-style page dots (active page
emphasized) instead of a text title — matching iiSU “title bar off → page
dots in capsule.” Library, open folders, and other tabs keep the focused-item
(or section) name as text. The under-grid page-dot row is removed so the pill
is the primary pager chrome. Pill stays truly centered.

1. Home: title-pill shows page dots; active page matches; change page (dot tap
   or existing pager / edge arrows) updates the active dot.
2. Library / open folder: title-pill shows focused name (text), not dots.
3. Spot-check dock idle hide, focus ring, Enter/Delete, F11, and bare
   **`s`** / **`p`** / **`r`** / **`e`** / **`g`** / **`u`** / **`o`** /
   **`n`** / **`w`** / **`h`** / **`a`**.

### Ally M19 context-sensitive + menu smoke

Home `+` stays **Customize Home**: Add game, Global Search, Reorder home,
New Collection, Settings, Exit — no Library scan rows. Library (root or
inside a folder) `+` is Library-focused: Add game, Global Search, **Rescan
Steam** / **Rescan Start Menu** / **Rescan ROM folder** (same import paths
as Settings and harness bare **S** / **P** / **R** — keys `menu-scan-steam`
/ `menu-scan-start-menu` / `menu-scan-roms`), Details / Add to Home when a
tile is focused, Settings, Exit. Home-only Reorder / New Collection stay
null on Library. Storefront rescans were Settings-only in M19; see M20.

**Ally open:** idle-hide drops Shortcuts focus, so OpenMenuIntent alone never
sees harness `=` / `+`. Harness opens via WH_KEYBOARD_LL bare **VK_OEM_PLUS**
/ **VK_ADD** → `WM_HOMEDECK_OPEN_MENU` → Dart `openMenu` (same `_menuOpen =
true`), or UIA Invoke on `(+) Menu` / `menu-open-hit` (`Semantics.onTap`).

1. Home: open menu via `=` / `+` / VK_OEM_PLUS **or** UIA Invoke `(+) Menu` /
   `menu-open-hit` → Customize Home; Reorder / New Collection present; no
   Library scan rows.
2. Library: open menu → Rescan Steam / Start Menu / ROMs present; invoke
   `menu-scan-steam` → tiles import (or scan message); close menu.
3. Spot-check title-pill dots on Home, dock idle, focus ring, Enter/Delete,
   F11, and bare **`s`** / **`p`** / **`r`** / **`e`** / **`g`** / **`u`** /
   **`o`** / **`n`** / **`w`** / **`h`** / **`a`**.

### Ally M20 Library + storefront rescans

Library `+` adds storefront Rescan rows (same import paths as Settings and
harness bare **E** / **G** / **U** / **O** / **N** / **W**): **Rescan Epic
Games** (`menu-scan-epic`), **Rescan GOG** (`menu-scan-gog`), **Rescan
Ubisoft Connect** (`menu-scan-ubisoft`), **Rescan EA App** (`menu-scan-ea`),
**Rescan Battle.net** (`menu-scan-battlenet`), **Rescan Xbox / Microsoft
Store** (`menu-scan-xbox`). Steam / Start Menu / ROM rows from M19 stay.
Home Customize Home stays unchanged — no storefront or Steam/Start/ROM
scan rows. Bare harness keys and Settings buttons are unchanged.

1. Home: open menu (VK_OEM_PLUS or `menu-open-hit`) → Customize Home; no
   Rescan storefront / Steam / Start / ROM rows.
2. Library: open menu → Rescan Steam / Start / ROM **and** Epic / GOG /
   Ubisoft / EA / Battle.net / Xbox present; invoke `menu-scan-epic` (or
   one storefront) → import / message; close menu.
3. Spot-check title-pill / dock / focus, Enter / Delete, F11, and bare
   **`s`** / **`p`** / **`r`** / **`e`** / **`g`** / **`u`** / **`o`** /
   **`n`** / **`w`** / **`h`** / **`a`**.

### Ally M21 Details menu smoke

Focused game/app **Details** is a real action menu (not a title/path card):
**Add to Home** / **Remove from Home** / **Remove from Library** when
applicable, plus **Close · B**. Kind/path stay as a header subtitle.
Empty slot / no usable focus keeps today’s no-op or close-only sheet —
no invented empty-slot widgets. Do not invent Manage Media, artwork
scrape, RetroAchievements, or per-game settings.

**Ally open:** idle-hide drops Shortcuts focus, so OpenDetailsIntent alone
never sees harness `-`. Harness opens via WH_KEYBOARD_LL bare
**VK_OEM_MINUS** → `WM_HOMEDECK_OPEN_DETAILS` → Dart `openDetails` (same
`_openDetails`), or UIA Invoke on `(-) Details` / `details-open-hit`
(`Semantics.onTap`). Action keys: `details-add-to-home`,
`details-remove-from-home`, `details-remove`, `details-close`.

1. Focus a Library game; open Details via VK_OEM_MINUS **or** UIA Invoke
   `(-) Details` / `details-open-hit` → menu with Add to Home (when not
   pinned); close with B.
2. On a Home pin: Details → Remove from Home works (or Delete still works —
   spot-check).
3. Spot-check title-pill / dock / focus, Enter / Delete, F11, menu-open
   `+` / `menu-open-hit`, Library rescans, and bare **`s`** / **`p`** /
   **`r`** / **`e`** / **`g`** / **`u`** / **`o`** / **`n`** / **`w`** /
   **`h`** / **`a`**.

### Ally M22 Global Search open smoke

`GlobalSearchSheet` + OpenSearchIntent / **Y** already exist but are
Shortcuts-only — same Ally idle-hide gap as pre-fix Menu / Details. Do not
invent new search backends, scrapers, or collections. Sheet keeps
`global-search` / `search-field` / hit keys; hint line includes
**Press X to navigate** (iisu parity) without changing navigation.

**Ally open:** idle-hide drops Shortcuts focus, so OpenSearchIntent alone
never sees harness `y`. Harness opens via WH_KEYBOARD_LL bare **Y**
(`0x59`) → `WM_HOMEDECK_OPEN_SEARCH` → Dart `openSearch` (same
`_openSearch` guards), or UIA Invoke on dock Search / `search-open-hit`
(`Semantics.onTap`). Consume the key in the LL hook to avoid double-open
with Shortcuts.

1. From Home (after idle ok): bare **Y** or SendKeys `y` → Global Search
   opens (`global-search`); type a letter or browse hits; B / Esc closes.
2. From Library: same Y opens search; activate a hit if easy.
3. Spot-check Details OEM_MINUS, Menu OEM_PLUS, title-pill / dock / focus,
   Enter / Delete, F11, and bare **`s`** / **`p`** / **`r`** / **`e`** /
   **`g`** / **`u`** / **`o`** / **`n`** / **`w`** / **`h`** / **`a`**.

### Ally M23 Notifications slide-over smoke

RT-style **Notifications** panel (title Notifications, list or empty
“No notifications”, **Clear notifications**, close with B / Esc). Clock /
battery stay as today. No Discord, no system-tray integration. Do not
invent fake scrape jobs — empty is OK; optional in-app scan/status lines
only when a real Library scan finishes.

**Ally open:** idle-hide drops Shortcuts focus, so OpenNotificationsIntent
alone never sees harness `t`. Harness opens via WH_KEYBOARD_LL bare **T**
(`VK_T` / `0x54`) → `WM_HOMEDECK_OPEN_NOTIFICATIONS` → Dart
`openNotifications` (same `_openNotifications` guards), or UIA Invoke on
StatusCluster bell / `notifications-open-hit` (`Semantics.onTap`, label
**Open notifications**). Consume the key in the LL hook to avoid
double-open with Shortcuts. Do not steal Y / OEM_PLUS / OEM_MINUS /
`s` / `p` / `r` / `e` / `g` / `u` / `o` / `n` / `w` / `h` / `a` / Delete.
Panel keys: `notifications-panel`, `notifications-clear`,
`notifications-close`.

1. From Home: bare **T** or UIA Invoke bell / `notifications-open-hit` →
   `notifications-panel` opens; Clear (if present) / B or Esc closes.
2. From Library: same open still works.
3. Spot-check Y search, Details OEM_MINUS, Menu OEM_PLUS, title-pill /
   dock / focus, Enter / Delete, F11, and bare **`s`** / **`p`** /
   **`r`** / **`e`** / **`g`** / **`u`** / **`o`** / **`n`** / **`w`** /
   **`h`** / **`a`**.

### Ally M24 Friends slide-over smoke

LT-style **Friends** panel (title Friends, empty / stub list “No friends
online”, “0 pinned” OK, close with B / Esc). ProfileCluster avatars + LT
badge stay display chrome; open is via the cluster hit / bare **F**. No
Discord, no OAuth, no real presence APIs — chrome parity only. Dock
Friends tab stays a placeholder this milestone (do not replace its body
unless trivial reuse of the same panel).

**Ally open:** idle-hide drops Shortcuts focus, so OpenFriendsIntent alone
never sees harness `f`. Harness opens via WH_KEYBOARD_LL bare **F**
(`'F'` / `0x46`) → `WM_HOMEDECK_OPEN_FRIENDS` → Dart `openFriends` (same
`_openFriends` guards), or UIA Invoke on ProfileCluster /
`friends-open-hit` (`Semantics.onTap`, label **Open friends**). Consume
the key in the LL hook to avoid double-open with Shortcuts. Do not steal
T / Y / OEM_PLUS / OEM_MINUS / `s` / `p` / `r` / `e` / `g` / `u` / `o` /
`n` / `w` / `h` / `a` / Delete. Panel keys: `friends-panel`,
`friends-close`.

1. From Home: bare **F** or UIA Invoke profile / `friends-open-hit` →
   `friends-panel` opens; B or Esc closes.
2. From Library: same open still works.
3. Spot-check T notifications, Y search, Details OEM_MINUS, Menu
   OEM_PLUS, title-pill / dock / focus, Enter / Delete, F11, and bare
   **`s`** / **`p`** / **`r`** / **`e`** / **`g`** / **`u`** / **`o`** /
   **`n`** / **`w`** / **`h`** / **`a`**.

### Ally M25 Achievements dock tab smoke

Dock **Achievements** tab is real empty chrome (title Achievements, copy
“No achievements yet”) — not Placeholder. No RetroAchievements login,
scrape, or per-game cards this milestone. Friends dock tab stays
placeholder. Keys: `achievements-tab`, `achievements-empty`.

**Ally jump (shipped):** idle-hide drops Shortcuts focus, so
GotoAchievementsIntent alone never sees harness `c`. Harness jumps via
WH_KEYBOARD_LL bare **C** (`'C'` / `0x43`) → `WM_HOMEDECK_GOTO_ACHIEVEMENTS`
→ Dart `gotoAchievements` (same `_gotoAchievements` guards as dock select).
Consume the key in the LL hook to avoid double-fire with Shortcuts. Do not
steal F / T / Y / OEM_PLUS / OEM_MINUS / `s` / `p` / `r` / `e` / `g` /
`u` / `o` / `n` / `w` / `h` / `a` / Delete. LB/RB and PageDown/PageUp still
reach the tab as today.

1. From Home: LB/RB or PageDown/PageUp to Achievements → `achievements-tab`
   / empty state visible (not Placeholder). Bare **C** jumps there.
2. LB/RB away and back still works; dock idle hide still OK.
3. Spot-check F friends, T notifications, Y search, Details OEM_MINUS, Menu
   OEM_PLUS, title-pill / dock / focus, Enter / Delete, F11, and bare
   **`s`** / **`p`** / **`r`** / **`e`** / **`g`** / **`u`** / **`o`** /
   **`n`** / **`w`** / **`h`** / **`a`**.

### Ally M26 Games dock tab smoke

Dock **Games** tab is real empty chrome (title Games, copy “No games yet” /
“Pin games from Library”) — not Placeholder. Not a second Library scanner
or grid; Library remains the real library. Friends dock tab stays
placeholder. Keys: `games-tab`, `games-empty`.

**Ally navigation (dock-only this PR):** no bare **V** /
`WM_HOMEDECK_GOTO_GAMES` hook. Reach Games via LB/RB or PageDown/PageUp
(same dock cycle as today). Do not steal C / F / T / Y / OEM_PLUS /
OEM_MINUS / `s` / `p` / `r` / `e` / `g` / `u` / `o` / `n` / `w` / `h` /
`a` / Delete.

1. From Home: LB/RB or PageDown/PageUp to Games → `games-tab` / empty state
   visible (not Placeholder).
2. Cycle away and back; dock idle hide still OK; Achievements **C** still
   works.
3. Spot-check F / T / Y / OEM_± / Enter / Delete / F11 and bare
   **`s`** / **`p`** / **`r`** / **`e`** / **`g`** / **`u`** / **`o`** /
   **`n`** / **`w`** / **`h`** / **`a`**.

### Ally M27 Friends dock tab smoke

Dock **Friends** tab is real empty chrome (title Friends, copy “No friends
online”) — not Placeholder. Keys: `friends-tab`, `friends-empty`. Shared
empty copy with the LT slide-over (`kFriendsEmptyCopy`). Keep bare **F** /
`friends-open-hit` → `friends-panel` as-is (no Discord / presence APIs).

**Ally navigation (dock-only this PR):** no new LL letter /
`WM_HOMEDECK_GOTO_FRIENDS` hook — **F** already opens the overlay. Reach
the Friends dock tab via LB/RB or PageDown/PageUp (same dock cycle as
today). Do not steal C / F / T / Y / OEM_PLUS / OEM_MINUS / `s` / `p` /
`r` / `e` / `g` / `u` / `o` / `n` / `w` / `h` / `a` / Delete. If a future
goto-tab key is added, call **`ModifierHeld`** (PascalCase) only.

1. From Home: PageDown/PageUp or LB/RB to Friends → `friends-tab` / empty
   (not Placeholder). Bare **F** still opens the slide-over panel.
2. Cycle away/back; dock idle hide still OK; Games + Achievements **C**
   still OK.
3. Spot-check T/Y/OEM_±/Enter/Delete/F11 and bare
   **`s`** / **`p`** / **`r`** / **`e`** / **`g`** / **`u`** / **`o`** /
   **`n`** / **`w`** / **`h`** / **`a`**.

### Ally M28 Esc dismiss overlays smoke

Bare **Esc** dismisses whichever overlay is open (Friends / Notifications /
Recents / Search / Menu / Details / Settings / Add / remove-confirm) the
same way as DismissOverlayIntent / B-close — even when Flutter Shortcuts
focus is gone after dock idle-hide. Close buttons stay Semantics Invokable
(`friends-close`, notifications clear/close, `recents-close`, etc.).

**Ally dismiss:** idle-hide drops Shortcuts focus, so DismissOverlayIntent
alone never sees harness Escape (M24 noted Esc/B flaky under idle-hide for
Friends close). Harness dismisses via WH_KEYBOARD_LL bare **Esc**
(`VK_ESCAPE` / `0x1B`) → `WM_HOMEDECK_DISMISS` → Dart `dismissOverlay`
(same `_dismiss` path). Always post and consume; Dart no-ops when nothing
is open. Modifier check uses **`ModifierHeld`** (PascalCase). Do not steal
F / T / Y / C / D / OEM_PLUS / OEM_MINUS / `s` / `p` / `r` / `e` / `g` /
`u` / `o` / `n` / `w` / `h` / `a` / Delete / Enter / F11 / dock tabs.

1. Open Friends (**F**); bare **Esc** closes `friends-panel` (not only
   click Close).
2. Open Notifications (**T**); Esc closes. Open Search (**Y**); Esc
   closes. Open Recents (**D**); Esc closes. Optional: Menu OEM_PLUS /
   Details OEM_MINUS then Esc.
3. Spot-check F/T/Y/C/D/OEM_±/Enter/Delete/F11/dock tabs and bare
   **`s`** / **`p`** / **`r`** / **`e`** / **`g`** / **`u`** / **`o`** /
   **`n`** / **`w`** / **`h`** / **`a`**.

### Ally M29 Recents / app drawer smoke

**Recents** slide-over / app-drawer chrome (title Recents, empty
“No recent apps” OK, close with Esc / B / `recents-close`). **B remains
Back only** — do not bind B to open the drawer. No Android / Play Games
scrapers; empty is fine (optional in-memory recent titles only when
trivial). Keys: `recents-drawer`, `recents-empty`, `recents-close`.

**Ally open:** idle-hide drops Shortcuts focus, so OpenRecentsIntent alone
never sees harness `d`. Harness opens via WH_KEYBOARD_LL bare **D**
(`'D'` / `0x44`) → `WM_HOMEDECK_OPEN_RECENTS` → Dart `openRecents` (same
`_openRecents` guards). Consume the key in the LL hook to avoid
double-open with Shortcuts. Modifier check uses **`ModifierHeld`**
(PascalCase). Ally LL hooks may use `ModifierHeld` or the lowercase alias;
prefer PascalCase. Do not steal F / T / Y / C / OEM_PLUS / OEM_MINUS / Esc /
`s` / `p` / `r` / `e` / `g` / `u` / `o` / `n` / `w` / `h` / `a` / Delete.
Esc dismiss reuses the M28 path (`WM_HOMEDECK_DISMISS`).

1. From Home: bare **D** → `recents-drawer` opens; **Esc** closes.
2. Open again; close via Close / `recents-close` if present (B / Semantics).
3. Spot-check F/T/Y/C/Esc/OEM_±/Enter/Delete/F11/dock and bare
   **`s`** / **`p`** / **`r`** / **`e`** / **`g`** / **`u`** / **`o`** /
   **`n`** / **`w`** / **`h`** / **`a`**.

### Ally M30 Empty-tab UIA labels

M25–M27 empty chrome was visually correct but Ally UIA often saw only the
tab title (`Games` / `Achievements` / `Friends`) — the empty-copy `Text`
was swallowed by the parent `Semantics` merge. Recents empty (`No recent
apps`) had the same risk.

**Fix (no new WH_KEYBOARD_LL keys):** wrap each empty-copy `Text` in
`Semantics(label: <same visible string>, excludeSemantics: true)` with
keys `games-empty` / `achievements-empty` / `friends-empty` /
`recents-empty` (`container: true` on Recents so Focus merge cannot hide
it). Dock tab roots use `explicitChildNodes: true` so the empty label is
not merged into the title-only Name. Do not invent new copy; do not touch
`ModifierHeld` / `modifierHeld`.

1. Games / Achievements / Friends tabs: empty copy visible in UIA (or
   Name contains the empty string) — not only the title.
2. Optional: Recents **D** empty copy in UIA (`No recent apps`).
3. Spot-check D/F/T/Y/C/Esc/OEM_±/Enter/Delete/F11/s/p/r/e/g/u/o/n/w/h/a.

### Ally M31 + menu Recents row

Recents drawer already ships via Ally **D** (M29). Humans without that
key path need the same drawer from Customize Home / Library **+** menu.

**Menu path (no new WH_KEYBOARD_LL keys):** `TileMenu` optional
`onRecents` → row label **Recents**, key `menu-recents`. Home and Library
wire it like Search: close menu, set `_recentsOpen` (same drawer as
`_openRecents` / bare **D**). Esc / B / `recents-close` still dismiss.
Do not regress `ModifierHeld` / `modifierHeld`. Do not edit LL hooks
unless unavoidable.

1. Open Menu (OEM_PLUS); **Recents** / `menu-recents` present; invoke →
   `recents-drawer` opens; Esc closes.
2. Bare **D** still opens Recents.
3. Spot-check F/T/Y/C/Esc/OEM_±/Enter/Delete/F11/empty UIA/s/p/r/e/g/u/o/n/w/h/a.

### Ally M32 Refresh Home menu row

iiSU Customize Home includes **Refresh Home**; HomeDeck Home `+` menu had
Reorder / New Collection / Recents / Search but no refresh. Library menu
must not show this row.

**Menu path (no new WH_KEYBOARD_LL keys):** `TileMenu` optional
`onRefreshHome` → row label **Refresh Home**, key `menu-refresh-home`.
Wire only when `_tab == HomeTab.home`: close menu, `_goToPage(0)`, and
clear `_moveMode` if set. Do not touch `ModifierHeld` /
`homedeck_win32.cpp`.

1. Home page > 0 if possible; OEM_PLUS → **Refresh Home** /
   `menu-refresh-home` → lands page 0 (title-pill dots / page).
2. Library menu: no Refresh Home row.
3. Spot-check menu Recents/D, F/T/Y/C/Esc/OEM_±/Enter/Delete/F11/s/p/r/e/g/u/o/n/w/h/a.

### Ally M33 Widgets menu row

iiSU Customize Home lists **Widgets** first; HomeDeck Home `+` menu had
Refresh / Reorder / Recents / Search but no Widgets. Library menu must not
show this row. Empty panel chrome only — do not invent music/theme packs or
scrape widgets.

**Menu path (no new WH_KEYBOARD_LL keys):** `TileMenu` optional
`onWidgets` → row label **Widgets**, key `menu-widgets`. Wire only when
`_tab == HomeTab.home`: close menu, set `_widgetsOpen`. Panel keys:
`widgets-panel`, `widgets-empty`, `widgets-close`. Empty copy
**No widgets yet** uses M30 Semantics (`label` + `excludeSemantics` +
`container: true`). Esc / B / Close dismiss via the M28 path. Do not touch
`ModifierHeld` / `homedeck_win32.cpp`.

1. Home: OEM_PLUS → **Widgets** / `menu-widgets` → `widgets-panel` /
   empty UIA; Esc closes.
2. Library menu: no Widgets row.
3. Spot-check Refresh Home, Recents/D, F/T/Y/C/Esc/OEM_±/Enter/Delete/F11/s/p/r/e/g/u/o/n/w/h/a.

### Ally M34 Widgets Now Playing row

M33 shipped empty Widgets chrome (`widgets-empty` / “No widgets yet”).
iiSU’s music widget is the first real entry: when the panel lists **Now
playing**, omit the empty-only copy. Library menu still has no Widgets
row. No new WH_KEYBOARD_LL keys; do not invent theme packs, scrapers, or
extra widgets. Do not touch ModifierHeld / `homedeck_win32.cpp`.

**Panel path:** `WidgetsPanel` optional `onNowPlaying` → row label **Now
playing**, key `widgets-now-playing`. Wire from Home: onTap → `onClose` +
`_goToPage(0)` + `_focusId(nowPlayingId)` (`__homedeck_nowplaying__`).
Esc / B / Close still dismiss via the M28 path.

1. Home: OEM_PLUS → Widgets / `menu-widgets` → `widgets-panel` shows
   **Now playing** / `widgets-now-playing` (no empty-only “No widgets
   yet”); invoke → page 0 + Now playing focused; Esc closes if still open.
2. Library menu: no Widgets row.
3. Spot-check Refresh Home, Recents/D, F/T/Y/C/Esc/OEM_±/Enter/Delete/F11/s/p/r/e/g/u/o/n/w/h/a.

### Ally M35 Wi-Fi / Bluetooth menu rows

iiSU Customize Home left rail has Settings, Wi-Fi, Bluetooth; HomeDeck Home
and Library `+` menus had Settings / Exit only. Do not invent in-app Wi-Fi
or Bluetooth UIs — open the matching Windows Settings page.

**Menu path (no new WH_KEYBOARD_LL keys):** `TileMenu` optional `onWifi` /
`onBluetooth` → labels **Wi-Fi** / **Bluetooth**, keys `menu-wifi` /
`menu-bluetooth`. Place after Settings (before Exit). Wire from Home and
Library: close menu, launch via existing ShellExecute path
(`WindowsNativeBridge.launch` / `WindowsShell.open`):
- Wi-Fi → `ms-settings:network-wifi`
- Bluetooth → `ms-settings:bluetooth`
Non-Windows / tests: no-op (or override `HomeScreen.openSystemSettingsUri`).
Do not touch `ModifierHeld` / `homedeck_win32.cpp`.

1. Home OEM_PLUS → **Wi-Fi** / `menu-wifi` → Windows Settings Wi-Fi (or
   Settings opens); **Bluetooth** / `menu-bluetooth` → Bluetooth settings.
   Menu closes.
2. Library menu: same two rows work.
3. Spot-check Widgets/Now playing, Refresh Home, Recents/D,
   F/T/Y/C/Esc/OEM_±/Enter/Delete/F11/s/p/r/e/g/u/o/n/w/h/a.

### Ally M36 Manage Library menu row

iiSU Customize Platforms (Library + menu) lists Manage Library → Settings;
HomeDeck Library + menu still only had rescans + Settings. Do not invent a
second library manager UI or scrapers.

**Menu path (no new WH_KEYBOARD_LL keys):** `TileMenu` optional
`onManageLibrary` → label **Manage Library**, key `menu-manage-library`.
Place after Settings (before Wi-Fi). Wire only when on Library tab
(`_tab == HomeTab.allApps`): close menu, open `_settingsOpen` (same path as
Settings / `onSettings`). Home menu does not show this row. Do not touch
`ModifierHeld` / `homedeck_win32.cpp`.

1. Library OEM_PLUS → **Manage Library** / `menu-manage-library` → Settings
   opens; Esc/Close dismisses.
2. Home menu: no Manage Library row.
3. Spot-check Wi-Fi/Bluetooth, Widgets/Now playing, Refresh Home, Recents/D,
   F/T/Y/C/Esc/OEM_±/Enter/Delete/F11/s/p/r/e/g/u/o/n/w/h/a.

### Ally M37 Customize Platforms menu title

iiSU Library + menu is titled **Customize Platforms**; HomeDeck still used
the focused tile/folder `_selectedTitle` on Library. Home stays
**Customize Home**. No new menu rows. No new WH_KEYBOARD_LL keys.

**Title path (no new keys):** `home_screen` TileMenu `title:` — Home →
`Customize Home`; Library (`HomeTab.allApps`, root or inside a folder) →
`Customize Platforms`; other tabs keep existing `_selectedTitle` (or omit
menu). Do not touch `ModifierHeld` / `homedeck_win32.cpp`.

1. Library OEM_PLUS → menu title **Customize Platforms**; Manage Library
   still present.
2. Home OEM_PLUS → still **Customize Home** (not Customize Platforms).
3. Spot-check Manage Library, Wi-Fi/Bluetooth, Widgets/Now playing, Refresh
   Home, Recents/D, F/T/Y/C/Esc/OEM_±/Enter/Delete/F11/s/p/r/e/g/u/o/n/w/h/a.

### Ally M38 Reorder consoles menu row

iiSU Customize Platforms (Library + menu) lists **Reorder consoles**;
HomeDeck Library + had Manage Library + title but no folder reorder.
Home menu must not show Reorder consoles. Inside a Library folder, omit
the row. Do not invent scrapers or Add Console.

**Menu path (no new WH_KEYBOARD_LL keys):** `TileMenu` optional
`onReorderConsoles` → label **Reorder consoles**, key
`menu-reorder-consoles`. Wire when Library (`_tab == HomeTab.allApps`),
including inside a folder: close menu, clear `_folderTitle` if needed,
set `_moveMode` (same feel as Home Reorder home). D-pad / arrows swap
adjacent platform folder tiles via `LibraryController.swapLibraryFolders`;
persist `consoleFolderOrder` / `storeFolderOrder` in `library.json`.
Esc / B / overlay dismiss / A exits move mode. Do not touch
`modifierHeld` / `homedeck_win32.cpp`.

**Ally @e64d572 fail-fix:** Reorder entered / Esc exited, but VK_RIGHT
left both folder-order lists empty. Causes: (1) arrows only via
Shortcuts — idle-hide can drop focus so SendKeys never nudge; also
HardwareKeyboard+Shortcuts double-invoked when both fired. Fix: arrows
handled only in `_onHardwareKey` (Dart-only, same path as PageUp/
Delete; removed from Shortcuts). (2) Ally libraries often have one
Native console folder while Steam/Epic/Xbox appear under By-app —
swap no-ops; fix: entering Reorder consoles auto-switches to
`LibraryGroupMode.store` when console sections < 2 and store
sections ≥ 2.

**Ally @1c87412 re-FAIL:** Dart-only HardwareKeyboard still left
`storeFolderOrder` / `consoleFolderOrder` empty — Ally SendKeys arrows
land on the Flutter view child and never reach Flutter (same class as
Esc / OEM_PLUS). Fix2: WH_KEYBOARD_LL bare VK_LEFT/UP/RIGHT/DOWN posts
`WM_HOMEDECK_NUDGE` → MethodChannel `nudge` → `_onDirection` (consume;
do not touch `modifierHeld`). Also always refocus first folder on
entering Reorder consoles; `_nudgeLibraryFolder` heals non-folder
focus so the first VK_RIGHT still swaps.

**Ally @f6714bf re-FAIL:** `reorder_consoles_row` — Reorder consoles
missing on Library Customize Platforms. Cause: row was wired only when
`!_insideFolder`, but Ally often has a folder open (title still
Customize Platforms) so the row was null; move_mode/arrow_swap/esc_exit
skipped. Fix3: wire on all Library; invoking clears `_folderTitle` and
enters move mode. Also expose TileMenu row `Semantics.identifier` for
UIA AutomationId. Merge M40 Add Console; no new WH_KEYBOARD_LL keys.

**Ally @8873c5e / libFinger:** row restore alone still left both folder
orders empty after VK_RIGHT×4 when the library had &lt;2 By-app folders
(swap no-op; nudge reached Dart). Fix4: entering Reorder consoles calls
`ensureSwappableStoreFolders` (Steam/Epic/Xbox URI placeholders until
By-app ≥2), then preferStore + LL nudge; `_commit` flushes
`library.json` via `saveSync` so Ally libFinger sees `storeFolderOrder`
immediately after VK_RIGHT. Do not touch `modifierHeld`.

1. Library OEM_PLUS (root or inside folder) → **Reorder consoles** /
   `menu-reorder-consoles` → move mode at Library root; **keyboard
   arrows** (Ally SendKeys VK_*) swap two folders; `storeFolderOrder`
   or `consoleFolderOrder` non-empty and changed; Esc exits.
2. Home menu: no Reorder consoles; Reorder home still present.
3. Spot-check Customize Platforms title, Add Console, Manage Library,
   Wi-Fi/Bluetooth, Widgets/Now playing, Refresh Home, Recents/D,
   F/T/Y/C/Esc/OEM_±/Enter/Delete/F11/s/p/r/e/g/u/o/n/w/h/a.

### Ally M39 Rescan all menu row

iiSU Customize Platforms lists **Scrape all consoles**; HomeDeck already
has per-store Rescan rows but no one-shot all. Library `+` gains
**Rescan all** (`menu-rescan-all`). Home menu must not show this row.
No new discoverers/scrapers. No new WH_KEYBOARD_LL keys.

**Menu path (no new WH_KEYBOARD_LL keys):** `TileMenu` optional
`onRescanAll` → label **Rescan all**, key `menu-rescan-all`. Wire
Library-only (`_tab == HomeTab.allApps`): close menu, `unawaited`
sequential `_scanSteamLibrary` → `_scanStartMenu` → `_scanRomFolder`
→ `_scanEpicLibrary` → `_scanGogLibrary` → `_scanUbisoftLibrary` →
`_scanEaLibrary` → `_scanBattlenetLibrary` → `_scanXboxLibrary`
(same helpers as individual Rescan rows / harness s/p/r/e/g/u/o/n/w).
Best-effort: one store failure must not abort the batch. Rely on
existing per-store scan busy/message feedback. Do not touch
`modifierHeld` / `homedeck_win32.cpp`.

1. Library OEM_PLUS → **Rescan all** / `menu-rescan-all` → menu closes;
   scans kick off (no crash); individual Rescan rows still present.
2. Home menu: no Rescan all.
3. Spot-check Reorder consoles, Customize Platforms, Manage Library,
   Wi-Fi/Bluetooth, Widgets/Now playing, Refresh Home, Recents/D,
   F/T/Y/C/Esc/OEM_±/Enter/Delete/F11/s/p/r/e/g/u/o/n/w/h/a.

### Ally M40 Add Console menu row

iiSU Customize Platforms lists **Add Console**; HomeDeck Library + still
only had generic Add game. Library `+` gains **Add Console**
(`menu-add-console`). Home menu must not show this row. Do not invent
new console types, scrapers, or folder creators. No new WH_KEYBOARD_LL
keys.

**Menu path (no new WH_KEYBOARD_LL keys):** `TileMenu` optional
`onAddConsole` → label **Add Console**, key `menu-add-console`. Wire
Library-only (`_tab == HomeTab.allApps`): close menu and open the
existing Add game sheet (same `_addOpen = true` path as Add game /
`onAddGame`). Place near top of Library actions (before rescans). Do
not touch `modifierHeld` / `homedeck_win32.cpp`.

1. Library OEM_PLUS → **Add Console** / `menu-add-console` → Add sheet
   opens; Esc/Close dismisses.
2. Home menu: no Add Console; Add game still present.
3. Spot-check Rescan all, Reorder consoles, Customize Platforms, Manage
   Library, Wi-Fi/Bluetooth, Widgets/Now playing, Refresh Home,
   Recents/D, F/T/Y/C/Esc/OEM_±/Enter/Delete/F11/s/p/r/e/g/u/o/n/w/h/a.

### Ally M41 Hide empty platforms menu row

iiSU Customize Consoles has **Hide Empty Consoles**; HomeDeck Library
had no toggle for empty store/console folders. Library `+` gains
**Hide empty platforms** (`menu-hide-empty-platforms`). Home menu must
not show this row. No new WH_KEYBOARD_LL keys.

**Preference:** Persist `hideEmptyPlatforms` on `HomeDeckState` /
`library.json`. **Default `true`** so today's non-empty-only Library
root stays the default (override of an earlier draft that said false).
When on, omit store/console root folders with zero games. When off,
only reveal empty folders that already appear in `consoleFolderOrder` /
`storeFolderOrder` (tracked after reorder or after the last game leaves
a folder) — do **not** emit every `ConsoleSystem` / store enum label.
Removing the last game in a folder appends its title to the matching
order list so toggle-off can restore it. Empty folders reappear when
the toggle is off or when they gain games. Fixed 5×3 folder grid stays
sane (no 21-folder flood).

**Menu path (no new WH_KEYBOARD_LL keys):** `TileMenu` optional
`onHideEmptyPlatforms` + `hideEmptyPlatforms` checkmark → label
**Hide empty platforms**, key `menu-hide-empty-platforms`. Place near
Reorder consoles / Manage Library. Wire Library-only
(`_tab == HomeTab.allApps`): close menu, toggle
`LibraryController.setHideEmptyPlatforms`. Do not touch
`modifierHeld` / `homedeck_win32.cpp`.

1. Library OEM_PLUS → **Hide empty platforms** /
   `menu-hide-empty-platforms` → empty folders disappear (or stay
   absent); toggle again restores tracked empties; preference survives
   restart if easy to check.
2. Home menu: no Hide empty platforms row.
3. Spot-check Add Console, Rescan all, Reorder consoles, Customize
   Platforms, Manage Library, Wi-Fi/Bluetooth, Widgets/Now playing,
   Refresh Home, Recents/D, F/T/Y/C/Esc/OEM_±/Enter/Delete/F11, and
   `s`…`a`.

### Ally M42 Dynamic Borders menu row

iiSU Customize Platforms lists **Dynamic Borders** after Manage Library;
HomeDeck Library + had Hide empty / Manage Library but no borders row.
Library `+` gains **Dynamic Borders** (`menu-dynamic-borders`). Home
menu must not show this row. No new WH_KEYBOARD_LL keys. Do not invent
full iiSU artwork framing, gradients, or third-party theme packs.

**Preference:** Optional stub `dynamicBorders` on `HomeDeckState` /
`library.json` (default `false`). Panel toggle persists the bool; no
chrome/artwork wiring yet.

**Menu path (no new WH_KEYBOARD_LL keys):** `TileMenu` optional
`onDynamicBorders` → label **Dynamic Borders**, key
`menu-dynamic-borders`. Place near Hide empty platforms / Manage
Library. Wire Library-only (`_tab == HomeTab.allApps`): close menu,
open `_dynamicBordersOpen` Widgets-style panel. Panel keys:
`dynamic-borders-panel`, `dynamic-borders-help`,
`dynamic-borders-toggle`, `dynamic-borders-close`. Esc / B / Close
dismiss via the M28 path. Do not touch `modifierHeld` /
`homedeck_win32.cpp`.

1. Library OEM_PLUS → **Dynamic Borders** / `menu-dynamic-borders` →
   panel opens; Esc/Close dismisses.
2. Home menu: no Dynamic Borders row.
3. Spot-check Hide empty platforms, Add Console, Rescan all, Reorder
   consoles, Customize Platforms, Manage Library, Wi-Fi/Bluetooth,
   Widgets/Now playing, Refresh Home, Recents/D,
   F/T/Y/C/Esc/OEM_±/Enter/Delete/F11, and `s`…`a`.

### Ally M43 Manage Media menu row

iiSU Customize Platforms lists **Manage Media** after Dynamic Borders;
HomeDeck Library + had Dynamic Borders / Manage Library but no media
row. Library `+` gains **Manage Media** (`menu-manage-media`). Home
menu must not show this row. No new WH_KEYBOARD_LL keys. Do not scrape,
call the network, or store third-party API keys. No artwork replace.

**Preference:** Optional stub `manageMediaHints` on `HomeDeckState` /
`library.json` (default `false`). Panel toggle persists the bool; no
hint chrome on tiles yet.

**Menu path (no new WH_KEYBOARD_LL keys):** `TileMenu` optional
`onManageMedia` → label **Manage Media**, key `menu-manage-media`.
Place after Dynamic Borders (near Manage Library). Wire Library-only
(`_tab == HomeTab.allApps`): close menu, open `_manageMediaOpen`
Widgets-style panel. Panel keys: `manage-media-panel`,
`manage-media-help`, `manage-media-toggle`, `manage-media-close`.
Help copy covers artwork sources, missing art, and replace. Esc / B /
Close dismiss via the M28 path. Do not touch `modifierHeld` /
`homedeck_win32.cpp`.

1. Library OEM_PLUS → **Manage Media** / `menu-manage-media` → panel
   opens; Esc/Close dismisses.
2. Home menu: no Manage Media row.
3. Spot-check Dynamic Borders, Hide empty platforms, Add Console,
   Rescan all, Reorder consoles, Customize Platforms, Manage Library,
   Wi-Fi/Bluetooth, Widgets/Now playing, Refresh Home, Recents/D,
   F/T/Y/C/Esc/OEM_±/Enter/Delete/F11, and `s`…`a`.

### Ally M44 Theme editor menu row

iiSU Theme editor is the clear next Customize chrome after Manage Media;
HomeDeck has Settings but no Theme editor row/panel. Home and Library
`+` menus gain **Theme editor** (`menu-theme-editor`). No new
WH_KEYBOARD_LL keys. Do not invent full theme packs, trademarked Wii
themes, or asset downloads.

**Preference:** Optional stub `themeEditorHints` on `HomeDeckState` /
`library.json` (default `false`). Panel toggle persists the bool; no
light/dark chrome or appearance wiring yet.

**Menu path (no new WH_KEYBOARD_LL keys):** `TileMenu` optional
`onThemeEditor` → label **Theme editor**, key `menu-theme-editor`.
Place near Settings / Manage Library. Wire Home + Library
(`_tab == HomeTab.home || _tab == HomeTab.allApps`): close menu, open
`_themeEditorOpen` Widgets-style panel. Panel keys:
`theme-editor-panel`, `theme-editor-help`,
`theme-editor-hints-toggle`, `theme-editor-close`. Esc / B / Close
dismiss via the M28 path. Do not touch `modifierHeld` /
`homedeck_win32.cpp`.

1. Home OEM_PLUS → **Theme editor** / `menu-theme-editor` → panel;
   Esc/Close.
2. Library OEM_PLUS → same row/panel.
3. Spot-check Manage Media, Dynamic Borders, Hide empty,
   Add Console, Rescan all, Reorder consoles, Customize
   Platforms/Home, Manage Library, Wi-Fi/Bluetooth, Widgets/Now
   playing, Refresh Home, Recents/D, F/T/Y/C/Esc/OEM_±/Enter/Delete/F11,
   `s`…`a`.

### Ally M45 Layout selection menu row

iiSU Layout selection is the clear next Customize chrome after Theme
editor; HomeDeck has no Layout selection row. Home and Library `+`
menus gain **Layout selection** (`menu-layout-selection`). No new
WH_KEYBOARD_LL keys. Do not invent carousel/XMB rendering.

**Preference:** Optional stub `layoutSelection` on `HomeDeckState` /
`library.json` (default `standard`). Selecting Standard / Carousel /
XMB persists the string; no Home layout engine change.

**Menu path (no new WH_KEYBOARD_LL keys):** `TileMenu` optional
`onLayoutSelection` → label **Layout selection**, key
`menu-layout-selection`. Place near Theme editor / Settings. Wire
Home + Library (`_tab == HomeTab.home || _tab == HomeTab.allApps`):
close menu, open `_layoutSelectionOpen` Widgets-style panel. Panel
keys: `layout-selection-panel`, `layout-selection-help`,
`layout-selection-standard`, `layout-selection-carousel`,
`layout-selection-xmb`, `layout-selection-close`. Esc / B / Close
dismiss via the M28 path. Do not touch `modifierHeld` /
`homedeck_win32.cpp`.

1. Home OEM_PLUS → **Layout selection** / `menu-layout-selection` →
   panel; Esc/Close.
2. Library OEM_PLUS → same.
3. Spot-check Theme editor, Manage Media, Dynamic Borders,
   Hide empty, Add Console, Rescan all, Reorder, Customize, Manage
   Library, Wi-Fi/BT, Widgets/NP, Refresh, Recents/D,
   F/T/Y/C/Esc/OEM_±/Enter/Delete/F11, `s`…`a`.

### Ally M46 Font selection menu row

iiSU Appearance lists Font after Theme Style / Home Layout; HomeDeck
has Theme editor but no Font selection row. Home and Library `+`
menus gain **Font selection** (`menu-font-selection`). No new
WH_KEYBOARD_LL keys. Do not invent custom font loading or asset packs.
Selecting a row does not change real app typography.

**Preference:** Optional stub `fontSelection` on `HomeDeckState` /
`library.json` (default `system`). Selecting System / Cal Sans /
Rounded persists `system` / `cal-sans` / `rounded`; unknown values
normalize to `system`.

**Menu path (no new WH_KEYBOARD_LL keys):** `TileMenu` optional
`onFontSelection` → label **Font selection**, key
`menu-font-selection`. Place after Theme editor (near Settings).
Wire Home + Library (`_tab == HomeTab.home || _tab == HomeTab.allApps`):
close menu, open `_fontSelectionOpen` Widgets-style panel. Panel
keys: `font-selection-panel`, `font-selection-help`,
`font-selection-system`, `font-selection-cal-sans`,
`font-selection-rounded`, `font-selection-close`. Esc / B / Close
dismiss via the M28 path. Do not touch `modifierHeld` /
`homedeck_win32.cpp`.

1. Home OEM_PLUS → **Font selection** / `menu-font-selection` →
   panel; Esc/Close.
2. Library OEM_PLUS → same.
3. Spot-check Layout selection (if on tip), Theme editor, Manage
   Media, Dynamic Borders, Hide empty, Add Console, Rescan all,
   Reorder, Customize, Manage Library, Wi-Fi/BT, Widgets/NP, Refresh,
   Recents/D, F/T/Y/C/Esc/OEM_±/Enter/Delete/F11, `s`…`a`.

### Ally M47 Glass blur menu row

iiSU Appearance lists Glass blur after Theme Style / Font; HomeDeck has
Theme editor, Layout selection, Font selection (when present) but no
Glass blur row. Home and Library `+` menus gain **Glass blur**
(`menu-glass-blur`). No new WH_KEYBOARD_LL keys. Do not invent real
backdrop blur, Skia shaders, or theme packs.

**Preference:** Optional stub `glassBlur` on `HomeDeckState` /
`library.json` (default `true`). Panel on/off toggle persists the bool;
no frosted chrome yet.

**Menu path (no new WH_KEYBOARD_LL keys):** `TileMenu` optional
`onGlassBlur` → label **Glass blur**, key `menu-glass-blur`. Place near
Font selection / Theme editor / Layout selection / Settings. Wire Home +
Library (`_tab == HomeTab.home || _tab == HomeTab.allApps`): close menu,
open `_glassBlurOpen` Widgets-style panel. Panel keys:
`glass-blur-panel`, `glass-blur-help`, `glass-blur-toggle`,
`glass-blur-close`. Esc / B / Close dismiss via the M28 path. Do not
touch `modifierHeld` / `homedeck_win32.cpp`.

1. Home OEM_PLUS → **Glass blur** / `menu-glass-blur` → panel;
   Esc/Close.
2. Library OEM_PLUS → same.
3. Spot-check Font selection (if on tip), Layout selection, Theme
   editor, Manage Media, Dynamic Borders, Hide empty, Add Console,
   Rescan all, Reorder, Customize, Manage Library, Wi-Fi/BT,
   Widgets/NP, Refresh, Recents/D, F/T/Y/C/Esc/OEM_±/Enter/Delete/F11,
   `s`…`a`.

### Ally M48 Selection gradient menu row

iiSU Appearance lists Custom selection gradient after Theme Style /
Font / Glass blur; HomeDeck has those stubs but no Selection gradient
row. Home and Library `+` menus gain **Selection gradient**
(`menu-selection-gradient`). No new WH_KEYBOARD_LL keys. Do not invent
real cyan-to-purple focus rings, shaders, or theme packs.

**Preference:** Optional stub `selectionGradient` on `HomeDeckState` /
`library.json` (default `false`). Panel on/off toggle persists the
bool; no focus-ring or shader wiring yet.

**Menu path (no new WH_KEYBOARD_LL keys):** `TileMenu` optional
`onSelectionGradient` → label **Selection gradient**, key
`menu-selection-gradient`. Place after Font selection (near Theme
editor / Layout selection / Settings). Wire Home + Library
(`_tab == HomeTab.home || _tab == HomeTab.allApps`): close menu, open
`_selectionGradientOpen` Widgets-style panel. Panel keys:
`selection-gradient-panel`, `selection-gradient-help`,
`selection-gradient-toggle`, `selection-gradient-close`. Esc / B /
Close dismiss via the M28 path. Do not touch `modifierHeld` /
`homedeck_win32.cpp`.

1. Home OEM_PLUS → **Selection gradient** / `menu-selection-gradient`
   → panel; Esc/Close.
2. Library OEM_PLUS → same.
3. Spot-check Glass blur (if on tip), Font selection, Layout
   selection, Theme editor, Manage Media, Dynamic Borders, Hide
   empty, Add Console, Rescan all, Reorder, Customize, Manage
   Library, Wi-Fi/BT, Widgets/NP, Refresh, Recents/D,
   F/T/Y/C/Esc/OEM_±/Enter/Delete/F11, `s`…`a`.

### Ally M49 Heroes menu row

iiSU Appearance lists Heroes after Theme / Font / Glass / Selection
gradient; HomeDeck has those stubs but no Heroes row. Home and Library
`+` menus gain **Heroes** (`menu-heroes`). No new WH_KEYBOARD_LL keys.
Do not invent full-bleed hero art, scrapers, or network.

**Preference:** Optional stub `heroesEnabled` on `HomeDeckState` /
`library.json` (default `false` — matches iiSU Home heroes off). Panel
on/off toggle persists the bool; no hero chrome yet.

**Menu path (no new WH_KEYBOARD_LL keys):** `TileMenu` optional
`onHeroes` → label **Heroes**, key `menu-heroes`. Place near Selection
gradient / Glass blur / Settings. Wire Home + Library
(`_tab == HomeTab.home || _tab == HomeTab.allApps`): close menu, open
`_heroesOpen` Widgets-style panel. Panel keys: `heroes-panel`,
`heroes-help`, `heroes-toggle`, `heroes-close`. Esc / B / Close dismiss
via the M28 path. Do not touch `modifierHeld` / `homedeck_win32.cpp`.

1. Home OEM_PLUS → **Heroes** / `menu-heroes` → panel; Esc/Close.
2. Library OEM_PLUS → same.
3. Spot-check Selection gradient (if on tip), Glass blur, Font
   selection, Layout selection, Theme editor, Manage Media, Dynamic
   Borders, Hide empty, Add Console, Rescan all, Reorder, Customize,
   Manage Library, Wi-Fi/BT, Widgets/NP, Refresh, Recents/D,
   F/T/Y/C/Esc/OEM_±/Enter/Delete/F11, `s`…`a`.

### Ally M50 Platform icons menu row

iiSU Appearance lists Dark-mode platform icons after Heroes; HomeDeck
has Heroes stub (or Selection gradient on tip) but no Platform icons
row. Home and Library `+` menus gain **Platform icons**
(`menu-platform-icons`). No new WH_KEYBOARD_LL keys. Do not invent
icon packs, scrapers, or theme downloads.

**Preference:** Optional stub `darkModePlatformIcons` on
`HomeDeckState` / `library.json` (default `true` — matches iiSU
Appearance). Panel on/off toggle persists the bool; no icon chrome yet.

**Menu path (no new WH_KEYBOARD_LL keys):** `TileMenu` optional
`onPlatformIcons` → label **Platform icons**, key
`menu-platform-icons`. Place near Heroes / Selection gradient /
Settings. Wire Home + Library
(`_tab == HomeTab.home || _tab == HomeTab.allApps`): close menu, open
`_platformIconsOpen` Widgets-style panel. Panel keys:
`platform-icons-panel`, `platform-icons-help`,
`platform-icons-toggle`, `platform-icons-close`. Esc / B / Close
dismiss via the M28 path. Do not touch `modifierHeld` /
`homedeck_win32.cpp`.

1. Home OEM_PLUS → **Platform icons** / `menu-platform-icons` →
   panel; Esc/Close.
2. Library OEM_PLUS → same.
3. Spot-check Heroes, Selection gradient, Glass blur,
   Font selection, Layout selection, Theme editor, Manage Media,
   Dynamic Borders, Hide empty, Add Console, Rescan all, Reorder,
   Customize, Manage Library, Wi-Fi/BT, Widgets/NP, Refresh,
   Recents/D, F/T/Y/C/Esc/OEM_±/Enter/Delete/F11, `s`…`a`.

### Ally M51 Background opacity menu row

iiSU Appearance lists Background opacity after Heroes / Platform icons;
HomeDeck has those stubs but no Background opacity row. Home and Library
`+` menus gain **Background opacity** (`menu-background-opacity`). No
new WH_KEYBOARD_LL keys. Do not invent real wallpaper opacity rendering.

**Preference:** Optional stub `backgroundOpacity` int 0–100 on
`HomeDeckState` / `library.json` (default `25` — matches iiSU
Appearance). Panel labeled stub values (0 / 25 / 50 / 75 / 100) persist
the int; no wallpaper dimming yet.

**Menu path (no new WH_KEYBOARD_LL keys):** `TileMenu` optional
`onBackgroundOpacity` → label **Background opacity**, key
`menu-background-opacity`. Place near Platform icons / Heroes /
Settings. Wire Home + Library (`_tab == HomeTab.home ||
_tab == HomeTab.allApps`): close menu, open `_backgroundOpacityOpen`
Widgets-style panel. Panel keys: `background-opacity-panel`,
`background-opacity-help`, `background-opacity-{0,25,50,75,100}`,
`background-opacity-close`. Esc / B / Close dismiss via the M28 path.
Do not touch `modifierHeld` / `homedeck_win32.cpp`.

1. Home OEM_PLUS → **Background opacity** / `menu-background-opacity`
   → panel; Esc/Close.
2. Library OEM_PLUS → same.
3. Spot-check Platform icons, Heroes, Selection gradient,
   Glass blur, Font selection, Layout selection, Theme editor, Manage
   Media, Dynamic Borders, Hide empty, Add Console, Rescan all,
   Reorder, Customize, Manage Library, Wi-Fi/BT, Widgets/NP, Refresh,
   Recents/D, F/T/Y/C/Esc/OEM_±/Enter/Delete/F11, `s`…`a`.

### Ally M53 Menu chrome soft-miss / FG resilience

Ally repeatedly soft-failed Home OEM_PLUS → **Customize Home** and Library
OEM_PLUS → **Manage Library** / **Customize Platforms** (and related bare
**H** pin) while primary Appearance rows still PASS. Brief non-elevated FG
steals (ToddlerDesk) drop `IsOurForeground()` so WH_KEYBOARD_LL never posts
`WM_HOMEDECK_OPEN_MENU` / pin — false “menu never opens”. Elevated
AsHotplugCtrl FG remains owner-side: product only soft-reclaims its own
HWND (`BringHomeDeckToForeground` / Dart `bringToForeground`); do not kill
or disable elevated stealers.

**Product (prefer Dart; minimal win32 reclaim):**
- Soft reclaim before the FG gate for bare VK_OEM_PLUS / VK_ADD / **H**.
- `HandleOpenMenuKey` reclaims before MethodChannel `openMenu`.
- Dart `_openMenu` (OEM_PLUS / OpenMenuIntent / Start / `menu-open-hit`)
  calls `bringToForeground`, sets `_menuOpen`, and re-asserts across one
  frame + ~48 ms; closes bump `_menuOpenEpoch` so retries cannot reopen
  after Esc / row navigation. Double-open stays open (no toggle-close).
- No new Appearance stubs; no new WH_KEYBOARD_LL keys; prefer not changing
  `ModifierHeld` beyond existing soft-reclaim call sites.

1. Home OEM_PLUS → Customize Home opens reliably; Esc/Close.
2. Library OEM_PLUS → Manage Library (or Customize Platforms as titled)
   opens reliably; Esc/Close.
3. Spot-check Empty Home CTA (if zero pins), Background opacity, Platform
   icons, Heroes, Selection gradient, Glass blur, Font, Layout, Theme,
   Manage Media, Dynamic Borders, Hide empty, Add Console, Rescan,
   Reorder, Widgets/NP, Refresh, Recents/D, F/T/Y/C/Esc/OEM_±/Enter/
   Delete/F11, `s`…`a`; note soft FG only if AsHotplugCtrl elevated
   (BLOCKED owner-side, not product FAIL).

### Ally M52 Empty Home first-run path

Fresh / zero-pin Home used to show a silent black empty-slot grid (plus
Now Playing) with no visible first-run help — HomeDeck looked blank and
unusable. Appearance stubs (Heroes / Platform icons / etc.) do not fix
blank Home.

**Empty chrome (no new WH_KEYBOARD_LL keys):** when
`HomeLayout.lastOccupiedIndex < 0`, Home tab body is `HomeEmptyView`
instead of `HomePagedView`. Keys: `home-empty`, `home-empty-copy`,
`home-empty-cta`. Copy: “No games pinned yet” / “Open Library to add or
pin a game”. Primary CTA **Open Library** selects the existing Library
dock tab (`HomeTab.allApps`) — same path as `tab-allApps`. M30
Semantics: empty copy wrapped with `label` + `excludeSemantics`; root
uses `explicitChildNodes: true`. Page dots hide while empty. After at
least one pin, empty chrome is gone and the paged grid returns. Do not
invent scrapers, Game Pass tabs, Square/Wide themes, or trademarked
chrome. Prefer not touching `modifierHeld` / `homedeck_win32.cpp`.

1. Fresh/empty Home → `home-empty` / CTA visible; **Open Library** →
   Library dock (`dock-allApps`).
2. After adding/scanning at least one game and pinning (or fixture),
   empty state gone; Now Playing + pins return.
3. Spot-check dock Library, OEM_PLUS Settings, Esc/B, Enter launch if a
   pin exists, F11; plus Background opacity, Platform icons, Heroes,
   Selection gradient, Glass blur, Font selection, Layout selection,
   Theme editor, Manage Media, Dynamic Borders, Hide empty, Add
   Console, Rescan all, Reorder, Customize, Manage Library, Wi-Fi/BT,
   Widgets/NP, Refresh, Recents/D, F/T/Y/C/Esc/OEM_±/Enter/Delete/F11,
   `s`…`a`.

### Ally M54 Empty Library first-run path

Empty Home → **Open Library** used to land on a muted “Library is empty.
Add a game from Menu.” line with no CTA — another dead screen after M52.
Appearance stubs / Game Pass tabs do not fix blank Library.

**Empty chrome (no new WH_KEYBOARD_LL keys):** when `controller.apps` is
empty at Library root, body is `LibraryEmptyView` instead of folder
chips/grid. Keys: `library-empty`, `library-empty-copy`,
`library-empty-cta`, `library-empty-rescan`. Copy: “No games in Library
yet” / “Add a game or rescan Steam and other stores”. Primary CTA
**Add game** → existing Add sheet (`_addOpen`, same as menu Add game /
Add Console — not Windows OFN one-shot). Secondary **Rescan all** →
existing `_rescanAllLibraries` (same as menu Rescan all). M30
Semantics: empty copy wrapped with `label` + `excludeSemantics`; root
uses `explicitChildNodes: true`. After at least one library record,
empty chrome is gone and folders/Add tile return. Completes the
first-run loop with M52 Empty Home. Prefer Dart only; do not touch
`modifierHeld` / `homedeck_win32.cpp`. No Appearance stubs; no
Scarlett / Game Pass themes.

1. Zero-record Library → `library-empty` / CTA visible; **Add game**
   opens Add sheet / **Rescan all** starts existing rescan path.
2. After at least one library record (add/scan/fixture), empty chrome
   gone; `library-folders` returns.
3. Spot-check Empty Home CTA (zero pins), Customize Home / Manage
   Library OEM_PLUS, Background opacity, Platform icons, Heroes,
   Selection gradient, Glass blur, Font, Layout, Theme, Manage Media,
   Dynamic Borders, Hide empty, Add Console, Rescan, Reorder,
   Widgets/NP, Refresh, Recents/D, F/T/Y/C/Esc/OEM_±/Enter/Delete/F11,
   `s`…`a`; AsHotplugCtrl elevated FG = BLOCKED owner-side not product
   FAIL.

### Ally M55 Library → Home first-pin guidance

Empty Home → **Open Library** → Rescan/Add used to land on a full Library
with no cue to pin — users stayed stranded with records but zero Home
pins. Appearance stubs / Game Pass tabs do not fix the missing pin path.

**First-pin chrome (no new WH_KEYBOARD_LL keys):** when Library has ≥1
record and `HomeLayout.lastOccupiedIndex < 0`, Library root and folder
interior show `LibraryPinHomeHint`. Keys: `library-pin-home`,
`library-pin-home-copy`, `library-pin-home-cta`. Copy: “No games on Home
yet” / “Focus a game, then pin it with Add to Home”. Primary CTA **Add
to Home** → existing `_pinFocusedToHome` (same as menu / Details Add to
Home and bare **H** / `WM_HOMEDECK_PIN_HOME`). M30 Semantics: empty copy
wrapped with `label` + `excludeSemantics`; root uses
`explicitChildNodes: true`; CTA uses `excludeSemantics` + `ExcludeFocus`
so Ally UIA Invoke does not steal tile focus. After at least one Home
pin, guidance is gone. Completes the first-run loop with M52 Empty Home
and M54 Empty Library. Prefer Dart only; do not touch `modifierHeld` /
`homedeck_win32.cpp`. No Appearance stubs; no Scarlett / Game Pass
themes.

**Ally M55 fix (post-#59):** Library root focuses **folders**, so
`_focusedRecord` was null and CTA / bare **H** no-oped — Ally only cleared
`library-pin-home` via fixture force-pin. `_pinFocusedToHome` now resolves
a pin target: focused record, else first app in the focused/open folder,
else first Library record. AppTile / FolderTile gain
`onDidGainAccessibilityFocus` (folder also `onTap`) so UIA focus/Invoke
updates selection. Widget tests assert CTA tap and bare **H** pin / hide
hint **without** force-pin helpers.

1. Library records + zero Home pins → `library-pin-home-cta` pins focused
   record (hint gone) without force-pin.
2. Bare **H** same when focused on a Library record (also pins from
   Library-root folder focus via folder-first-app fallback).
3. Spot-check Empty Library/Home CTAs, OEM_PLUS menus, prior Appearance
   rows, Esc/OEM_±/Enter/Delete/F11, `s`…`a`; AsHotplugCtrl elevated FG =
   BLOCKED owner-side not product FAIL.

### Ally M56-core After pin, land on Home with new tile

Empty Home → Open Library → first-pin CTA / menu **Add to Home** / Details
**Add to Home** / bare **H** used to pin the record but leave the user on
Library — success was invisible until a manual dock → Home tap. Ally M5
already landed Home after `_pinFocusedToHome` for the Enter launch mirror;
M56-core makes that the product rule for every Library pin path and
asserts the Home tab + focused tile in widget tests.

**Behavior (no new WH_KEYBOARD_LL keys):** on successful
`_pinFocusedToHome` (CTA, bare **H** / `WM_HOMEDECK_PIN_HOME`, menu Add to
Home, Details Add to Home) → `_focusAddedApp`: switch to Home tab, clear
folder interior, focus the newly pinned tile (extra post-frame when
mounting `HomePagedView` over empty chrome). Prefer always land Home on
every Library pin (trivial; covers first pin 0→1 and subsequent pins).
Menu / Details close their overlay then call the same path (no bare
`LibraryController.pinToHome` that stays on Library). Prefer Dart only;
do not touch `modifierHeld` / `homedeck_win32.cpp`. No Appearance stubs;
no Scarlett / Game Pass themes.

1. Zero Home pins + Library record → pin via CTA / **H** / Add to Home →
   Home tab shown with new tile focused / visible (hint gone).
2. Spot-check pin guidance hides after pin; Empty Library/Home CTAs;
   Customize Home / Manage Library OEM_PLUS; Background opacity, Platform
   icons, Heroes, Selection gradient, Glass blur, Font, Layout, Theme,
   Manage Media, Dynamic Borders, Hide empty, Add Console, Rescan,
   Reorder, Widgets/NP, Refresh, Recents/D, F/T/Y/C/Esc/OEM_±/Enter/
   Delete/F11, `s`…`a`; AsHotplugCtrl elevated FG = BLOCKED owner-side
   not product FAIL.

### Ally M57-core After Rescan/import, focus first pinnable game

Empty Home → Open Library → Rescan / store rescans / Add game used to land
on Library with **folder-only** focus (or no game FocusNode) after records
appeared — first-pin CTA / bare **H** then depended on Library-root folder
focus or the M55 folder-first-app fallback alone. Root-folder FocusNode
soft left the remaining first-run gap after M56 land-on-Home.

**Behavior (no new WH_KEYBOARD_LL keys):** after a successful Library import
path that adds ≥1 app (`_rescanAllLibraries`, individual store/ROM rescans,
Empty Library **Rescan all** CTA, menu **Rescan all**, Library Add sheet),
if the Library tab is active and `_focusedRecord` is still null, open the
first section's folder and focus its first game (`_focusLibraryRecord` /
`_focusFirstPinnableLibraryRecord`, extra post-frame when mounting folder
interior over empty chrome). `_focusedRecord` / `_recordForPinToHome` then
resolve a real game tile without relying on folder-only selection. Prefer
Dart only; do not touch `modifierHeld` / `homedeck_win32.cpp`. No Appearance
stubs; no Scarlett / Game Pass themes. Does not change Empty Home / Empty
Library / pin-hint / land-on-Home beyond this focus-after-import step.

1. Zero-record Library → Rescan all (or fixture import) → ≥1 record → a
   game tile/record is focused (not folder-only); pin CTA / **H** can pin
   without force-pin.
2. Spot-check Empty Library/Home CTAs, first-pin guidance, land-on-Home
   after pin, Customize Home / Manage Library OEM_PLUS, Background opacity,
   Platform icons, Heroes, Selection gradient, Glass blur, Font, Layout,
   Theme, Manage Media, Dynamic Borders, Hide empty, Add Console, Rescan,
   Reorder, Widgets/NP, Refresh, Recents/D, F/T/Y/C/Esc/OEM_±/Enter/Delete/
   F11, `s`…`a`; AsHotplugCtrl elevated FG = BLOCKED owner-side not product
   FAIL.

### Ally M58-core Rescan-all busy / progress chrome

Empty Library **Rescan all** / menu **Rescan all** (and individual store
rescans) used to run with no Library-visible busy state — Settings-only
per-store “Scanning…” is invisible when Settings is closed — so a
multi-store batch looked hung. Appearance stubs do not fix dead chrome.

**Busy chrome (no new WH_KEYBOARD_LL keys):** while Rescan all / any
individual store/ROM scan busy flag is set, Library shell shows
`LibraryRescanningChrome` above Empty / folder-root / folder-interior
body (one mount point) with UIA Name **`Rescanning libraries...`**
(ASCII three dots — Ally `Test-UiaLabel` exact/prefix; Unicode U+2026
ellipsis fails that check). Empty Library hides CTAs while busy; shell
banner keeps AutomationIds across Empty → folders / interior rebuilds.

**Ally UIA contract (Test-LibraryRescanning):** after Empty Rescan
Invoke returns, poll HomeDeck Descendants: (1) Name exact/prefix
`Rescanning libraries...`, (2) Name/AutomationId Contains
`Rescanning libraries`, (3) AutomationId exact `library-rescanning`
**or** `library-rescanning-copy`. Invoke prefers AutomationId
`library-empty-rescan` (InvokePattern), else Name `Rescan all`.

**Ally root cause (FAIL @ 4ffe455 `sawBusy=False`):** busy copy used
U+2026 ellipsis (Name mismatch vs Ally ASCII `...`); FIX1/FIX2
`excludeSemantics: true` / EmptyView-only mount hid or remounted
AutomationIds; Empty Rescan Key alone missed Ally’s preferred
AutomationId Invoke path (Name fallback ran). **Fix:** ASCII Name
`Rescanning libraries...`; busy root
`identifier: 'library-rescanning'` + title child
`identifier: 'library-rescanning-copy'` with `liveRegion` /
`explicitChildNodes` and **no** `excludeSemantics`; Empty Rescan
`identifier: 'library-empty-rescan'`; mount banner on `LibraryView`
shell while `_libraryRescanning`. `_onRescanAllPressed` stays a sync
`VoidCallback` that sets `_rescanAllBusy` immediately, then schedules
discovery with two `addPostFrameCallback` hops and
`unawaited(_runRescanAllDiscovery)` so Invoke returns while busy stays
mounted; ~400ms min hold in `finally` covers instant scans.
`_rescanAllBusy` also guards double-fire. Busy is **not** part of
`_overlayOpen` — Esc / dock stay available. Prefer Dart only; do not
touch `modifierHeld` / `homedeck_win32.cpp`.

1. Zero-record Library → Rescan all → busy/rescanning chrome visible while
   scan runs; after finish, busy gone and (≥1 record) a game focused /
   pin path works.
2. Spot-check Empty Library/Home CTAs, first-pin guidance, land-on-Home
   after pin, post-rescan focus, Customize Home / Manage Library OEM_PLUS,
   Background opacity, Platform icons, Heroes, Selection gradient, Glass
   blur, Font, Layout, Theme, Manage Media, Dynamic Borders, Hide empty,
   Add Console, Rescan, Reorder, Widgets/NP, Refresh, Recents/D,
   F/T/Y/C/Esc/OEM_±/Enter/Delete/F11, `s`…`a`; AsHotplugCtrl elevated FG
   = BLOCKED owner-side not product FAIL.

### Ally M59 Empty Library `library-empty-rescan` AutomationId

M58 PASS still Invoked Empty Library **Rescan all** via Name fallback —
preferred AutomationId `library-empty-rescan` did not hit even after
FIX3 added `Semantics.identifier`. Busy chrome Name polls worked; Empty
Rescan AutomationId Invoke did not.

**Root cause (FIX3 after Ally FAIL @ cae5652 + dumps):** Stock Flutter
Windows compiles out pure UIA (`FLUTTER_ENGINE_USE_UIA` off) and serves
MSAA only. Ally’s .NET `System.Windows.Automation` reads
`Current.AutomationId` through that MSAA→UIA proxy. `Semantics.identifier`
reaches AX `kIdentifier` / `GetAuthorUniqueId`, and
`AccessibilityMode::IAccessibleEx` correctly enables `QueryService`
(IAccessibleEx), but on Ally X every Flutter node still dumps
AutomationId='' (Invokable `Rescan all` Button InvokePattern=True,
`library-empty-rescan_present=False` identical @ 9f376e9 / 232aed0 /
cae5652). Busy “AutomationId” polls actually pass via Name
(`Test-UiaLabel` / Contains) first — they never proved Flutter AID works.
Dart Semantics/Material layout was a red herring; IAccessibleEx opt-in
alone cannot put a real AutomationId on the Invokable Ally hits.

**Fix:** Native child HWND UIA peer (`empty_rescan_uia_peer.cpp`) with
server-side `IRawElementProviderSimple` + `IInvokeProvider`:
AutomationId=`library-empty-rescan`, Name=`Rescan all`, Button,
Invoke → MethodChannel `emptyRescan` → `_onRescanAllPressed`. Dart
`LibraryEmptyView` shows/hides the peer while the Empty Rescan CTA is
mounted. Leave IAccessibleEx opt-in (harmless). No WH_KEYBOARD_LL /
`modifierHeld`. Keep ally-smoke-46ac830 until superseded.

### Ally M59 FIX4 busy chrome + dual Invokable

Ally FAIL @ 46ac830: `library_empty_rescan_aid` PASS
(`INVOKED_VIA=library-empty-rescan`) but `library_rescan_busy_chrome`
FAIL (`sawBusy=False`, import fell through `path=epic apps=2`). Post-FAIL
UIA dump: stock Flutter Name=`Rescan all` Button InvokePattern=True
**and** native peer AutomationId=`library-empty-rescan` coexisted.

**Root cause (`sawBusy=False`):** native peer `IInvokeProvider::Invoke`
returns S_OK immediately (fire-and-forget MethodChannel) before Dart
paints Flutter `library-rescanning` Semantics — Ally’s post-Invoke busy
poll never saw Name/AutomationId. Same stock-Flutter AutomationId gap as
Empty Rescan; busy Name polls that worked under M58 Name-fallback Invoke
raced the native peer path.

**Root cause (dual Invokable):** FIX3 kept Flutter Semantics
Button+onTap “for Name fallback” alongside the native peer → two
Invokables named `Rescan all`.

**Fix:** (1) Native `library_rescanning_uia_peer.cpp` with
AutomationId=`library-rescanning`, Name=`Rescanning libraries...` —
raised synchronously inside empty-rescan Invoke (different HWND), cleared
when Flutter `LibraryRescanningChrome` unmounts; Dart also syncs the peer
on chrome mount. Empty-rescan peer Destroy + MethodChannel deferred via
`WM_HOMEDECK_EMPTY_RESCAN` (cannot DestroyWindow the Invoked HWND inside
Invoke). (2) Empty Rescan visual CTA wrapped in `ExcludeSemantics` so only
the native peer is Invokable; widget tests still tap by Key. (3) Min busy
hold raised to 1200ms. Do not weaken AID gate.

1. Zero-record Library → AutomationId `library-empty-rescan` found and
   Invoke hits (log `INVOKED_VIA=library-empty-rescan`, not Name
   fallback); Rescan busy chrome visible (`library-rescanning` /
   `Rescanning libraries...`); only one Invokable Rescan control.
2. Spot-check Empty Library/Home CTAs, busy chrome, first-pin,
   land-on-Home, post-rescan focus, menus, Esc/OEM_±/Enter/Delete/F11,
   `s`…`a`; AsHotplugCtrl elevated FG = BLOCKED owner-side not product
   FAIL.

### Ally M59 FIX5 busy peer UI-thread affinity

Ally FAIL @ 64e5e0d (FIX4 tip): `library_empty_rescan_aid` PASS
(`INVOKED_VIA=library-empty-rescan`; single native peer
ClassName=`HomeDeckEmptyRescanUiaPeer`; ExcludeSemantics ok — keep)
but `library_rescan_busy_chrome` still `sawBusy=False` (import fell
through `path=epic apps=2`). Post-FAIL dump: emptyChrome=True apps=0;
**no** `library-rescanning` / `HomeDeckLibraryRescanningUiaPeer`
observed. Soft spots PASS. M59_EXIT=1.

**Root cause (FIX4 busy peer invisible):** empty-rescan
`IInvokeProvider::Invoke` runs on the UIA COM thread
(`ProviderOptions_UseComThreading`). FIX4 called
`CreateWindowExW` for `library-rescanning` **inline on that Invoke
thread**. The resulting HWND is not owned by the UI thread that owns
the HomeDeck root — Ally’s Descendants walk under that root never
sees AutomationId=`library-rescanning` / Name=`Rescanning libraries...`
(IDs/Name were correct; peer was wrong-thread / invisible). Empty-rescan
peer itself works because Dart MethodChannel creates it on the UI
thread. Timing (1200ms hold) and Flutter Semantics race were secondary;
wrong CreateWindow affinity made the busy peer never appear to Ally.
M58 PASS busy polls used Flutter Name under Name-fallback Invoke — they
never exercised a native busy HWND created from Invoke.

**Fix:** `SendMessage(WM_HOMEDECK_SHOW_RESCANNING)` from
`NotifyEmptyRescan` so `SetLibraryRescanningPeer(true)` /
`CreateWindow` runs on the UI thread **before** Invoke returns; then
`PostMessage(WM_HOMEDECK_EMPTY_RESCAN)` for destroy-empty-peer + Dart
`emptyRescan` as before. `HandleEmptyRescanInvoke` also re-asserts the
busy peer on the UI thread. Keep AID gate, ExcludeSemantics (no dual
Invokable), ally-smoke-64e5e0d until superseded. Do not weaken gates.

1. Zero-record Library → `INVOKED_VIA=library-empty-rescan`; Ally
   observes busy (`library-rescanning` and/or `Rescanning libraries...`)
   during post-Invoke poll; single Invokable Rescan control.
2. Spot-check Empty Library/Home CTAs, busy chrome, first-pin,
   land-on-Home, post-rescan focus, menus, Esc/OEM_±/Enter/Delete/F11,
   `s`…`a`; AsHotplugCtrl elevated FG = BLOCKED owner-side not product
   FAIL.

### Ally M59 FIX6 busy peer pre-create + native min-hold

Ally FAIL @ 449b299 (FIX5 tip): `library_empty_rescan_aid` PASS
(`INVOKED_VIA=library-empty-rescan`; single native empty-rescan peer —
keep; do not regress AID / dual Invokable) but
`library_rescan_busy_chrome` still `sawBusy=False` (import fell through
`path=epic apps=2`). Post-FAIL dump emptyChrome=True apps=0: **only**
`library-empty-rescan` peer — **no** `library-rescanning` /
`HomeDeckLibraryRescanningUiaPeer`. Soft spots PASS. M59_EXIT=1.

**Root cause (FIX5 busy peer never in Ally dump/poll):** FIX5
`SendMessage(WM_HOMEDECK_SHOW_RESCANNING)` did create the HWND on the
UI thread before Invoke returned, but **CreateWindow inside
`IInvokeProvider::Invoke` (even marshaled/SendMessage to the UI
thread) never published a Descendants-visible UIA node** under the
HomeDeck root Ally walks — same symptom as FIX4 wrong-thread, different
mechanism (Invoke-time UIA registration / reentrancy). Empty-rescan
peer works because its CreateWindow runs on the Dart MethodChannel UI
path **before** any Invoke. Dart `LibraryRescanningChrome` dispose also
tied HWND lifetime to Flutter mount (≠ Ally poll), so a late sample
after fast epic import saw no busy peer.

**Ally busy poll (confirmed):** immediate `Test-LibraryRescanning` after
Invoke, then every 50ms until 12s; HomeDeck child → TreeScope.Descendants;
AutomationId exact `library-rescanning` **or** `library-rescanning-copy`
(no InvokePattern/ControlType filter); Name head
`Rescanning libraries...` / Contains `Rescanning libraries`. Win32
ClassName peer counts **iff** it appears in that same Descendants walk
(same path as `HomeDeckEmptyRescanUiaPeer`).

**Fix:** (1) `EnsureCreated` busy HWND when Empty Rescan peer is shown —
same MethodChannel CreateWindow shape as empty-rescan (`WS_CHILD|
WS_VISIBLE`, AID=`library-rescanning`, Name=`Rescanning libraries...`,
IsControlElement) so it is already a HomeDeck Descendants ControlView
node **before** Invoke returns. (2) Invoke `SendMessage(SHOW_RESCANNING)`
only arms native 2500ms min-hold — **no** CreateWindow mid-Invoke.
(3) Dart `_kRescanAllMinBusy` matched to 2500ms; dispose cannot destroy
the peer during Ally’s immediate/50ms poll. Keep AID gate,
ExcludeSemantics, ally-smoke-449b299 until superseded. Do not weaken
gates.

1. Zero-record Library → `INVOKED_VIA=library-empty-rescan`; Ally
   observes busy (`library-rescanning` / `Rescanning libraries...`)
   during post-Invoke poll (`sawBusy=True`); single Invokable Rescan.
2. Spot-check Empty Library/Home CTAs, busy chrome, first-pin,
   land-on-Home, post-rescan focus, menus, Esc/OEM_±/Enter/Delete/F11,
   `s`…`a`; AsHotplugCtrl elevated FG = BLOCKED owner-side not product
   FAIL.

### Ally M59 FIX7 populate + clear busy peer

Ally FAIL @ 59f5dd2 (FIX6b tip / ally-smoke-59f5dd2): keep
`INVOKED_VIA=library-empty-rescan` + Descendants-visible busy
(`saw library-rescanning busy chrome (immediate)` / post-dump
AutomationId=`library-rescanning`) — do **not** regress. Still
`M59_EXIT=1`:

1. `library_rescan_busy_chrome` FAIL: import fell through
   `path=epic apps=2` and epic fallback `sawBusy=False` overwrites the
   true immediate sawBusy. Empty-rescan Invoke did **not** fill Library
   within ~90s (`emptyChrome=True apps=0`).
2. `library-rescanning` still present in post-FAIL empty dump (busy not
   cleared / `busy_gone` risk).

**Root cause (empty populate):** MethodChannel `emptyRescan` was only
`PostMessage`'d after Invoke. Ally UIA traffic can delay that pump while
the ~90s populate wait is already running; Dart also deferred discovery
two post-frame hops (M58 Flutter-Semantics race) even though FIX6 native
busy peer already covers sawBusy. Rescan-all order ran Start Menu before
Epic — a large Programs walk can burn the wait before Ally's Epic
fixture is imported (epic-only fallback still finds `apps=2`).

**Root cause (stuck busy peer at empty rest):** FIX6
`SetEmptyRescanPeer(true)` always `EnsureCreated` the busy HWND while
Empty Library is up. After rescan returns to empty rest, Empty remounts
and republishes `library-rescanning` forever. Native min-hold timer also
left `hold_armed_` true when Dart had not yet requested hide, so
`DestroyIfDormant` could not drop the peer.

**Fix:** (1) `SendMessage(WM_HOMEDECK_KICK_EMPTY_RESCAN)` with
SHOW_RESCANNING so Dart `emptyRescan` is queued on the UI thread before
Invoke returns; PostMessage only DestroyWindows the Invoked empty-rescan
peer. (2) Native Invoke path starts `_runRescanAllDiscovery` immediately
(`deferDiscovery: false`). (3) Rescan-all order: storefronts before
Start Menu / ROM (M60 moves Epic first — see Ally M60). (4) After
hide/hold Destroy, set `suppress_precreate_` so Empty remount does not
EnsureCreated busy; HoldTimer clears `hold_armed_` when min-hold
elapses. Keep AID gate, ExcludeSemantics (no dual Invokable),
Descendants-visible busy during Invoke window. Soft follow-ups after
PASS → Ally M60.

1. Zero-record Library → `INVOKED_VIA=library-empty-rescan`; immediate
   busy visible; Library non-empty within Ally wait (no epic overwrite);
   `library-rescanning` gone at empty rest / post-rescan dump.
2. Spot-check Empty Library/Home CTAs, busy chrome, first-pin,
   land-on-Home, post-rescan focus, menus, Esc/OEM_±/Enter/Delete/F11,
   `s`…`a`; AsHotplugCtrl elevated FG = BLOCKED owner-side not product
   FAIL.

### Ally M60 Empty Rescan populate + busy peer rest clear

M59 Ally PASS @ f16d246 / merge `1a78c7b` still soft-debted:

1. Preferred `library-empty-rescan` Invoke fell through `path=epic apps=2`
   without filling Library within ~90s (`emptyChrome=True apps=0`).
2. Post-PASS dump still showed pre-create `library-rescanning` at empty
   rest (dormant peer stayed findable / WS_VISIBLE).

**Root cause (populate miss):** Rescan-all order was Steam → Epic. Ally’s
fixture is `HOMEDECK_EPIC_ROOT` (epic-only fallback finds apps=2). Steam
registry/FS I/O can burn the ~90s wait before Epic runs, so empty-rescan
Invoke never lands apps while the epic fallback path does.

**Root cause (stuck rest busy):** FIX6 EnsureCreated used
`WS_CHILD|WS_VISIBLE` and EnsureCreated’s existing-hwnd path called
`ShowWindow`. FIX7 `suppress_precreate_` was cleared on every
`SetEmptyRescanPeer(false)` — Empty Library rebuild (busy Column ↔ body)
disposes then remounts, clearing suppress and republishing a visible
`library-rescanning` peer at empty rest.

**Fix:** (1) Rescan-all order: Epic → Steam → other storefronts → ROM →
Start Menu last. (2) Dormant pre-create is `WS_CHILD` only (no
`WS_VISIBLE`); `IsControlElement`/`IsContentElement` follow visibility;
`Reveal` / Dart `setLibraryRescanningPeer(true)` ShowWindow for the busy
window. (3) Do not `ClearSuppressPrecreate` on Empty peer hide — Reveal /
chrome show clear suppress for the next busy cycle. Keep
`INVOKED_VIA=library-empty-rescan`, no dual Invokable, Descendants-visible
busy during Invoke window (immediate+12s). Do not weaken gates.

1. Zero-record Library → `INVOKED_VIA=library-empty-rescan`; busy visible
   in Invoke window; Library non-empty within Ally wait from preferred
   Invoke (no epic fallback as sole path); `library-rescanning` /
   `library-rescanning-copy` **not** in HomeDeck Descendants at empty rest.
2. Spot-check Empty Library/Home CTAs, busy chrome, first-pin,
   land-on-Home, post-rescan focus, menus, Esc/OEM_±/Enter/Delete/F11,
   `s`…`a`; AsHotplugCtrl elevated FG = BLOCKED owner-side not product
   FAIL.

### Ally M60 FIX busy Reveal + emptyRescan kick

Ally FAIL @ fb5e87f (ally-smoke-fb5e87f): keep
`INVOKED_VIA=library-empty-rescan` + empty-rest busy clear
(post-dump emptyChrome / no `HomeDeckLibraryRescanningUiaPeer`) — do
**not** regress. Still `M59_EXIT=1` / M60 gates:

1. `library_rescan_busy_chrome` FAIL: busy never seen (WARN first 12s);
   import `path=epic sawBusy=False busyGone=True` (preserve-sawBusy
   carried — true miss, not overwrite).
2. Populate ≤90s FAIL: preferred empty-rescan Invoke left Library empty;
   epic fallback at ~116s `apps=2`.

**Root cause (`sawBusy=False`):** M60 dormant EnsureCreated used
`WS_CHILD` without `WS_VISIBLE` and gated `IsControlElement` on
`IsWindowVisible`. Ally's HomeDeck Descendants ControlView walk never
includes that HWND; Reveal `ShowWindow` during Invoke does not republish
it into the walk (same class of miss as FIX5 mid-Invoke CreateWindow).
Empty-rest clear was correct; busy during Invoke was not.

**Root cause (populate miss):** Dart `emptyRescan` was only
`SendMessage`'d inside nested UIA Invoke — MethodChannel may stay queued
until the normal UI pump, so Epic-first discovery never started in time
(Ally then found the same `HOMEDECK_EPIC_ROOT` via epic-only fallback).
Epic `_resolveManifestRoots` also queried registry AppDataPath before
fixture candidates, adding avoidable latency when the fixture already
has `*.item` files.

**Fix:** (1) Restore FIX6b `WS_CHILD|WS_VISIBLE` EnsureCreated +
`IsControlElement`/`IsContentElement` always true while HWND exists so
busy is Descendants-findable before Invoke returns. Keep Destroy +
`suppress_precreate_` and do **not** ClearSuppress on Empty peer hide
(empty rest stays clear). (2) `PostMessage(WM_HOMEDECK_KICK_EMPTY_RESCAN)`
alongside SendMessage; `HandleEmptyRescanInvoke` re-kicks on the post-
Invoke pump (`_rescanAllBusy` guards double-start). (3) Epic roots:
fixture/`HOMEDECK_EPIC_ROOT` first; short-circuit registry when fixture
lists `*.item`. Keep AID gate, no dual Invokable, ally-smoke-fb5e87f
until superseded. Do not weaken gates.

1. Zero-record Library → `INVOKED_VIA=library-empty-rescan`; busy visible
   in Invoke window (`sawBusy=True`); Library non-empty within Ally wait
   from preferred Invoke; `library-rescanning` **not** findable at empty
   rest / post-smoke dump.
2. Spot-check Empty Library/Home CTAs, busy chrome, first-pin,
   land-on-Home, post-rescan focus, menus, Esc/OEM_±/Enter/Delete/F11,
   `s`…`a`; AsHotplugCtrl elevated FG = BLOCKED owner-side not product
   FAIL.

### Ally M60 FIX2 populate kick + empty-rest Destroy

Ally FAIL @ fa3b8de (ally-smoke-fa3b8de): keep
`INVOKED_VIA=library-empty-rescan` + sawBusy during Invoke (immediate;
preserved on path=epic; busy_gone PASS) — do **not** regress. Still
populate + empty-rest FAIL:

1. Populate ≤90s FAIL: preferred empty-rescan Invoke left Library empty;
   epic fallback ≈103s `path=epic apps=2`.
2. Post-smoke emptyChrome=True apps=0 but AutomationId=`library-rescanning`
   Name=`Rescanning libraries...` ClassName=`HomeDeckLibraryRescanningUiaPeer`
   still findable.

**Root cause (populate miss):** `NotifyEmptyRescan` `SendMessage`'d
`WM_HOMEDECK_KICK_EMPTY_RESCAN` inside nested UIA Invoke. MethodChannel
`emptyRescan` → Dart `setState` busy → `setEmptyRescanPeer(false)` could
`DestroyWindow` the Invoked empty-rescan peer before Invoke returned,
wedging discovery so Epic-first never started inside Ally's wait (same
fixture later succeeded via epic-only fallback). PostMessage kick alone
after Invoke is safe; Keep SendMessage only for SHOW_RESCANNING (sawBusy).

**Root cause (stuck empty-rest busy):** FIX restored `WS_CHILD|WS_VISIBLE`
+ always-true `IsControlElement` for sawBusy. HoldTimer cleared
`hold_armed_` but only Destroy'd when `hide_after_hold_` (Dart chrome
dispose). When emptyRescan never mounted chrome, hide was never requested
— peer stayed Descendants-findable at empty rest.

**Fix:** (1) `NotifyEmptyRescan`: SendMessage SHOW only; PostMessage KICK
+ EMPTY_RESCAN (HandleEmptyRescanInvoke still re-kicks). (2) HoldTimer
always `Destroy` + `suppress_precreate_` after min-hold; Dart chrome
`SetVisible(true)` may recreate if discovery still busy. (3) Epic
`_resolveManifestRoots`: return on first `*.item` hit (env fixture ordered
first) — do not list later ProgramData trees before short-circuit. Keep
AID + sawBusy gates, no dual Invokable, ally-smoke-fa3b8de until
superseded. Do not weaken gates.

1. Zero-record Library → `INVOKED_VIA=library-empty-rescan`; busy visible
   in Invoke window (`sawBusy=True`); Library non-empty within Ally ~90s
   from preferred Invoke (no epic fallback as sole path);
   `library-rescanning` / `HomeDeckLibraryRescanningUiaPeer` **not**
   findable at empty rest / post-smoke dump.
2. Spot-check Empty Library/Home CTAs, busy chrome, first-pin,
   land-on-Home, post-rescan focus, menus, Esc/OEM_±/Enter/Delete/F11,
   `s`…`a`; AsHotplugCtrl elevated FG = BLOCKED owner-side not product
   FAIL.

### Ally M60 FIX3 sync kick + GETOBJECT rest clear

Ally FAIL @ 99173e1 (ally-smoke-99173e1): keep
`INVOKED_VIA=library-empty-rescan` + sawBusy during Invoke (immediate;
preserved on path=epic; busy_gone PASS) — do **not** regress. Identical
remaining fails to fa3b8de after FIX2:

1. Populate ≤90s FAIL: preferred empty-rescan Invoke left Library empty;
   epic fallback ≈103s `path=epic apps=2`.
2. Post-smoke emptyChrome=True apps=0 but AutomationId=`library-rescanning`
   Name=`Rescanning libraries...` ClassName=`HomeDeckLibraryRescanningUiaPeer`
   still findable.

**Why FIX2 claims failed on Ally (proven root cause):** FIX2 moved the
Dart `emptyRescan` kick to `PostMessage` only and made HoldTimer always
`Destroy`+suppress. Ally's post-Invoke busy/populate polls are
`SendMessage(WM_GETOBJECT)` floods on the UI thread. Nested `SendMessage`
dispatches do **not** drain the thread's `PostMessage` / `WM_TIMER` queue,
so (1) the PostMessage kick never ran `HandleKickEmptyRescan` inside the
~90s wait (Epic-first never started; bare-`e` fallback later found the
same `HOMEDECK_EPIC_ROOT` apps=2), and (2) HoldTimer never fired, leaving
the WS_VISIBLE `HomeDeckLibraryRescanningUiaPeer` findable at empty rest.
sawBusy still PASSed because `SendMessage(SHOW_RESCANNING)` Reveal'd the
peer during Invoke. FIX2's "SendMessage kick wedges" half was real for a
different reason: sync kick → Dart `setEmptyRescanPeer(false)` →
`DestroyWindow` of the **Invoked** empty-rescan HWND mid-Invoke (fa3b8de);
PostMessage avoided the wedge but reintroduced FIX7 starvation.

**Fix:** (1) `SetDeferDestroy(true)` on the empty-rescan peer before sync
work; `SendMessage(SHOW_RESCANNING)` + `SendMessage(KICK_EMPTY_RESCAN)` so
Epic-first discovery is queued under the Invoke dispatch; `PostMessage
EMPTY_RESCAN` clears defer and DestroyWindow after Invoke returns.
(2) Busy peer: keep HoldTimer Destroy+suppress, and also
`ClearAfterHoldIfDue` on `WM_GETOBJECT` once min-hold elapses — Ally's own
SendMessage traffic completes the empty-rest clear when WM_TIMER is
starved. Chrome `SetVisible(true)` may recreate while discovery is still
busy. Keep AID + sawBusy gates, no dual Invokable, ally-smoke-99173e1
until superseded. Do not weaken gates.

1. Zero-record Library → `INVOKED_VIA=library-empty-rescan`; busy visible
   in Invoke window (`sawBusy=True`); Library non-empty within Ally ~90s
   from preferred Invoke (no epic fallback as sole path);
   `library-rescanning` / `HomeDeckLibraryRescanningUiaPeer` **not**
   findable at empty rest / post-smoke dump.
2. Spot-check Empty Library/Home CTAs, busy chrome, first-pin,
   land-on-Home, post-rescan focus, menus, Esc/OEM_±/Enter/Delete/F11,
   `s`…`a`; AsHotplugCtrl elevated FG = BLOCKED owner-side not product
   FAIL.

### Ally M60 FIX4 FlutterTaskRunner drain + dormant ControlView

Ally FAIL @ d6f52aa (ally-smoke-d6f52aa): keep
`INVOKED_VIA=library-empty-rescan` + sawBusy during Invoke (immediate;
preserved on path=epic; busy_gone PASS) — do **not** regress. Identical
remaining fails to fa3b8de / 99173e1 after FIX3:

1. Populate ≤90s FAIL: preferred empty-rescan Invoke left Library empty;
   Invoke return → epic fallback ≈**102.9s** (`path=epic apps=2`) — ~13s
   past the 90s fill deadline. Kick unproven in harness (no Dart/native
   emptyRescan lines collected).
2. Post-smoke emptyChrome=True apps=0 but AutomationId=`library-rescanning`
   ClassName=`HomeDeckLibraryRescanningUiaPeer` findable.

**Populate root cause (proven — not a repeat of FIX2 PostMessage-only
theory):** FIX3 `SendMessage(KICK)` → `channel_->InvokeMethod("emptyRescan")`
only **enqueues** a Flutter platform task. Flutter wakes Dart by
`PostMessage(WM_NULL)` to message-only `FlutterTaskRunnerWindow`
(`FindWindowExW(HWND_MESSAGE, …)`). Ally cross-thread
`SendMessage(WM_GETOBJECT)` is delivered before posted messages, so that
wake is starved and Dart `_emptyRescanFromNative` / Epic-first never ran
inside ~90s (bare-`e` fallback ~103s found the same fixture).
`FlutterDesktopEngineProcessMessages` is a no-op in current engines.

**Empty-rest root cause (Ally device logs @ d6f52aa — gone then reappear,
fresh pid):** Not continuous-from-Invoke leftover. Invoke sawBusy +113ms;
`library_rescan_busy_gone` **PASS** in-session (Destroy worked). Post-smoke
dump starts a **fresh HomeDeck** with emptyChrome and finds the peer again
— **cold Empty `EnsureCreated`** with WS_VISIBLE + always-true
`IsControlElement` publishes `library-rescanning` into Descendants at rest.
fb5e87f's WS_CHILD-only + `IsWindowVisible` gate broke sawBusy; do not
repeat that. Use explicit Publish flag instead.

**Fix:** (1) After `InvokeMethod("emptyRescan")`,
`DrainFlutterTaskRunner()` on `FlutterTaskRunnerWindow` so Dart starts
under the sync kick; drain again on HomeDeck `MessageHandler` + busy-peer
`WM_GETOBJECT` for Epic async continuations. (2) `EnsureCreated` keeps
WS_VISIBLE HWND (Reveal without mid-Invoke CreateWindow) but
`IsControlElement`/`IsContentElement` stay false until
`PublishToDescendants` (Reveal / Dart chrome) + property-changed +
`EVENT_OBJECT_SHOW` — cold Empty has zero Descendants matches.
(3) `HandleEmptyRescanInvoke` flushes defer Destroy + re-kick only — no
Reveal. (4) Breadcrumbs `%TEMP%\homedeck-m60-ally-breadcrumb.txt`.
Keep AID + sawBusy gates, no dual Invokable, ally-smoke-d6f52aa until
superseded. Do not weaken gates.

1. Zero-record Library → `INVOKED_VIA=library-empty-rescan`; busy visible
   in Invoke window (`sawBusy=True`); Library non-empty within Ally ~90s
   from preferred Invoke (well inside ~103s epic fallback);
   `library-rescanning` / `HomeDeckLibraryRescanningUiaPeer` **not**
   findable at empty rest / cold Empty / post-smoke dump. Breadcrumb shows
   `dart_empty_rescan` shortly after kick.
2. Spot-check Empty Library/Home CTAs, busy chrome, first-pin,
   land-on-Home, post-rescan focus, menus, Esc/OEM_±/Enter/Delete/F11,
   `s`…`a`; AsHotplugCtrl elevated FG = BLOCKED owner-side not product
   FAIL.

### Ally M60 FIX5 post-Invoke ControlView busy + sync emptyRescan

Ally FAIL @ 600a555 (ally-smoke-600a555): keep
`INVOKED_VIA=library-empty-rescan` + **no** `library-rescanning` at cold
Empty / empty rest (FIX4b dormant `IsControlElement=false` until Publish —
do **not** regress). Remaining fails:

1. `sawBusy` FAIL: busy chrome never seen in first 12s
   (`sawBusy=False busyGone=True`).
2. Populate ≤90s FAIL: empty-rescan Invoke did not fill; epic fallback
   ≈114s (`path=epic apps=2`). Kick/drain breadcrumbs claimed native kick
   without proving Dart `dart_empty_rescan`.

**sawBusy root cause:** FIX4b `PublishToDescendants` flipped
`IsControlElement` on the **same** dormant HWND via property-changed.
Ally ControlView never re-indexed a node that started
`IsControlElement=false` — same class of miss as mid-Invoke CreateWindow
(M59 FIX5). Empty-rest PASS proved the dormant gate is correct; Publish
must create a **new** ControlView-born HWND on the **post-Invoke** UI
path (MessageHandler GETOBJECT / EMPTY_RESCAN flush / retimer), not
during `IInvokeProvider::Invoke` SendMessage.

**Populate root cause:** `channel_->InvokeMethod("emptyRescan")` +
`DrainFlutterTaskRunner` ran, but Dart `onEmptyRescan` was
`Future`/`unawaited` — the body (`_onRescanAllPressed`) was a microtask
that Ally's SendMessage flood starved. Epic-first never started inside
~90s; bare-`e` fallback ~114s still found the fixture.

**Fix:** (1) Reveal only arms pending flush + min-hold; `FlushPublishedPeer`
Destroy+CreateWindow with `IsControlElement` true from birth after Invoke
returns. Cold Empty EnsureCreated stays unpublished. (2) Sync
`void Function()? onEmptyRescan` so discovery starts inside drain
ProcessTasks; force-wake `PostMessage(WM_NULL)` on kick; 100ms retimer
re-kick/drain until `dart_empty_rescan` breadcrumb or ~4s. Keep AID gate,
ExcludeSemantics, ally-smoke-600a555 until superseded. Do not weaken
gates. No Appearance stubs; Scarlett deferred; elevated FG owner-side.

1. Zero-record Library → `INVOKED_VIA=library-empty-rescan`; busy visible
   in Invoke window (`sawBusy=True`); Library non-empty within Ally ~90s
   from preferred Invoke; `library-rescanning` **not** findable at cold
   Empty / empty rest. Breadcrumb shows `dart_empty_rescan` shortly after
   kick.
2. Spot-check Empty Library/Home CTAs, busy chrome, first-pin,
   land-on-Home, post-rescan focus, menus, Esc/OEM_±/Enter/Delete/F11,
   `s`…`a`; AsHotplugCtrl elevated FG = BLOCKED owner-side not product
   FAIL.

### Ally M60 FIX6 defer mid-Invoke SetVisible + force-wake drains

Ally FAIL @ ca77864 (ally-smoke-ca77864): keep
`INVOKED_VIA=library-empty-rescan` + empty-rest/cold Empty clear + AID —
do **not** regress. FIX5 recreate/sync/force-wake claims still failed:

1. `sawBusy` FAIL: busy never seen in first 12s
   (`path=epic sawBusy=False busyGone=True`).
2. Populate ≤90s FAIL: empty-rescan Invoke did not fill; epic fallback
   ≈118.286s (`path=epic apps=2`).

**sawBusy root cause:** Kick `DrainFlutterTaskRunner` can mount
`LibraryRescanningChrome` during nested UIA Invoke. `SetVisible(true)`
Destroy+CreateWindow'd a ControlView peer on that mid-Invoke stack
(Ally-blind for 12s — same class as M59 FIX5) and cleared
`pending_publish_flush_`, so post-Invoke `FlushPublishedPeer` became a
no-op. Cold Empty dormant gate stayed correct.

**Populate root cause:** PeekMessage-only drains on MessageHandler /
busy-peer GETOBJECT missed coalesced `WM_NULL` under Ally's SendMessage
flood, so Epic-first Futures stalled after the Kick turn; bare-`e`
fallback later found the same `HOMEDECK_EPIC_ROOT` fixture.

**Fix:** (1) `SetVisible(true)` no-ops while `pending_publish_flush_` —
Flush after Invoke still Destroy+CreateWindow ControlView-born. Triple
`PostMessage(EMPTY_RESCAN)` so immediate busy poll cannot race a single
posted flush. (2) Force-wake `DrainFlutterTaskRunner` on frame
MessageHandler + busy-peer GETOBJECT so Epic-first advances during the
flood. Keep AID + empty-rest gates, ally-smoke-ca77864 until superseded.
No Appearance stubs; Scarlett deferred; elevated FG owner-side.

1. Zero-record Library → `INVOKED_VIA=library-empty-rescan`; busy visible
   in Invoke window (`sawBusy=True`); Library non-empty within Ally ~90s
   from preferred Invoke; `library-rescanning` **not** findable at cold
   Empty / empty rest.
2. Spot-check Empty Library/Home CTAs, busy chrome, first-pin,
   land-on-Home, post-rescan focus, menus, Esc/OEM_±/Enter/Delete/F11,
   `s`…`a`; AsHotplugCtrl elevated FG = BLOCKED owner-side not product
   FAIL.

### Ally M60 FIX7 pre-Invoke ControlView busy (GetPatternProvider)

Ally FAIL @ d297a97 (ally-smoke-d297a97): keep
`INVOKED_VIA=library-empty-rescan` + empty-rest/cold Empty clear + AID —
do **not** regress. FIX6 defer-SetVisible + force-wake drains still failed
the same pattern as FIX5 @ ca77864:

1. `sawBusy` FAIL: busy never seen in first 12s
   (`path=epic sawBusy=False busyGone=True`).
2. Populate ≤90s FAIL: empty-rescan Invoke did not fill; epic fallback
   ≈116.039s (`path=epic apps=2`).

**Root cause (proven path — not another kick/drain variant):** Ally
ControlView indexes HWND peers **before** `IInvokeProvider::Invoke`.
Cold Empty dormant `EnsureCreated` (`IsControlElement=false`) is correct
for empty rest, but mid-Invoke / post-Invoke `FlushPublishedPeer`
CreateWindow (FIX5/FIX6) never re-enters that walk for the full 12s
sawBusy window — same class of miss as M59 FIX5 mid-Invoke CreateWindow
and FIX4b property-flip. Without a ControlView busy HWND, Ally's poll
also never GETOBJECT-floods the busy peer drain path, so Epic-first
Futures stall until bare-`e` fallback (~116s).

**Fix:** (1) `GetPatternProvider(Invoke)` on `library-empty-rescan`
`SendMessage(SHOW_RESCANNING)` **before** Ally calls `Invoke` — Reveal
Destroy+CreateWindow with `IsControlElement` true from birth on the UI
thread (MethodChannel / empty-rescan affinity Ally already finds).
(2) Cold Empty `EnsureCreated` stays dormant; Destroy+suppress after
min-hold clears empty rest. (3) Dart chrome `SetVisible` no-ops when
already published (no Ally-blind mid-Invoke recreate). (4) Keep Kick +
force-wake drains so Epic-first advances under the busy GETOBJECT flood.
Keep AID + empty-rest gates, ally-smoke-d297a97 until superseded. No
Appearance stubs; Scarlett deferred; elevated FG owner-side.

1. Zero-record Library → `INVOKED_VIA=library-empty-rescan`; busy visible
   in Invoke window (`sawBusy=True`); Library non-empty within Ally ~90s
   from preferred Invoke (no epic fallback as sole path);
   `library-rescanning` **not** findable at cold Empty / empty rest.
2. Spot-check Empty Library/Home CTAs, busy chrome, first-pin,
   land-on-Home, post-rescan focus, menus, Esc/OEM_±/Enter/Delete/F11,
   `s`…`a`; AsHotplugCtrl elevated FG = BLOCKED owner-side not product
   FAIL.

### Ally M60 FIX8 populate + restore empty-rest clear

Ally FAIL @ e66e193 (ally-smoke-e66e193): keep
`INVOKED_VIA=library-empty-rescan` + **immediate sawBusy** (FIX7 pre-Invoke
ControlView publish — do **not** regress). Remaining fails:

1. Populate ≤90s FAIL: epic fallback 104.012s (`path=epic apps=2`) — closer
   than FIX5/6 ~116–118s but still over 90s.
2. Empty-rest / cold Empty clear FAIL: `library-rescanning` findable again
   (regresses FIX4b–FIX6 PASS).

**Empty-rest root cause:** FIX7 `GetPatternProvider` → `Reveal` cleared
`suppress_precreate_` and republished a ControlView busy peer when Ally
re-queried Invoke on remounted `library-empty-rescan` after hold clear /
Empty remount. Busy_gone in-session still PASSed (gone then reappear).

**Populate root cause:** Async Epic discover (`Directory.exists` /
`Process.run` / `resolveIcon`) awaits completions that starve under Ally's
WM_GETOBJECT SendMessage flood; SetTimer emptyRescan retimer is starved
the same way, so Kick/drain variants never finished fixture import before
bare-`e` fallback ~104s.

**Fix:** (1) `Reveal` / `FlushPublishedPeer` no-op while suppress is set
(post-clear GetPatternProvider SHOW cannot republish). (2) Busy-peer
GETOBJECT re-`SendMessage(KICK)` until `dart_empty_rescan` breadcrumb
(retimer replacement under flood). (3) Empty-rescan Dart path sync-imports
`HOMEDECK_EPIC_ROOT` via `existsSync`/`listSync`/`readAsStringSync` +
placeholder icons + `_commit`/`saveSync` on the kick turn. Keep AID +
immediate sawBusy, ally-smoke-e66e193 until superseded. No Appearance
stubs; Scarlett deferred; elevated FG owner-side.

1. Zero-record Library → `INVOKED_VIA=library-empty-rescan`; busy visible
   in Invoke window (`sawBusy=True`); Library non-empty within Ally ~90s
   from preferred Invoke (no epic fallback as sole path);
   `library-rescanning` **not** findable at cold Empty / empty rest.
2. Spot-check Empty Library/Home CTAs, busy chrome, first-pin,
   land-on-Home, post-rescan focus, menus, Esc/OEM_±/Enter/Delete/F11,
   `s`…`a`; AsHotplugCtrl elevated FG = BLOCKED owner-side not product
   FAIL.

### Ally M60 FIX9 empty-rest probe cancel (keep AID + sawBusy + populate)

Ally FAIL @ 12e90cf (ally-smoke-12e90cf): keep
`INVOKED_VIA=library-empty-rescan` + **immediate sawBusy** + populate
`path=rescan` ~5s / 57 apps (FIX8 — do **not** regress). Remaining fail:

1. Empty-rest / cold Empty clear FAIL: post-smoke DUMP emptyChrome=True
   apps=0 but `library-rescanning_id_count=1` /
   `HomeDeckLibraryRescanningUiaPeer_count=1`.

**Root cause:** (1) Ally `Dump-El` calls `GetCurrentPattern(Invoke)` on
`library-empty-rescan` without `Invoke` — FIX7 `GetPatternProvider` →
`Reveal` left a WS_VISIBLE published `library-rescanning` peer that the
dump's later TrueCondition `NAME_HAS_RESCAN` FindAll counted. FIX8
`suppress` only helps after an Invoke+hold cycle in-process; cold /
fresh-pid Empty has suppress=false. (2) Cold `EnsureCreated`
`WS_CHILD|WS_VISIBLE` dormant HWND was also TrueCondition/ClassName-
findable (fb5e87f WS_CHILD-only was dump-absent).

**Fix:** (1) Stop `EnsureCreated` on Empty mount — zero busy HWND at rest.
(2) `GetPatternProvider` SHOW is probe-only (`WPARAM 1`, no min-hold /
`awaiting_invoke_`); unconfirmed busy `WM_GETOBJECT` refuses provider +
async `WM_CLOSE` (dump finds nothing). (3) `IInvokeProvider::Invoke`
Confirms hold before `NotifyEmptyRescan` so sawBusy poll keeps the peer.
Keep FIX8 suppress on post-hold Reveal, sync Epic fixture populate, AID
gate. ally-smoke-12e90cf until superseded. No Appearance stubs; Scarlett
deferred; elevated FG owner-side.

1. Zero-record Library → `INVOKED_VIA=library-empty-rescan`; busy visible
   in Invoke window (`sawBusy=True`); Library non-empty within Ally ~90s
   from preferred Invoke (`path=rescan`); `library-rescanning` /
   `HomeDeckLibraryRescanningUiaPeer` **not** findable at cold Empty /
   empty rest / post-smoke dump.
2. Spot-check Empty Library/Home CTAs, busy chrome, first-pin,
   land-on-Home, post-rescan focus, menus, Esc/OEM_±/Enter/Delete/F11,
   `s`…`a`; AsHotplugCtrl elevated FG = BLOCKED owner-side not product
   FAIL.

### Ally M60 FIX10 restore populate (keep AID + sawBusy + empty-rest)

Ally FAIL @ 92b4ced (ally-smoke-92b4ced): keep
`INVOKED_VIA=library-empty-rescan` + **immediate sawBusy** + empty-rest
clear (id/peer 0/0 — do **not** regress). Remaining fail:

1. Populate ≤90s FAIL: Invoke → `path=epic apps=2` at ≈102.9s (regress vs
   FIX8 `path=rescan` ~5.1s / 57 apps).

**Root cause:** FIX9 probe-cancel `PostMessage(WM_CLOSE)` after nulling
`hwnd_` races the real Invoke Confirm+SHOW replacement HWND on the same
C++ peer. Stale `WM_DESTROY` cleared `hold_armed_` /
`descendants_published_` / `provider_` for the live peer, so FIX8 busy
GETOBJECT re-kick stopped and sync `HOMEDECK_EPIC_ROOT` /
`dart_empty_rescan` never completed on the emptyRescan turn (Ally epic
fallback ~103s).

**Fix:** (1) `WM_DESTROY` only clears shared hold/publish/provider when
`hwnd_` still equals the dying HWND; `Destroy()` releases provider before
`DestroyWindow`. (2) Busy GETOBJECT re-kicks while hold is armed even if
published was briefly cleared. Keep FIX9 probe-cancel + no rest
EnsureCreated, FIX8 suppress + sync Epic, AID gate. ally-smoke-92b4ced
until superseded. No Appearance stubs; Scarlett deferred; elevated FG
owner-side.

1. Zero-record Library → `INVOKED_VIA=library-empty-rescan`; busy visible
   in Invoke window (`sawBusy=True`); Library non-empty within Ally ~90s
   from preferred Invoke (`path=rescan`, not epic-only fallback);
   `library-rescanning` / `HomeDeckLibraryRescanningUiaPeer` **not**
   findable at cold Empty / empty rest / post-smoke dump.
2. Spot-check Empty Library/Home CTAs, busy chrome, first-pin,
   land-on-Home, post-rescan focus, menus, Esc/OEM_±/Enter/Delete/F11,
   `s`…`a`; AsHotplugCtrl elevated FG = BLOCKED owner-side not product
   FAIL.

### Ally M60 FIX11 restore populate (keep AID + sawBusy + empty-rest)

Ally FAIL @ c1ad021 (ally-smoke-c1ad021): keep
`INVOKED_VIA=library-empty-rescan` + **immediate sawBusy** + empty-rest
clear (id/peer 0/0 — do **not** regress). Remaining fail:

1. Populate ≤90s FAIL again: apps=2 via late Epic at **+103.0s** (same
   miss as FIX9; FIX8 had `path=rescan` ~5.1s / 57 apps @ `12e90cf`).

**Root cause (diff FIX8→tip + gate evidence):** Dart sync
`HOMEDECK_EPIC_ROOT` / `dart_empty_rescan` path is unchanged since FIX8.
FIX9 sync busy GETOBJECT cancel (probe Reveal without hold) destroyed the
ControlView peer / blocked FIX8 GETOBJECT re-kick before Invoke Confirm;
stale `%TEMP%\homedeck-m60-ally-breadcrumb.txt` lines from a prior smoke
could also make `AllyM60BreadcrumbHas("dart_empty_rescan")` true and
suppress retimer/re-kick. FIX10 WM_DESTROY/hold matching did not restore
Ally `path=rescan`.

**Fix:** (1) GetPatternProvider uses FIX8 hold Reveal again for sawBusy.
(2) Dump-cancel is **deferred** (`WM_HOMEDECK_CANCEL_UNCONFIRMED_BUSY`)
so Confirm wins the race; GETOBJECT re-kick only after Invoke Confirm
(dump GetCurrentPattern must not start a rescan). (3) Truncate breadcrumb
file on Notify (`kick_session_begin`) and sync kick+drain loop until
`dart_empty_rescan` / post Invoke KICK posts. Keep no Empty EnsureCreated,
FIX8 suppress + sync Epic, AID gate. Instrument kick source breadcrumbs
(`kick_empty_rescan_invoke_method_{notify,getobject,retimer,flush}` +
`dart_epic_fixture_sync_acked`). ally-smoke-c1ad021 until superseded. No
Appearance stubs; Scarlett deferred; elevated FG owner-side.

1. Zero-record Library → `INVOKED_VIA=library-empty-rescan`; busy visible
   in Invoke window (`sawBusy=True`); Library non-empty within Ally ~90s
   from preferred Invoke (`path=rescan`, not epic-only fallback);
   `library-rescanning` / `HomeDeckLibraryRescanningUiaPeer` **not**
   findable at cold Empty / empty rest / post-smoke dump.
2. Spot-check Empty Library/Home CTAs, busy chrome, first-pin,
   land-on-Home, post-rescan focus, menus, Esc/OEM_±/Enter/Delete/F11,
   `s`…`a`; AsHotplugCtrl elevated FG = BLOCKED owner-side not product
   FAIL.

### Ally M61-core Bare A opens Open again (scope M60 drain)

`spotcheck_a` ("Open dialog missing") failed on every M60 smoke from FIX4
`21c6981` on; it last passed at FIX3 `d6f52aa`. It was a real product
regression, not harness flake. A Windows CI diag (SendKeys on the release
build, HomeDeck foreground) on `main` @ `723aa66`: bare **A** showed no
`Open` within 10s (it surfaced ~35s later), bare **P** imported 0 apps,
and HomeDeck burned ~7s CPU per 2s with `IsHungAppWindow` true. Same
script @ `d6f52aa`: Open in <1s every time, P imported 117 apps.

**Root cause:** M60 FIX4/FIX6 made `FlutterWindow::MessageHandler`
force-wake (`PostMessage(WM_NULL)`) and drain FlutterTaskRunnerWindow on
**every** top-level message. Inside GetOpenFileName's modal loop the owner
gets WM_ENTERIDLE whenever the dialog queue is empty → post WM_NULL →
drain → idle again, so the dialog never finished initializing. Removing the
per-message drain alone restored Open; a re-entrancy guard did not.

**Fix (runner only; no Dart, no hook changes):** the top-level force-wake
drain is gated on **modal state, not time**: it runs on every top-level
message exactly as at the M60 FIX11 PASS, except while classic Open is
modal (`HomedeckWin32::PickingFile()`, set before GetOpenFileNameW) and on
WM_ENTERIDLE. A first cut @ `0f1c16b` gated it on a 120s window after
native Invoke / kick / busy Reveal; Ally kept A green but the M60 populate
fell back to Epic at 102.8s (FIX11: path=rescan ~4.3s) — drains before the
first arm and between re-arms starved the kick chain. Peer WM_GETOBJECT
drains are unchanged. CI now runs
`tool/windows_key_smoke.ps1` after the release build: SendKeys `a` → a
visible window titled exactly `Open` within 8s, `p` grows `library.json`
apps, `a` → Open again after the scan, and the HomeDeck UI thread idle
(answers WM_NULL, <1s CPU / 2s) between steps; then a fresh profile with a
`HOMEDECK_EPIC_ROOT` fixture, UIA Invoke of `library-empty-rescan` must
populate `library.json` within 90s, and `a` → Open after. Process-wide CPU is not
gated: shell file-dialog worker threads can stay busy after Open closes. No new controls or AutomationIds. Checklist:
`docs/proof/m61-ally-checklist.md`.

### M62-core Start HomeDeck at sign-in (iisu-style default home)

Settings → **Start HomeDeck at sign-in** (default off) is persisted as
`window.startAtSignIn` in `library.json`. On registers the per-user Run value
`HKCU\Software\Microsoft\Windows\CurrentVersion\Run\HomeDeck` =
`"<homedeck.exe>" --autostart`; off deletes it. Per-user Run key, not a
scheduled task or HKLM: no admin, no elevation, and Windows Settings →
Startup apps can still disable it. Every launch re-applies the pref
(write when on, delete when off), so a redeployed exe path is re-synced and
the toggle stays the single source of truth.

A `--autostart` launch opens fullscreen (console mode) on Home whatever the
saved chrome, via the same `WindowModeController.apply` path as a normal
launch. After the first frame the runner claims foreground once, plus one
retry 3s later, and only if the foreground is the shell/desktop (Progman,
WorkerW, taskbar, or none). It never takes focus from an app the user
already opened, and it never retries again.

Settings reachability: Flutter Semantics identifiers do not surface as UIA
AutomationIds (see M59), so the runner hosts two more 1x1 HWND UIA peers
(`settings_uia_peer.cpp`, no task-runner drain): `settings-open` (Button,
Invoke → Dart opens Settings) while Settings is closed, and
`settings-autostart` (CheckBox, Toggle/Invoke, ToggleState mirrors the pref)
while Settings is open. The toggle peer writes/removes the Run value natively
and then tells Dart (`autostartChanged`) to persist, so the registry tracks
the UIA Toggle without waiting on Dart. The Flutter row also carries Key and
Semantics identifier `settings-autostart`; keyboard/controller users reach it
via Ctrl+, or Start → Settings. No changes to the force-wake drain, message
loop, or WH_KEYBOARD_LL hook. CI adds `tool/windows_autostart_smoke.ps1`.
Checklist: `docs/proof/m62-ally-checklist.md`.

### M63-core Store scans must not block the UI thread

Flutter 3.50 on Windows runs the Dart UI isolate on the window (platform)
thread (the scan trace logs `tid=` and it equals
`GetWindowThreadProcessId(hwnd)`). Any synchronous Dart work during a scan
stops the window from answering messages, and with them controller input.

Measured first (CI windows-latest, 117 Start Menu apps, `b524824` vs
`1f3ef3c`). The probe is `SendMessageTimeout(WM_NULL, SMTO_ABORTIFHUNG, 1000ms)`
every 250ms. Before: bare `p` 67 of 75 probes hung (about 24s unresponsive),
Start Menu import phase 19.5s; Rescan all 12 of 20 hung, worst Dart
event-loop stall 6.6s. After: `p` 0 of 47 hung (max 5ms), import 5.2s;
Rescan all 0 of 26 hung (max 3ms), worst loop lag 13ms. Discovery itself
was already async (async `dart:io`, `reg.exe` subprocesses; at most 0.8s per
store). The time went to importing each tile on the UI isolate. Each tile
did several flushed PNG writes, a full flushed `library.json` rewrite plus
re-read (O(N²) over a scan), a native `writeFile` dual-write per PNG
(`FlushFileBuffers` on the platform thread), and FFI icon extraction
(`PrivateExtractIcons` / `SHGetFileInfo` / `DrawIconEx`).

What changed (only the scan-import path; Manual Add, M38 reorder and every
other `_commit` keep the sync `saveSync` behaviour):

- `LibraryController.importDiscovered` dedupes exactly as before (same keys,
  same discover order, first wins). It then imports in chunks of
  `importChunkSize` (8). For each chunk, the placeholder PNGs are written in
  one background-isolate hop, then one in-memory commit appends the records
  (same fields, positions and store/console inference as `addRecord`) and
  notifies, so tiles appear progressively. The event loop gets a turn
  between chunks.
- `library.json` for imports is saved by `PreferencesRepository.saveOffThread`
  (JSON encode, temp+copy+flushed write, and the round-trip count check, all
  in an isolate), coalesced on the existing `_writeChain`. A sync `_commit`
  during a scan still chains its own save after it, so the last write is the
  live state. The import awaits the chain before returning, so callers and
  Ally/CI polls still see a durable file.
- Icon art upgrades (generated tile, then PE/`.lnk` extract) run one tile
  at a time through `PlatformAdapter.upgradeIcon` after the commit, never on
  the scan path. `DartFfiIconExtractor` now runs load → draw → PNG encode
  synchronously inside a background isolate (pure-Dart `encodePngRgba`,
  because `dart:ui` codecs only exist on the root isolate). The scan PNG
  writes skip the native `writeFile` dual-write.
- The runner, the force-wake drain and the empty-rescan kick chain are
  untouched. `importEpicFixtureSync` (the M60 FIX8 sync populate) is still
  sync. CI still logs the breadcrumbs
  `dart_empty_rescan → dart_epic_fixture_sync added=2`.
- Isolate use is injected (`OffThreadRunner`): `main.dart` passes
  `runInIsolate`; tests default to `runInline` because isolate messages never
  complete inside the widget-test fake-async zone. One unit test runs the
  real isolate path.

Measurement stays in the product: `lib/core/scan_trace.dart` appends
per-store `scan_end <store> discover=… import=… found=… added=…
maxLoopLagMs=…` lines to `%TEMP%\homedeck-m63-scan-trace.txt` on Windows.
`tool/windows_key_smoke.ps1` probes the window thread for the whole `p`
scan and the whole empty-rescan Rescan-all batch (until
`scan_end rescan_all`). Any hung probe fails `responsive_p` /
`responsive_rescan_all`. Checklist: `docs/proof/m63-ally-checklist.md`.

### M64-core Library folders page through every game

`docs/parity-gap.md` audits iiSU's user-facing features against `134f23f`
and ranks the gaps. The top gap: a console/store folder drew only its first
3×3 = 9 games, while D-pad focus walked the whole list. On a real Ally
library most games were invisible, focus moved onto tiles that were not on
screen, and A launched a game the user could not see. The Library root had
the same cap (14 folders + Add).

- Both grids page instead of scroll. `GridPager` (`lib/core/grid_pager.dart`)
  derives the visible page from the focused index, so there is no scroll
  state to go stale and focus is always on screen. Walking off the last row
  of a page shows the next page; up from the first row shows the previous
  one. Same fixed tile size and 350 ms hero settle as before.
- A `Page 2 of 5 · 10–18 of 42 games` indicator with up/down chevrons sits
  under a grid that has more than one page (touch/mouse can page too). One
  page shows no indicator.
- Page jumps (chevrons and UIA) keep the row/column and clamp to the last
  game. No new controller binding: LB/RB stay tab switching and LT/RT stay
  Friends/Notifications, as in iiSU.
- Flutter `Semantics.identifier` still never reaches UIA AutomationId, so
  the runner hosts six more native peers, reusing `SettingsUiaPeer` (now
  with a `kText` kind and a mutable Name): `library-open` (Library tab not
  selected), `library-folder-open` (Library root, a folder focused; Name
  `Open <folder>`), and inside a folder `library-folder-page` (Text; Name
  `<folder>: page P of N, games A-B of T, focused <game>`),
  `library-folder-prev-page`, `library-folder-next-page` and
  `library-folder-back`. Invoke posts `libraryPeer` to Dart, which runs the
  same code as A / B / the chevrons. Dart sends `setLibraryPeers` after a
  frame only when the state changed. All are hidden while an overlay is
  open.
- The runner force-wake drain, the empty-rescan kick chain and the M60 /
  M62 peers are untouched. New peers sit at x=4–9 (the old ones use 0–3).

CI adds `tool/windows_library_paging_smoke.ps1`: a 14-game Epic fixture,
bare `e`, then UIA Invoke through the peers and SendKeys arrows, checking
the `library-folder-page` Name at each step. Checklist:
`docs/proof/m64-ally-checklist.md`.

### M65-core Real game hero and cover art

Parity gap 2: tiles showed exe icons or a generated initial, and the hero
was a colour gradient. M65 resolves real art per game from local files only.
No network, no API key, and no scraper.

- Sources, in order (`lib/core/game_art.dart`). **custom**:
  `%AppData%\Horton Press\HomeDeck\art\<title-slug>\cover.*` / `hero.*`,
  a user override for any store. **steam**: `userdata\<user>\config\grid`
  (`<appid>p.*` cover, `<appid>_hero.*` hero), then `appcache\librarycache`
  in both layouts: flat `<appid>_library_600x900[_2x].jpg` /
  `_library_hero.jpg` / `_header.jpg`, and the newer `<appid>\` folder
  (also one hashed subfolder deeper). The header is the cover of last
  resort. **gog**: Galaxy `%ProgramData%\GOG.com\Galaxy\webcache\<user>\gog\<productId>\`
  (`*vertical_cover*` cover, `*background*` hero). The product id comes from
  `goggalaxy://openGameView/<id>` or a `goggame-<id>.info` near the exe.
  **icon**: an exe / `.lnk` / emulator target that exists, with the extracted
  tile PNG (not the 1×1 scan placeholder). Otherwise **placeholder**.
  Steam roots are the same ones the Steam scanner uses
  (`HOMEDECK_STEAM_ROOT`, registry, Program Files).
- Epic has no local art. The launcher keeps only remote `keyImages` URLs
  (`catcache.bin`), and its image cache is a Chromium web cache, not
  addressable files. So Epic titles get the icon or the placeholder, or a
  custom folder. The optional online source (SteamGridDB) is skipped: it
  needs a per-user API key, and nothing in this slice should talk to the
  network.
- Off the UI thread (M63 rule). `GameArtCache` (`lib/core/game_art_cache.dart`)
  never does IO in `lookup`. A miss queues the game and returns null, and
  queued games are resolved in batches of 32 per `runInIsolate` hop with
  one notify per batch. Only built tiles look art up, and folders and Home
  are paged, so a big library resolves about one page at a time. Images
  decode on the engine's decode threads through `ResizeImage` (tile 360 px,
  folder portrait 720 px, backdrop hero 1920 px), so 4K Steam heroes never
  sit full-size in the image cache.
- Cache. Memory map plus `%AppData%\…\HomeDeck\art_index.json` (paths +
  source per game, keyed by a fingerprint of name, target and icon). The
  index is read in the first drain's single off-thread hop, together with
  roots discovery (sync `reg` only when no Program Files Steam is found) and
  the first batch. That hop then paints indexed art for games outside the
  first batch at once. Each game is still re-resolved once per session in
  the background, so new or deleted art files are picked up without a
  rescan. Every batch notifies, even when nothing changed, so a pending
  game always hears its answer, including the case where it equals the
  index entry.
- UI. Home and Library tiles draw the cover over the generated face, and
  the placeholder stays underneath as the fallback and on decode errors.
  The Home backdrop draws the focused game's hero full-bleed. Inside a
  folder it draws behind the grid too. It crossfades in the existing 280 ms
  `AnimatedSwitcher`, keyed on game + hero path, so art that arrives late
  also fades in. The folder's portrait panel shows the cover after the
  existing 350 ms settle. Appearance → Heroes now does something: off
  (default) gives a dimmed, lightly blurred hero; on gives a brighter,
  sharp hero.
- UIA. A new native Text peer `game-art-state` (x=10, same
  `SettingsUiaPeer` as M64) is visible while a game is focused on Home or
  inside a Library folder with no overlay open. Its Name is
  `art=<custom|steam|gog|icon|placeholder|pending> hero=<yes|no> game=<name>`.
  Dart sends `setGameArtPeer` on change, both after a frame and directly
  from the cache listener. The direct path matters on the Ally: under the
  UIA poll flood a frame can wait until the next input, which left the
  initially focused game at `art=pending` (Ally FAIL @ 07a6eb3: Other /
  Standalone, Access stuck >5s; focus away and back fixed it at once).
  The peer starts hidden and no call is made until a game is focused.
  That alone was not enough. CI's new initial-focus gate (50ms `FindFirst`
  polls, no key) still caught Alpha at `pending` for 25s on about half the
  runs. A Dart and runner trace showed the cause: Dart sent `pending` from
  the post-frame sync and then, 10–30ms later, `art=steam` from the cache
  listener, but the runner applied `steam` first and `pending` last.
  Platform-channel calls from different Dart contexts are not ordered here.
  `setGameArtPeer` now carries a rising `seq`, and the runner ignores any
  call not newer than the last one it applied. The art gate, hop and
  active changes stay in `%TEMP%\homedeck-m63-scan-trace.txt` (`art_*`).
- The runner force-wake drain, the empty-rescan kick chain and the M60–M64
  peers are untouched. Art is strictly lazy and after commit:
  `GameArtCache.active` is false while the library is empty or any scan
  (bare key or Rescan all) is busy, and nothing runs at startup (no index
  isolate, no peer call). Ally FAIL @ 07a6eb3: the M60 harness never
  populated via rescan (Epic fallback at 107s; main @ e0f1a9a took 5.7s).
  CI with the art pipeline live on that code passed (populate 137ms), so
  the gap is Ally starvation. The 07a6eb3 code loaded the index in an
  isolate at startup. A Rescan all that committed its Steam step mid-chain
  also built tiles whose lookups ran three async `reg` `Process.run` calls
  plus resolver isolates, all competing with the rest of the chain under
  the UIA flood. Both are gone now. The key smoke's empty rescan runs with a
  Steam librarycache fixture and a stale `art_index.json`. It asserts
  populate within 90s and the breadcrumb order `dart_empty_rescan` then
  `dart_epic_fixture_sync added>0` (`rescan_path_rescan`).

CI adds `tool/windows_game_art_smoke.ps1`: a `HOMEDECK_STEAM_ROOT` fixture
with generated JPGs (Alpha uses the flat layout, Bravo the `<appid>\` +
hashed subfolder layout, Charlie has no art, and 21 fillers have 4K heroes).
It runs bare `s`, then Library → folder, and checks `game-art-state` for
steam / steam / placeholder. It D-pads every page and back with a WM_NULL
probe after each key and poll (hung must be 0). Then it pins Alpha and
Charlie with `h`, relaunches, and checks the Home peer and `art_index.json`.
Screenshots are uploaded as the `smoke-art` artifact. Checklist:
`docs/proof/m65-ally-checklist.md`.

### M66 Empty-rescan kick must not depend on a UIA client

M60 flake: after `busy_peer_invoke_confirmed`, the kick that makes Dart run
the empty rescan sometimes never fired, and the harness's Epic fallback
filled the library at ~104–107s.

- Root cause. `NotifyEmptyRescan` (the Invoke-time kick) never ran.
  `EmptyRescanUiaPeer::SetVisible` stored the Invoke callback and then
  called `Destroy()` (which clears it) before creating a new HWND, so every
  freshly created peer had no callback. Proof: the CI breadcrumb chain on
  main has no `notify_empty_rescan` and no `kick_session_begin`. The only
  kick left was the busy peer's WM_GETOBJECT re-kick, and that needed all of:
  a UIA client querying the busy HWND after Invoke; no `dart_empty_rescan`
  anywhere in the `%TEMP%` breadcrumb file (it is never truncated, because
  the truncate lived in Notify, so an earlier run's line blocked the kick
  for every later run); `invoke_confirmed_` still set (cleared after the
  2.5s hold); and a busy HWND at all (none on a second Invoke in the same
  process, where `suppress_precreate_` blocks the Reveal). A long session
  makes the last three likely.
- Fix. Invoke's Confirm (which the failing runs did log) arms a request
  with a seq (`empty_rescan_request_armed seq=N`). It is kicked by a message
  posted at arm time, so it runs right after Invoke returns. Retries come
  from a 100ms UI timer, a watchdog thread that posts a kick every 150ms
  (WM_TIMER can be starved by posted wakes), every top-level message, and
  busy-peer WM_GETOBJECT. Kicking stops when Dart acks that seq
  (`emptyRescanAck`, or `dart_empty_rescan` after this request's
  `kick_session_begin` marker), and gives up after 60s. Kicks never run
  inside Invoke. Every skip logs its reason once per request
  (`kick_empty_rescan_skipped_<reason>`). The callback ordering is fixed
  too, so `notify_empty_rescan` now appears, but it only re-arms (it is
  idempotent).
- Dart dedupes by seq (`EmptyRescanRequests`), so a re-sent kick never
  starts a second Rescan all. A request that lands while Rescan all is
  already busy still runs the sync Epic fixture import.
- Breadcrumbs are opened shared (`_wfsopen`, `_SH_DENYNO`). `_wfopen_s` denied
  writers while another reader or writer had the file open. The session marker
  is now appended instead of truncating, so the pre-Invoke chain stays in the
  file.
- Unchanged: the busy-peer sequence (GetPatternProvider Reveal, deferred
  dump-cancel, Confirm hold, post-Invoke Flush). The M61 PickingFile drain
  gate is kept: while Open is modal, a kick sends the request without a
  forced drain, and WM_ENTERIDLE never kicks.

CI adds `tool/windows_empty_rescan_stress.ps1`: 10 iterations, without
resetting the breadcrumb file. Each iteration runs a noise process (Settings
open and close, a launch and return, and a full Rescan all through the same
peer). Then it relaunches on a fresh empty profile with the Epic fixture,
repeats Settings and launch-and-return, and Invokes. An empty Rescan all
cannot stay empty on the runner, because the Xbox scanner imports its AppX
packages, so the same-process second Invoke is an Ally checklist gate only. Each iteration must populate within 90s with
path=rescan. Every third iteration makes no UIA call after Invoke and must
show a non-GETOBJECT first kick. The others must see `library-rescanning`.
Checklist: `docs/proof/m66-ally-checklist.md`.

### M67-core Recents (iisu parity gap #3)

Every successful launch is recorded, and the D / menu drawer lists the last
20 games, most recent first.

- Recording. `LibraryController.launch` records on `LaunchSuccess` (Home,
  Library, folder, search, Recents itself). Bare Enter on Windows launches
  natively without Dart, so the runner now sends `launchedFocused(path)`
  after a successful `LaunchFocused`, and Dart maps the path back to the
  focused game. The runner also sends `gameSessionEnded` when a tracked
  `.exe`/`.lnk` exits, whatever the restore-on-exit setting, and that sets
  `endedAt` on the latest entry. Store URIs have no session end.
- Storage. `recents.json` (`{"version":1,"entries":[...]}`), separate from
  `library.json`, because `_commit` writes the library synchronously on the
  UI thread. Reads and writes run in an isolate; a write goes to
  `recents.json.tmp`, then rename. Writes are coalesced.
- Gating. `RecentsStore.active` uses the art gate: no scan busy and a
  non-empty library. While inactive the store does no IO and queues
  launches. Nothing runs on the scan or commit path, or on an empty library.
  On activation it loads, then prunes entries whose game is gone. Rescan
  all asks for a prune when it ends, and Remove forgets the game at once.
- UI. The drawer rows show M65 cover art (or the icon / placeholder face),
  with D-pad up/down and A launching through `_launch`. Home pins are
  untouched. Settings has "Clear Recents". Opening the drawer clears the
  runner's Enter mirror (like the other overlays), so bare Enter launches
  the selected row instead of the focused Library game.
- UIA. `recents-open` (Button, Invoke opens the drawer when no overlay is
  open) and `recents-state` (Text, Name `count=<n> first=<name>`). Both are
  hidden until the store has loaded. Updates carry a seq, like
  `game-art-state`. `settings-clear-recents` (Button) shows with
  `settings-autostart` while Settings is open, and Invoke clears Recents.
- Settings D-pad (Ally FAIL @ bd112db: Clear Recents was unreachable).
  Settings is a focus scope. D-pad and arrow keys walk its rows in reading
  order, and A or Enter activates the focused row. Recents is the first
  section, and the close icon is out of traversal, so a fresh Settings
  open plus `{DOWN}` `{ENTER}` clears. A with no row focused does nothing
  (M71; it used to close Settings, so an Enter sent right after opening
  handed the next Down + Enter to the Library, which launched a tile). B or
  Esc close Settings. Settings opened through its UIA peer never cleared the runner's
  Enter mirror, so bare Enter ShellExecuted the focused game. Now any frame
  where the overlay state changed re-syncs the mirror (cleared while any
  overlay is open, restored when the last one closes).
- `HOMEDECK_STORES_FIXTURE_ONLY=1` (test only) turns off real store
  discovery: every scanner's registry and default roots, the Start menu,
  the configured ROM folder, and registry art roots. Only the
  `HOMEDECK_*_ROOT` fixtures are scanned. Unset, nothing changes.
- Fix found by the stress script. After a Library remove, focus was the
  removed id (or nothing), so with one game left the D-pad stepped off
  both edges and could not reach it. Now a D-pad press with no focused
  tile in the grid focuses the first tile.
- UIA peer lifetime (Ally FAIL @ 59b3611). Opening Settings from a Library
  folder game sometimes lost `settings-clear-recents`, and a tree query
  once returned E_UNEXPECTED with two ~1s WM_NULL stalls. Every hide used
  to DestroyWindow the peer and every show created a new HWND, so opening
  and closing Settings from a folder tore down and rebuilt about eight
  peers while a UIA client could be walking the tree. Invoke and Toggle
  also ran their callbacks (peer show/hide, channel calls) inside the UIA
  COM call. Now `SettingsUiaPeer` HWNDs are created once and only hidden
  (SW_HIDE drops them from the tree). Show and hide are no-ops when the
  state is unchanged. Invoke and Toggle post a message to the peer's own
  HWND and run the callback from there, guarded against re-entry. The
  M60 empty-rescan and busy peers are unchanged.
- The stall itself. The stress below reproduced exactly one ~1s hung
  WM_NULL probe on every Settings close (Esc), never on open. Close plays
  the "back" UI click, and audioplayers runs Media Foundation stop /
  setSource / play on the platform thread, which is also the Dart UI
  thread. While it waited, UIA calls queued behind it (a 6-element
  FindAll took 1.2–1.5s). On Windows the ticks now go to the runner
  (`playClick`), which plays a cached WAV with async PlaySound; a missing
  audio device is ignored rather than falling back to the plugin.
- Peer swap overlap. UIA walks HWND children on the client side, so a
  walk racing the same-instant "show settings-open, hide
  settings-clear-recents" could see neither. Outgoing Settings peers now
  hide 250 ms after the incoming ones show (a show cancels a pending hide).
- One Enter, one launch. In the Recents drawer a single Enter launched the
  row and then the focused Library game (a CI trace showed Alpha then
  Bravo 1–5 ms apart). The keyboard hook runs HandleEnter, finds the
  mirror empty, asks Dart, and lets the key through. Dart launches the row,
  closes the drawer and restores the mirror, and then the same press
  arrives as WM_KEYDOWN on the top-level window, where HandleEnter ran
  again and ShellExecuted the restored path. The window path now skips a
  press the hook already handled. Dart also drops a confirm from the other
  source (runner `launchFocused` vs Flutter Enter) within 300 ms of one
  that ran; a native request that does nothing (most overlays) does not
  count.
- Keys right after opening Settings (Ally FAIL @ a6ab566). From a focused
  Library tile, an immediate bare Enter after Invoking `settings-open`
  launched the tile, and an immediate Down + Enter did not clear. The
  Invoke work is posted, and the runner's low-level hook runs ahead of
  posted messages, so Enter still saw the tile's mirrored path. Now
  `settings-open` Invoke sets the runner's `settings_opening_` flag
  synchronously, and while it is set Enter posts `confirmFocused` instead of
  launching. It clears when Dart empties the launch mirror for the open
  Settings (an overlay), or after 2 s. In Dart, Settings
  D-pad / confirm actions that arrive before the Settings rows exist are
  queued and replayed in order once they do (one per microtask, so a
  queued Down's focus move lands before a queued Enter).
- M68 detail page. Details (`-`, gamepad Back) on a Recents row closes the
  drawer and opens that game's detail page (B returns to the focused tile,
  not the drawer). The page's "Last played" is the newer of the store's
  value and the game's Recents entry (session end when tracked, else the
  launch), so native games show it too.

CI adds `tool/windows_settings_transition_stress.ps1`: 20 Settings open /
close cycles from a focused Library folder game and 20 from Home. Every
poll during a transition is a whole-tree FindAll. It asserts that
`settings-clear-recents` is findable whenever `settings-open` is hidden,
that the folder and focused game survive each close, that there are no UIA
errors, and that a background WM_NULL prober (250 ms cadence, 1000 ms
timeout) sees no hung probes.

CI adds `tool/windows_recents_smoke.ps1`: with a fixture-only profile, an
M60 Invoke populates via path=rescan, then two Start Menu fixture games
(tiny exes that exit after 4s) are launched with Enter from the Library
folder. `recents-state` must read `count=2 first=Recents Game Bravo`, and a
drawer relaunch of Alpha flips it. The order must survive a restart. The
empty-rescan stress now runs fixture-only and adds a same-process second
Invoke in every iteration: remove both games with Delete + Enter, then
Invoke again. It must populate via path=rescan with a higher seq, and both
acks must be `via=channel`. Checklist: `docs/proof/m67-ally-checklist.md`.

### M68-core Full-screen game detail page

Parity gap 4: Details was a small action card. M68 replaces it, for games,
with a full-screen page (`lib/ui/game_detail_page.dart`).

- Same entry points as the old card: Select / View, bare `-` (runner hook),
  and the tile menu's Details, from Home or a Library folder. Now Playing
  and the tile menu's other actions keep the old card.
- The page is an overlay. Tab, Library folder, page and focused tile are not
  touched while it is open, so B / Esc / Back returns to the exact tile and
  page. Unpinning from Home closes onto the first Home tile, since the tile
  is gone.
- Content: the M65 hero as a full-bleed backdrop and the cover, title,
  source (store id, or `rom`) and platform, install path, last played and
  total play time (no row when the store has none). Actions Play, Pin to
  Home / Unpin from Home, Remove from Library and Back sit in one D-pad row
  (left / right and up / down both move). A runs the selected one.
- Play calls the normal `_launch` (Enter and UIA `game-detail-play` run the
  same call), so the launch path (fullscreen, restore, music duck, Recents)
  is unchanged. The page closes as soon as the launch call has returned
  (before the music duck and fullscreen), so closing it never races the
  launch. Remove closes the page and opens the existing Remove confirm.
- Extra metadata is read only when the page opens and never while a scan or
  commit is running. `GameDetailInfoLoader` runs one `runInIsolate` hop
  (M63 rule) per Steam game and caches the result. For Steam it reads
  `appmanifest_<id>.acf` (install path) and every
  `userdata\<user>\config\localconfig.vdf` (`LastPlayed`, `Playtime`, the
  newest user wins), from the same roots as the Steam scanner. Other stores
  show the launch target as the path and no play time.
- Enter used to reach Dart twice (the runner's launch request plus
  Flutter's own key), sometimes far enough apart to toggle Pin back. While
  the page is open the runner consumes Enter and posts one confirm. The
  page also ignores a second confirm within 450ms (the window before the
  runner learns the page is open) and a pin toggle while one is running.
- UIA (native runner peers, x slots 30–34; M69 setup uses 20–24): `game-detail-open` (Invoke opens
  the page for the focused game, visible when a game is focused and no
  overlay is open), `game-detail-state` (Text,
  `game=<name> source=<store> pinned=<yes|no>`), `game-detail-play`,
  `game-detail-pin` and `game-detail-back`, visible only while the page is
  open. Updates carry a seq and the runner drops stale ones. The peers start
  hidden, so an empty library never calls the runner. Peer callbacks only
  post a channel message; nothing is destroyed inside Invoke.

CI adds `tool/windows_game_detail_smoke.ps1`: Start Menu fixture shortcuts
to `.cmd` scripts that write a marker when launched. It opens the page from
a Library folder through UIA and through `-`, checks `game-detail-state`,
toggles the pin both ways, goes back to the same tile and page, launches
via Play (key and UIA) and checks only that game's marker, and repeats the
open and back on Home. A Steam fixture launched through a fake HKCU
`steam:` protocol handler checks UIA Play, Enter on the page and Enter on
the tile each launch the right `steam://rungameid` once. Checklist: `docs/proof/m68-ally-checklist.md`.

Steam-phase flake (main 3d50cdc, dfccf5c): product race, not the harness.
After UIA Play, `_launch` ducks the music (a 400ms fade). The fake handler's
console took focus and gave it back inside that fade, so the focus listener
unducked. `_fadeTo` cancelled the duck's timer without completing its future,
so `_launch` never returned, Play stayed busy, and Enter on the reopened page
was dropped (then Back and tile Enter failed behind the still-open page). A
superseded fade now completes; Play is busy only until the launch reaches the
runner; Play's close runs once. The trace logs `detail_play_begin` /
`_launched` / `_end` / `_dropped` and `music_fade_superseded`, and the smoke
checks every detail Play's path ends with none dropped. Real Steam keeps focus
past the fade, which is why the Ally never showed it.

Follow-up (Ally, b574e64): once the superseded duck returned, it went on to
pause the player after the unduck had resumed it, so menu music stayed
silent after a game. Every duck / unduck now bumps a generation, and a
superseded step stops: a duck does not pause, an unduck does not fade up.
After every fade (done or superseded) and every play / pause / resume / stop
the trace logs `music_<event> playing=<bool> volume=<0-1> ducked=<bool>`, and
the runner shows the same text in the `music-state` Text peer (x slot 40).
The detail smoke records `music-state` before the first Steam launch and
requires the same value after each return to HomeDeck.

That check also caught a second way to stay ducked (on main too): a window
blur / lifecycle inactive arrived while HomeDeck stayed the foreground app
(the harness re-activating an already active window), and no focus event
followed, so the music never unducked. Blur and inactive now duck only when
the runner's `isForeground` (any HomeDeck window in front) is false and no
focus / resume arrived meanwhile; paused / detached still duck.

Ally (82595cf): that filter let music play under a native game. The blur was
checked while HomeDeck was still in front and nothing checked again once the
game window took the foreground (a stray focus had unducked). A Recents
launch also once stayed ducked after a return with no focus event. Music now
follows the real foreground: every launch ducks explicitly (Dart `_launch`
and the runner's native Enter), focus / blur / lifecycle changes check
`isForeground` at 0, 250ms and 1s, and a 1s poll ducks when another app is in
front and unducks when HomeDeck is (no focus event needed). A launch duck is
held 6s while HomeDeck is still in front, so a game that starts slowly does
not get menu music. The detail smoke's Charlie fixture now keeps a visible
window for ~6s: music must read ducked 3s after its detail Play and return
to the pre-launch `music-state` after it exits.

Ally (1d332c8): bare tile Enter on a Steam game sent two `steam://rungameid`
requests every time (on main too; earlier smokes counted processes, and
Steam usually folds the second into the running game). The keyboard hook ran
the mirrored launch inside the hook: ShellExecute of the Steam handler plus
the fullscreen switch (it waits for a resized frame) overran the LL-hook
timeout, so Windows also handed the same Enter to Flutter, which launched
the focused tile again. Once a Recents drawer Enter also doubled: under the
drawer the mirror is empty, so the hook asked Dart to confirm without
consuming the key, and Flutter's own copy came more than 300ms later. Now
the hook only posts `WM_HOMEDECK_LAUNCH_FOCUSED` (a snapshot of the mirror)
and consumes Enter; the launch runs on the UI thread. With the drawer open
(Dart sends `drawerOpen` with the Recents peers) Enter posts one consumed
`WM_HOMEDECK_CONFIRM`, like the detail page and Search. As a backstop,
`Launch()` drops the same path again within 1.5s of dispatch and traces
`launch_dedup_dropped path=...` (every dispatch traces `launch_dispatch`).
The detail smoke holds every launch 1.2s (`HOMEDECK_LAUNCH_DELAY_MS`, read
only by the runner) like the Ally's Steam handler; UIA Play, detail Enter,
tile Enter and Recents drawer Enter must each reach the fake handler once,
with no `launch_dedup_dropped`.

### M69-core First-run setup

Parity gap 5: a new Ally user landed on empty Home and had to find Rescan
all. M69 adds a controller-driven setup on first launch: welcome → stores
→ scan → pins → start at sign-in → Home.

- When it shows. `setup.json` in the support directory holds
  `{"completed": bool}`. No file means setup was never seen: it shows,
  unless the library already has games (an install from before M69), which
  is marked done silently. `completed: false` (Settings "Run setup again",
  or a quit mid-setup after a re-run) shows it again. Finish and Skip write
  `completed: true`.
- Bypass. `--skip-first-run` or `HOMEDECK_SKIP_FIRST_RUN=1` skips the
  decision entirely: no read, no write, straight to Home. Every CI smoke
  except the first-run one runs with the env set at job level, and the Ally
  M60 harness must pass one of them (it deletes AppData and expects the
  empty Library with `library-empty-rescan`).
- Setup replaces Home instead of overlaying it (`HomeDeckApp` swaps the
  `home:` widget). While setup is up, Home is not mounted, so none of its
  scan, empty-rescan, art or Library-peer wiring runs, and the runner's
  bare scan keys (`s`, `e`, …) hit null handlers. Home's code changes are
  one constructor parameter that feeds the Settings row. The native
  force-wake drain and the empty-rescan kick chain are untouched.
- The screens swap in one frame, so the incoming screen starts before the
  outgoing one disposes. Native callbacks are already cleared by identity.
  The gamepad is shared through `SharedGamepad` views, so the outgoing
  screen's `stop()` cannot detach the incoming screen. Setup starts its
  gamepad, clears the runner's Enter mirror (so Enter cannot ShellExecute a
  game Home left mirrored) and publishes its peers after the first frame,
  which is after the old screen's dispose.
- Input. D-pad / arrows move, A / Enter selects, B / Esc goes back a step,
  Start is Next. On Windows the runner hook consumes arrows (`nudge`) and
  Esc (`dismissOverlay`). One Enter reaches Dart up to three times: as
  `launchFocused` from both the hook and the window procedure (the mirror is
  empty) and as a key event. Only the first within 250ms acts; otherwise a
  toggle flips twice and looks dead.
- Stores. Detected stores start ticked. Detection checks whether any root
  the scanner would read exists (the scanners' own candidate-root lists,
  including the `HOMEDECK_*_ROOT` fixtures), off the UI isolate, with no
  registry reads or walks. A Steam install found only through the registry
  is not pre-ticked; the user can tick it.
- Scan. The ticked stores run in Rescan all order (Start Menu last) through
  the same `LibraryController.import*` calls, so discovery and icon writes
  stay off the UI thread (M63). Art stays inactive until the scan is done
  and the pins step is up. When the scan ends, setup moves to the pins step
  by itself. B and Skip are disabled while it runs.
- Pins. A grid of every Library game with M65 cover art (placeholder while
  pending). Up to 15 picks (Home page 1). Games already on Home show a Home
  badge and cannot be unpicked here. Finish pins them in pick order.
- Start at sign-in defaults off (the current setting on a re-run). Finish
  writes the preference only. Home's existing launch-time sync writes or
  removes the Run value from it, exactly as Settings does.
- Skip finishes with defaults: no new pins, sign-in setting unchanged.
  Games a scan already imported stay in the Library.
- UIA. Native peers `setup-state` (Text, Name
  `step=<welcome|stores|scan|pins|autostart> stores=<ticked> pins=<picked>`),
  `setup-back` (not on welcome), `setup-skip` and `setup-next` (not while
  scanning). While setup shows, the runner hides `settings-open` /
  `settings-autostart`. `settings-run-setup` shows with Settings open. Invoke
  posts `setupPeer` (`next` / `back` / `skip` / `run`) to Dart.

CI adds `tool/windows_first_run_smoke.ps1`. It uses a fresh profile with no
bypass and fixture stores (Epic, and Steam with art, plus an empty Start
Menu root). It goes welcome → Esc back → stores, toggles a store off and on
with Enter, scans to pins, picks 2 with Enter / {RIGHT} / Enter, leaves
autostart off (no Run value) and finishes. It then checks that library.json
has the 2 pins and that {RIGHT} on Home lands on the first one, relaunches
(no setup), re-runs from `settings-run-setup` (Back, then Skip, pins kept),
relaunches again, and finally checks that the bypass on a fresh profile goes
straight to Home without writing `setup.json`.
Checklist: `docs/proof/m69-ally-checklist.md`.

### M70-core Global Search with the D-pad and an on-screen keyboard

Parity gap 7: Search (Y) filtered games and folders, but A only opened the
first hit and there was no way to type with a controller. Worse, on
Windows the runner hook ate most bare letters (`s` scanned Steam, `a`
opened Add, Backspace asked to remove), so even a physical keyboard could
not type most queries.

- Model. `SearchSession` (`lib/core/global_search.dart`) holds the query,
  the results, the focused result and the keyboard cursor. The index
  (every folder then its games, in Library order, with a letters-and-digits
  key per title) is built once when Search opens and again only when the
  library state changes. Keystrokes update the query at once; filtering
  runs 120ms after the last keystroke. Moving or activating flushes a
  pending filter first, so A right after typing acts on the new list.
  Matching ignores case, spaces and punctuation ("half life" finds
  Half-Life). Titles that start with the query come first, then titles
  that contain it, each in Library order.
- On-screen keyboard: digits, QWERTY rows, then Space / ⌫ / Clear / Done.
  It shows when Search opens from the controller (XInput Y, `search-open`)
  or while a controller is connected. Moving up or down clamps the column
  to the shorter row; edges stop. A presses the key, X deletes, Y types a
  space, Done or B hides the keyboard. LB / RB always move the focused
  result, so a user can type and pick without leaving the keyboard.
- Without the keyboard: D-pad up / down (and PageUp / PageDown) move the
  focused result, A opens it, `-` / View opens the M68 detail page for it
  over Search (B on the page comes back to Search; Play there closes
  both), Y brings the keyboard back, X deletes, B closes Search.
- A game result launches through the normal `_launch`. Search closes first
  and focus goes back to the tile that had it before Search opened (the
  runner's Enter mirror too). A folder result closes Search, switches to
  the Library tab and opens that folder on its first game. B always closes
  the keyboard first, then Search, restoring the old focus.
- Typing on Windows. While Search is open (the `search-state` peer has a
  Name) the runner hook sends bare letters, digits, space and Backspace to
  Dart as `searchChar` instead of their bare-key actions, and consumes
  them. The window procedure does the same for keys posted to the
  top-level HWND. Arrows, Esc and `-` keep their existing messages
  (`nudge`, `dismissOverlay`, `openDetails`), which Dart routes to Search.
  Other hosts type through `HardwareKeyboard`, and the HomeScreen shortcut
  map shrinks to Enter / Esc / `-` / gamepad keys while Search is open, so
  `x`, `m`, `a`, … cannot also fire their shortcuts.
- One confirm acts once. While Search is open the runner consumes Enter and
  posts a single `confirmFocused` (the mirror is cleared anyway), so the
  hook, the window procedure and the key event cannot all deliver it.
  Opening a result also ignores another confirm for 450ms, so a late copy
  cannot launch the tile that just got focus back. On the keyboard only an
  echo within 80ms is dropped (not the usual 220ms), so a quick "oo" still
  types twice.
- UIA (native runner peers, x slots 50–56; setup uses 20–24, detail
  30–34): `search-open` (Invoke opens Search with the
  keyboard; visible while nothing is open), `search-state` (Text,
  `query=<q> results=<n> focused=<name> keyboard=<on|off>[ key=<k>]`),
  `search-result-activate`, `search-result-next`, `search-result-previous`,
  `search-result-detail` and `search-back`. There is no peer per key: the
  harness types the way a controller does, arrows to the key and Enter,
  reading `key=` from `search-state` after each step, or with bare letters
  for the physical-keyboard path. While a detail page is on top of Search
  the Search peers hide and the hook stops taking letters.
- Results draw the M65 cover (or the tile icon) at 96px decode width in
  fixed-height rows, so a big library list is lazy and the focused row is
  scrolled into view without measuring.

CI adds `tool/windows_search_smoke.ps1`. Start Menu fixture: Moon Kart,
Moon Kart Turbo and Sun Kart, `.cmd` shortcuts that write a marker. From
Sun Kart in the Native folder it opens Search through `search-open`, types
"moon" on the on-screen keyboard with arrows and Enter only, B hides the
keyboard, {DOWN} picks the second result and {ENTER} launches exactly Moon
Kart Turbo once. Focus is back on Sun Kart, and Enter there launches Sun
Kart. It then checks B order, types "sun kart" with bare letters (no scan,
no Add dialog, app count unchanged) and launches through
`search-result-activate`, opens the Native folder from a result, and opens
and closes the detail page from a result. WM_NULL probes run throughout,
and no probe may hang. Checklist: `docs/proof/m70-ally-checklist.md`.

### M71-core Appearance panels take effect

Parity gap 6: every Appearance panel stored a preference and changed nothing
on screen. M71 wires them to the UI, persists them in `library.json` and
reads them back on launch.

- One model. `HomeDeckState.appearance` (`AppearancePrefs`: preset, accent,
  background, text, blur strength, selection style and ring colours) joins
  the existing flat keys (`glassBlur`, `fontSelection`,
  `backgroundOpacity`, `dynamicBorders`, `darkModePlatformIcons`,
  `heroesEnabled`). The old `themeEditorHints` / `selectionGradient`
  booleans are dropped. `HomeDeckAppearance` (`lib/core/appearance.dart`)
  derives what widgets need. `HomeDeckApp` rebuilds the `ThemeData` from a
  `ValueNotifier` only when the look changes, and hands it down through
  `AppearanceScope`, so focus moves never rebuild the theme.
- Panels. The nine panel files became one `AppearancePanel` with row
  lists per kind. The D-pad moves rows, left/right steps a value, A applies,
  B closes. Home owns the selected row so the controller works (before, Home
  swallowed arrows and Enter while a panel was open). Opening a panel clears
  the runner's Enter mirror, so a native Enter cannot ShellExecute the game
  behind it. One Enter can reach Dart three times (hook, window procedure,
  key event), so panel confirms have their own 450ms guard and act once.
- Theme editor: five presets (HomeDeck, Sunset, Forest, Sakura, Mono) plus
  accent, background and text swatches. Editing a colour makes the preset
  "Custom". Accent drives the colour scheme, dock indicator, focus ring and
  badges. Background tints the backdrop. Text colours the clock and titles.
- Fonts are bundled only (no system fonts, no download): System, Cal Sans
  and Nunito ("Rounded"), both SIL OFL 1.1 (`assets/fonts/OFL-*.txt`).
- Glass blur on/off and Low/Medium/High (sigma 6/10/16; 16 is the cap).
  Every glass surface (dock, overlay sheet, glass panels) uses
  `BackdropFilter.grouped` under one `BackdropGroup`, so the backdrop is
  read once per frame. While an overlay is up the dock drops its own
  filter, leaving one filter on screen. Blur off swaps in an opaque fill.
- Selection gradient: Sweep (the animated M-series ring), Gradient (static
  two-stop) or Solid, with a start colour (default follows the accent) and
  an end colour. The sweep animation runs only on the focused tile.
- Background opacity is how far the hero / backdrop is dimmed: a black
  scrim at `value × 0.9` (0% = art at full strength, 100% = nearly black).
  The default 25% makes the backdrop a little darker than before M71.
- Dynamic borders: the focused game's ring takes a colour from its cover
  (or hero). The engine decodes a 16 px thumbnail
  (`ImageDescriptor`/`instantiateCodec(targetWidth: 16)`, IO and raster
  threads), then a saturation-weighted mean with a lightness clamp. Results
  sit in a 256-entry LRU; only the newest request is sampled, so a fast
  D-pad sweep samples the tile it stops on. Sampling waits while a scan is
  running (same `art.active` gate as M65, so M60 rescans are unaffected).
- Platform icons: a small store / console badge (STEAM, GOG, EPIC, …, SNES)
  on each tile, on by default.
- Layout: Standard only. Carousel and XMB are listed as "Coming soon" and
  cannot be picked; an old `layoutSelection` of either loads as Standard.
- UIA (x slots 60–68). `appearance-state` (Text) Name is
  `accent=#RRGGBB font=<id> blur=<sigma|0> gradient=<style>
  bgopacity=<n> borders=<on|off> icons=<on|off> preset=<id> bg=#RRGGBB
  text=#RRGGBB ring=<#RRGGBB|theme>`; `ring` is the sampled colour of the
  focused tile when dynamic borders are on. Invoke peers:
  `appearance-accent-next` (next preset), `-blur-next`
  (Off → Low → Medium → High → Off), `-bgopacity-next`, `-gradient-next`,
  `-font-next`, `-borders-toggle`, `-icons-toggle` and `appearance-reset`
  (all appearance settings back to defaults). Invoke posts `appearancePeer`
  to Dart. The force-wake drain and the empty-rescan kick chain are
  untouched.
- Settings is a solid panel in the theme background (lifted 10% toward
  white), not white. Its labels, hints and headings use the theme text and
  accent, falling back to white or near-black when they would read below
  WCAG AA 4.5:1 (`readableOn` in `lib/core/appearance.dart`). The other
  overlays were already dark glass with light text.
  `test/ui/settings_contrast_test.dart` renders Settings under every preset
  and checks each label against the panel.
- Settings keeps the keys from the moment it opens (Ally FAIL @ 15056df:
  Settings opened from a focused Library tile, an immediate Enter, then
  Down + Enter launched the tile behind it). The immediate Enter found no
  focused row and closed Settings, so Down + Enter went to the Library.
  A or Enter with no row focused now does nothing. Widget tests cover the
  key path and the runner path (`confirmFocused` + `nudge`), and
  `tool/windows_settings_focus_smoke.ps1` repeats the exact sequence five
  times in CI against a fixture launch counter.

CI adds `tool/windows_appearance_smoke.ps1`, which runs on a 56-game Steam
fixture with art (`HOMEDECK_STORES_FIXTURE_ONLY=1`, so no real store games):

- In a folder with a Solid (static) ring, it Invokes accent, then blur
  with Settings open, then background opacity. After each it checks
  `appearance-state` and a sampled pixel diff.
- It checks `library.json`, relaunches, and checks that the state is the
  same.
- It turns dynamic borders on and D-pads through the whole folder with
  WM_NULL probes: 0 may hang.
- It resets.

Focus-move latency (key to `game-art-state` Name) is sampled with blur 16,
with blur 16 plus borders, and with defaults. The appearance runs must stay
within 1.5× + 150ms of defaults. On the hosted runner all three read about
1.85s, so the absolute figure is the harness's, not the app's. Checklist:
`docs/proof/m71-ally-checklist.md`.

### M72-core Launch off the UI thread

On the Ally X every `steam://rungameid` launch froze the window for about
1s (WM_NULL probes timed out at 1002–1008ms; local .exe launches did not).
`HomedeckWin32::Launch` called `ShellExecuteExW` on the UI thread, and for
a protocol handler the shell resolves and runs it (Steam's IPC) before it
returns.

- Every launch (URI, .exe, .lnk) now runs `ShellExecuteExW` on its own
  short-lived worker thread, in an STA (`CoInitializeEx` apartment-
  threaded, OLE1 DDE off) with `SEE_MASK_NOASYNC`, since the thread ends
  right after. The worker posts `WM_HOMEDECK_LAUNCH_DONE` (result and
  hProcess) back to the UI thread, which starts the process watch for a
  local .exe / .lnk (URIs close the handle and are never watched) and
  only then reports. Everything that followed the launch result still
  follows it, in the same order: the Enter-mirror path notifies
  `launchedFocused` (Recents) and enters fullscreen on launch; the Dart
  path's `launch` method call now answers when the worker reports, so
  Dart sees one result and runs Recents, the music duck, fullscreen and
  the M68 detail close after it, as before.
- One confirm, one launch. While a launch is in flight the runner drops
  any new one: Enter on a mirrored tile is consumed and does nothing
  (`launch_dropped in_flight path=native`), and a `launch` method call
  fails with `launch_in_flight`, which Dart maps to a new `LaunchInFlight`
  outcome (no Recents, duck, chrome or error dialog, and no fallback to the
  FFI ShellExecute). `LibraryController.launch` drops a second Dart launch
  the same way before it reaches the runner (`path=dart`). The old Enter
  rules (M61 hook-pending, M67 `settings_opening_`, M68 consume, M69
  act-on-first, M70 Search routing) run before this and are unchanged. A
  launch that has not reported after 15s is treated as stale (a hung
  handler) so HomeDeck cannot lock out launches for good.
- M68 fix (#77) on top: the hook still only posts
  `WM_HOMEDECK_LAUNCH_FOCUSED` and consumes Enter; the UI thread now hands
  that launch to the worker (`LaunchMirrored`, shared with the window
  procedure's Enter). #77's backstop stays in `Launch()`: the same path
  again within 1.5s of its dispatch is dropped
  (`launch_dedup_dropped path=...`). The stamp is the dispatch time, so a
  duplicate is caught even while the first launch is still in
  ShellExecute; a launch that reports failure clears it so a retry runs.
  Both drops (in flight, duplicate) return without a result, so Dart gets
  `LaunchInFlight` and records nothing.
- The 1.5s any-path guard on mirrored Enter (from the M71 Enter-guard
  branch) is kept, because the in-flight drop and the same-path dedupe do
  not cover its case. When the UI thread is busy past the LL-hook timeout,
  Windows redelivers the Enter as `WM_KEYDOWN` after the hook already
  posted `WM_HOMEDECK_LAUNCH_FOCUSED`. Posted messages run first, so the
  launch has already dispatched; a fast local launch may also have
  reported, ending "in flight". If Dart has meanwhile moved the mirror to
  another tile (a nudge, or the Recents reorder), the path differs and the
  dedupe misses it, so that tile would launch. `LaunchFocused` (the
  window-procedure Enter only; the hook path is a first delivery) now
  drops a mirrored Enter within 1.5s of any dispatch
  (`launch_focused_guard_dropped`). The guard is stamped at dispatch and
  cleared when that launch fails.
- A failed mirrored launch still falls back to Dart (`launchFocused`), as
  when `Launch` returned false; Enter is now consumed either way.
- Foreground: `AllowSetForegroundWindow(ASFW_ANY)` on the UI thread before
  dispatch, again when a successful launch reports, and again when an
  in-flight Enter is dropped (input cancels the grant), so the game or the
  store client can take the foreground from a launch that ran on a
  background thread.
- Trace (`homedeck-m63-scan-trace.txt`, written by the runner):
  `launch_dispatch path=<uri|exe> thread=worker ms=<n> target=<path>`
  (UI-thread time to dispatch), `launch_result ok=<bool> ms=<n>` (time in
  ShellExecuteExW on the worker), `launch_dropped in_flight
  path=<native|channel|dart>` and `launch_dedup_dropped path=<path>`.
- CI-only environment knobs, read at each launch: `HOMEDECK_LAUNCH_SYNC=1`
  runs ShellExecuteExW on the UI thread as before (`thread=ui`), and #77's
  `HOMEDECK_LAUNCH_DELAY_MS=<n>` (up to 5s) sleeps before it on whichever
  thread runs it (the worker, normally). The delay stands in for Steam's slow handler:
  an HKCU command handler, however slow, returns from ShellExecuteExW as
  soon as CreateProcess does, so it cannot stall the old code by itself.

CI adds `tool/windows_launch_thread_smoke.ps1`. A fake HKCU `steam:`
handler (a GUI exe) logs the URI, sleeps 2s and starts a fixture window
that activates itself. A control run with `HOMEDECK_LAUNCH_SYNC=1` and a
2s delay must time out at least one WM_NULL probe (250ms timeout, every
100ms), which proves the probe sees the stall. With the worker, and
HomeDeck already fullscreen (F11, so the probes measure the launch and
not the fullscreen-on-launch resize, which can take ~250ms on the CI
runner after the result): tile Enter plus a second Enter 500ms into the
launch, then UIA detail Play,
each with zero probe timeouts, one `launch_dispatch thread=worker`, one
URI, exactly one fixture process and the fixture window in the
foreground. A local .lnk fixture launches on the worker, enters
fullscreen, and on exit the watch restores windowed chrome, the
foreground and Recents `endedAt`. A last phase launches local tile A
(no delay) and, once it has reported, moves the mirror to tile B (a
different exe) and posts a raw `WM_KEYDOWN` Enter, as a redelivery
arrives. Within 1.5s it must be dropped by the guard (A only); after 1.5s
the same post must launch B. Checklist:
`docs/proof/m72-ally-checklist.md`.

### M73-core Collections (iiSU parity gap 8)

Named collections of games, shown as their own Library folders.

- Model. `CollectionsStore` (`lib/core/collections.dart`) holds
  collections in creation order: an id (`c1`, `c2`, …), a name and the
  game ids in the order they were added. A game can be in any number of
  collections and stays in its store / console folder too.
- Storage. `collections.json` (`{"version":1,"collections":[...]}`), next
  to `library.json` and `recents.json`. Same pattern as M67 Recents: read
  and written in an isolate, written to `collections.json.tmp` then
  renamed, writes coalesced, and no IO while the store is inactive (the
  art gate: no scan busy and a non-empty library). So nothing runs on the
  scan / commit path or during the M60 empty rescan. Edits wait until the
  first read; the UI only offers them then.
- Drop-out. Library Remove forgets the game in every collection at once.
  On activation and after Rescan all the store drops ids that are no
  longer in the library (never against an empty library).
- Names. Up to 32 characters, trimmed, with `"` and `|` dropped (they
  delimit names in `collections-state`; the keyboard cannot type them,
  but a hand-edited `collections.json` could). An empty name becomes the first
  free "Collection N". Names must stay unique among Library folders: a
  name whose folder slug matches a store / console folder (Steam, Native,
  …) or another collection gets " 2", " 3", … appended. HomeScreen finds
  folders by title, so the store / console code paths need no change.
- Library. `libraryFolders(mode)` is `librarySections(mode)` plus one
  section per collection, after the store / console folders, in both
  By console and By app. Store / console reorder (M38) and the M64 paging
  keep using `librarySections`, so collections never take part in folder
  swaps. The folder tile shows the box art of the first games (one cover
  full-bleed, a 2×2 mosaic from four) and a bookmark badge. Inside, A
  launches through `_launch`, `-` opens the M68 detail page, B returns to
  the same tile, and LB / RB / paging work as in any folder. An empty
  collection shows a hint.
- Controller path:
  - Tile menu: Start / `+` / `=` opens it with no row selected. Up / Down
    walk the rows (Down from none is the first row, Up from none the
    last; no wrap), A / Enter runs the selected row, B closes. A with no
    row selected does nothing, the same rule as Settings (it used to
    close the menu, and a late copy of the Enter could reach the tile
    behind it). A row's press counts as a confirm for the 450 ms guard
    below, so a late copy cannot act on the sheet the row opens (Add to
    collection → New collection). So Add to collection works from any
    Library or Home tile on the controller alone.
  - Add: the M68 detail page has a new action, "Add to collection",
    between Pin and Remove (Right ×1 is still Pin; Left from Back is still
    Remove). It opens a picker: "New collection", then every collection,
    with a check on the ones holding the game. A on a collection adds the
    game; on a checked one it asks to take it out (see Remove).
  - New: the picker's first row opens the name keyboard (the M70 layout,
    now a shared `OnScreenKeyboard`). The cursor starts on Done (labelled
    Save), so A at once keeps the shown default name. A types the key, X
    deletes, Y types a space, Start saves, B cancels. Physical keys type
    (the runner hook routes letters, digits, space and Backspace to the
    name while it is open, as for Search).
  - Remove (decision: a confirm, not undo). Delete (bare Delete /
    Backspace) inside a collection, the tile menu's Remove from collection,
    `collection-remove` and A on a checked picker row all open "Remove from
    collection?" (`collection-remove-confirm`; A removes, B keeps). It is a
    collection sheet, so one Enter acts once (consumed natively, 450 ms
    guard in Dart). A confirm was chosen over undo because undo needs a
    timed toast and a button to reach it, and a late Enter copy could hit
    either; the Library remove already confirms the same way. The game
    stays in the Library; inside the collection focus moves to the game
    that takes its place.
  - Rename / delete: `-` on a collection folder at the Library root opens
    Rename / Delete collection. Delete asks for a confirm; the games stay.
- Tile menu rows: Add to collection and Remove from collection on a game,
  New collection on Home and Library, Rename / Delete collection on a
  collection folder or inside one.
- With M76 Jump back in: a focused strip card is the game for Add to
  collection (tile menu, `collection-add`, the picker), never the grid
  tile behind it. Picking a collection closes the picker with focus still
  on the same card; B then returns to the grid tile as usual.
- Tile menu Enter on Windows (Ally FAIL @ 8285bcb). While
  `tile-menu-state` shows, the runner's hook consumes Enter and posts one
  `WM_HOMEDECK_CONFIRM` (trace `enter_confirm target=tile_menu src=hook`),
  as for the other sheets. Before, the key went on to Flutter, and the menu
  row ran only through the Shortcuts, which on the Ally had no focused
  node (SendKeys stop reaching HardwareKeyboard after idle-hide), so Enter
  on Add to collection did nothing. Dart also takes the runner's
  `launchFocused` and a bare hardware Enter while only the menu is open.
  No-row Enter stays inert. The menu has no duplicate rows: Library
  with a game focused lists about 36 actions (store scans and Appearance
  rows included), one each.
- Home "New Collection" (decision). The old Home menu row of that name
  only added an empty Home page. It is renamed "New Home page" and keeps
  its key (`menu-new-page`); "New collection" now creates a named
  collection on both tabs.
- Pin a collection to Home: deferred. Home slots hold app ids, so pinning
  a collection needs a second slot kind (and a Home tile, launch and
  reorder story for it). That does not fit cleanly in this change; it is
  a follow-up.
- One action per press. On Windows one Enter can reach Dart up to three
  times (runner confirm, `launchFocused`, the Flutter key). While any
  collection sheet is open the runner consumes Enter and posts one
  `WM_HOMEDECK_CONFIRM`. A peer that opens a sheet (`collection-add`,
  `-new`, `-rename`, `-delete`) sets a short native "opening" flag on
  Invoke, so an Enter that beats Dart's update is consumed too. In Dart,
  any confirm within 450 ms of a press that opened, closed or acted on a
  sheet is dropped (like the M68 / M70 guards), so a late copy cannot
  confirm the next sheet (Delete → confirm), type on the keyboard it just
  opened, or open the folder that takes the deleted one's place. The
  name keyboard keeps the M70 80 ms echo rule between presses.
- UIA (x slots 70–78; 79 reserved). `collections-state` (Text, Name
  `count=<n> names="<a>"|"<b>" focused="<name>" items=<k> ui=<mode>[
  <detail>]`, hidden until the store has loaded). Every collection name is
  in double quotes, which a name can never contain, so names with spaces
  parse without guessing (`names=` is empty with no collections,
  `focused=""` with none focused). `ui` is `none`, `picker row=<new|"name">`,
  `options row=<rename|delete>`, `name key=<k> text="<t>"`,
  `delete name="<n>"` or `remove from="<collection>" game="<game>"` (the
  game name last: it may contain a quote); `focused` / `items` are the
  collection focused at the root or open. `tile-menu-state` (Text, x 78,
  shown while the tile menu is open): `row=<menu-id|none> index=<i>
  rows=<n>`, where the id is the row's AutomationId (`menu-add-to-collection`,
  …). Buttons: `collection-add` (a game is focused, or a detail
  page is open), `collection-new` (nothing open, or the picker), and while
  a sheet is open `collection-confirm` (picker row / options row / save the
  name / confirm delete) and `collection-cancel`, `collection-rename` and
  `collection-delete` (a collection focused or open), `collection-remove`
  (a game focused inside a collection). Updates carry a seq. Every
  collection peer, `collections-state` included, is hidden while Settings,
  the tile menu, Search or any other overlay is open (they cannot act
  there, and the Settings UIA tree stays the size it is without
  collections); the detail page and the collection sheets keep them.

CI adds `tool/windows_collections_smoke.ps1` (fixture-only, first run
skipped): creates two collections (one typed through the hook, one with
the default name from the detail page), adds a third game through the
picker reached through the tile menu on the D-pad alone (Enter with no
row does nothing, one Enter on the row opens the picker once), checks
`collections.json`, relaunches and checks the state comes
back, opens the collection from the Library root and launches from it
(fake launch counter exactly 1), renames, deletes with one Enter (no
folder opens, nothing launches), and asserts zero hung WM_NULL probes.
Checklist: `docs/proof/m73-ally-checklist.md`.

### M74-core Sleep / resume

The Ally sleeps a lot (lid-less handheld, power button). Before this,
HomeDeck only reacted to app lifecycle and window focus: after a wake the
focus ring could point at a tile that was not on screen, the music stayed
paused, the desktop could keep the foreground and nothing noticed games
installed while asleep.

- Native: `FlutterWindow` forwards `WM_POWERBROADCAST` to
  `HomedeckWin32::HandlePowerBroadcast` (and still lets Flutter /
  `DefWindowProc` see it). `PBT_APMSUSPEND` and the console display turning
  off (`GUID_CONSOLE_DISPLAY_STATE`, falling back to `GUID_MONITOR_POWER_ON`
  via `RegisterPowerSettingNotification`; the first notification only sets
  the baseline) are one suspend; `PBT_APMRESUMEAUTOMATIC`,
  `PBT_APMRESUMESUSPEND` and the display coming back are one resume. Modern
  Standby on the Ally mostly shows up as display off / on, so both paths
  count. Traces: `power_suspend src=<apm|display> front=`, `power_resume
  src=<automatic|suspend|display> count= front= game=`, `display_off`,
  `display_on`.
- "Was HomeDeck in front" is read at suspend. On resume, if it was and the
  foreground is now the desktop / taskbar (Progman, WorkerW,
  Shell_TrayWnd), the runner re-fits fullscreen and brings HomeDeck back
  with the existing `BringHomeDeckToForeground`, retrying once a second
  for 30s while the lock screen (`LockApp.exe`) is up, and tells Dart
  `powerReclaimed` when it lands. It never takes the foreground from
  another app or the lock screen. If a game (any other app) was in front
  it only calls `AllowSetForegroundWindow(ASFW_ANY)` as in M72 and leaves
  it. The launch path is unchanged.
- Dart: `PowerResumeController` (`lib/core/power_resume.dart`). Suspend:
  Recents flush, `LibraryController.flushOffThread` (library.json and
  prefs on the off-thread writer chain; never writes an empty library) and
  a music duck; while suspended the 1s foreground poll and window focus
  never unduck. Resume: `gamepad.resync()` (XInput drops held / repeat
  state and takes the next poll as a baseline, so a button held across the
  wake does not fire), then with HomeDeck in front the focus heal and
  unduck, with a game in front nothing (music stays ducked, `heal=game`).
  The focus heal re-focuses the current focused tile if it is still in the
  visible grid ids, else the first visible tile; it never leaves focus on a
  tile that is not on screen, and does nothing over an overlay / move mode.
  With M76, a focused "Jump back in" card keeps focus (`heal=ok`, trace
  `power_focus_heal result=ok id=<card game> strip=1`); re-focusing the
  grid tile behind it cleared the card (Ally FAIL @ 8285bcb).
- Background re-scan: debounced (5s of quiet after the last resume; a new
  suspend cancels it), then skipped when setup is running, the library is
  empty (the M60 empty Rescan path is untouched and owns that case),
  another scan is busy, the last scan is under 10 minutes old, or a game is
  in front. Otherwise it runs the normal store imports with no busy chrome
  (`library-rescanning` never shows) and only adds tiles.
- Test hooks: `power-state` UIA Text peer (x slot 80), Name
  `last=<suspend|resume> count=<n> rescan=<none|pending|running|ran|skipped>
  [reason=<..>] heal=<..>`. `HOMEDECK_POWER_TEST=1` (CI only, off by
  default) makes `WM_APP + 0xF4` simulate suspend (1), resume (2), display
  off (3) and on (4) by sending real `WM_POWERBROADCAST` messages to the
  window; without it the message is ignored. `HOMEDECK_POWER_RESCAN_AFTER_S`
  and `HOMEDECK_POWER_RESCAN_DELAY_MS` shorten the re-scan threshold and
  delay for CI.
- CI: `tool/windows_power_resume_smoke.ps1` checks the hook is off by
  default, then with a 24-game Steam fixture focuses a tile on folder page
  2 and runs 5 suspend / resume cycles (every other one with the taskbar
  taking the foreground): same page string, `heal=ok`, music state back
  within 5s, HomeDeck in front, one re-scan on the first cycle and
  `reason=recent` after, no busy chrome, then display off / on, then a
  fixture game in front stays in front with the music ducked, and 0 hung
  WM_NULL probes. Widget tests in `test/ui/power_resume_test.dart`.
  Checklist: `docs/proof/m74-ally-checklist.md`.

### M75-core Carousel and XMB Home layouts

iiSU parity, Appearance > Layout: Carousel and XMB were "Coming soon" and
could not be picked. All three layouts now apply live, persist in
`library.json` (`layoutSelection`) and survive relaunch.

- **Layouts change Home only.** The Library tab (root grid, folders,
  paging, M64 peers) is the same in every layout. Other tabs, the dock,
  overlays and the detail page are unchanged.
- **Carousel** (`lib/ui/carousel_home.dart`): pinned games in Home slot
  order as one row of square box-art `AppTile`s; the focused tile is 1.45x
  and centred, with its title and store badge under it. The hero backdrop
  is the existing Home `ArtBackdrop` (M65), so it follows the focused game.
  Left / Right move one tile; LB / RB (and PageUp / PageDown) jump five
  (`kCarouselPageStep`). The row **stops at both ends** for single steps
  and jumps alike. At an end, LB / RB fall through to the normal tab switch,
  so the controller can still leave Home. Up / Down do nothing. Only the
  focused tile and 4 on each side are built.
- **XMB** (`lib/ui/xmb_home.dart`): a horizontal row of categories, left to
  right: Home pins, Recents, one per Library folder (grouped as the Library
  tab currently groups, by console or by app) and Settings. Empty
  categories are left out; Settings is always there. Under the focused
  category is a vertical list with cover thumbnails (`AppTile`, so the M71
  ring, dynamic borders and badges apply) and titles. Left / Right change
  category, Up / Down move in the list, and both stop at the ends. Each
  category remembers its row. B goes to the top of the list, then to the
  first category. Settings items are actions (Settings, Layout, Theme
  editor, Search, Recents drawer) with `xmb-action:<name>` focus ids that
  never match a game. The visuals are HomeDeck's own: Material glyphs in
  rounded accent chips. No console-maker art, sounds or names besides the
  generic "XMB" label iiSU uses.
- **Shared paths.** Both layouts set the same `_focusedId` as Standard, so
  A (runner Enter mirror and Dart), the M72 worker launch, Recents, the `-`
  detail page, the Start tile menu (pin / unpin), Y Search, dynamic borders
  and selection ring styles all work unchanged. Move mode (Reorder), New
  page and Refresh Home are Standard-only and hidden from the menu in the
  other layouts.
- **Focus on a switch.** The focused game stays focused if the new layout
  shows it (Carousel: pinned; XMB: the current column, else the first
  column holding it, in the order Home, Recents, Library folder; Standard:
  pinned). Otherwise focus goes to the remembered Carousel index or XMB row,
  or to Now Playing in Standard, never to a game that is not on screen. The
  fix-up runs after the frame and waits until no overlay (the Layout
  panel) is open. The same check heals focus after an unpin from the
  detail page or the menu.
- **Appearance reset** returns the layout to Standard (it already reset
  `layoutSelection`).
- **M76 "Jump back in"** per layout. Standard: unchanged (page 0 header).
  Carousel: the same `JumpBackStrip` sits above the row (Carousel has no
  vertical axis of its own). Up from the row enters it on the most recent
  game, Left / Right move, A relaunches (M72), `-` opens detail, and Down
  or B return to the row tile it was entered from. The row keeps its
  position and drops its ring while a card has focus, and
  `home-layout-state` keeps reporting the row tile. XMB: no strip. Its
  Recents column already lists the same games most recent first, and a
  strip would add a second horizontal axis to the cross. `jump-back-state`
  is hidden on XMB Home. Focus state, launch mirroring and peers are M76's
  own (`_jumpBackId`); only the visibility rule (`_jumpBackVisible`) and
  Carousel's Up are new.
- **M73 Collections.** XMB's Library columns come from `libraryFolders`,
  so each non-empty collection is a column after the store / console
  folders, in the order Library shows them (empty collections are left
  out, like empty folders). The column follows collection edits. In
  every layout the Start tile menu acts on the focused game, so Add to
  collection works from Carousel and XMB tiles. Remove from collection
  stays a Library-folder action. Carousel has no collection view; its row
  is Home pins only.
- **M74 resume** keeps a focused strip card (Standard or Carousel) as it
  is: the card is held by id, so the heal re-mirrors it for Enter and
  returns `heal=ok` instead of moving focus to a grid tile.
- **M74 resume** on Carousel / XMB Home keeps focus when the layout shows
  the game and otherwise uses the layout's own fallback, not the Standard
  grid's ids (`heal=ok` / `moved` as before).
- UIA (x slots 90-93): `home-layout-state` (Text) Name
  `layout=<id> [category=<id> ]focus=<id> index=<n>/<total> game=<title>`
  (1-based, `0` when nothing in the row is focused; hidden while another
  tab shows). `appearance-layout-standard` / `-carousel` / `-xmb` (Invoke)
  show with the M71 appearance peers and post `appearancePeer`
  `layout-<id>`. The empty-rescan, force-wake and launch paths are
  untouched.

CI adds `tool/windows_layout_smoke.ps1` (Start Menu fixture of 22 .lnk
games to counter exes, `HOMEDECK_STORES_FIXTURE_ONLY=1`,
`HOMEDECK_SKIP_FIRST_RUN=1`). It pins every game from its detail page,
relaunches on Home and then, for Carousel, XMB and Standard, switches via
`appearance-layout-*`, D-pads with SendKeys asserting `home-layout-state`
after each key, and launches the focused game with Enter: one counter line
and one `launch_dispatch` per layout. It logs the key-to-Name latency for
Carousel Right x20 and XMB Down x20, checks that a relaunch keeps XMB, and
requires 0 hung WM_NULL probes. Checklist:
`docs/proof/m75-ally-checklist.md`.

#### M75 Ally focus follow-up (8db7074)

Flutter can restore a previously focused game node when XMB replaces its
column; that game can also occur in the Home column. Carousel / XMB now
take selection from explicit navigation, taps or accessibility focus, not
incidental FocusNode gains, and reattach keyboard focus to the selected row
after rebuilding. Library has its own selection, so a tab round trip uses
the remembered Home game. Leaving XMB Settings through Layout restores the
remembered Home-column row when the focused item is an action; a directly
focused game still follows the existing layout-switch rules.

The separate tile-menu Move action now uses the same Standard-only gate as
Reorder, New page and Refresh Home. Rapidly returning to a game also gives
each backdrop fade a distinct transition key, avoiding duplicate outgoing
keys while retaining the crossfade. `test/ui/layout_focus_restore_test.dart`
covers the 23-pin shared-game case, B and Esc, both Library round trips,
Settings → Layout → Standard, actual keyboard focus, one launch of the
restored game, and menu availability in all three layouts. The M60 rescan
and launch dispatch paths are unchanged.

#### M75 second Ally focus / latency follow-up (7af968f)

The precise failing route includes seeded Recents between Home and Native
Library: visit Access 9/23, Up to Isaac 7/23, Right twice, Down, Esc twice.
A late accessibility-focus callback from a detached column can still select
Access despite suppressing incidental FocusNode gains. Focus nodes now belong
to the layout/category, and XMB callbacks carry a column epoch that expires
on departure (including a return to the same category). Current-column
accessibility focus still selects normally. The regression recreates that
route, delivers old Library and Home callbacks after returning, checks the
actual ring/primary focus and launches the restored game once.

Strict latency failed on the Ally at 233.172ms (Carousel) / 111.603ms (XMB),
despite settled samples below 100ms. During Carousel/XMB navigation, layout UIA updates precede
secondary artwork/status peer traffic within the same post-frame callback;
they are not published before the committed focus frame. Backdrop fades
isolate their repaint and reuse the tile's bounded cover decode. Optional
`HOMEDECK_LAYOUT_TIMING=1` traces native nudge → Dart focus → committed frame
→ UIA publication to diagnose any remaining outlier; the untraced strict
maximum-below-100ms acceptance gate is unchanged. These optimizations need
the next Ally measurement; local tests do not establish device latency.

The prior M60 busy samples were post-Invoke, so busy-during-Invoke is still
unverified. The checklist requires synchronized concurrent UIA observation
inside the actual Invoke interval, without artificial holds. M60 product
code and PR80's launch-completion / process-exit ordering are untouched.

#### M75 d220e07 evidence: measure the full interval

The fresh Ally run passed both Isaac Back paths and both Armello dock
returns, so that fix is retained. All 40 strict samples still failed:
Carousel 312.6925–365.6137ms (median 342.0904), XMB 309.6274–473.4059ms
(median 402.3865). In the separate traced restart, native nudge-to-peer
was 0–32ms and focus-to-frame 10–14ms, while external measurements were
377.9707–594.2157ms. Those intervals cannot be substituted for each other.
The complete helpers contain no timed post-send sleep, but each poll does
a fresh descendant UIA lookup and Name read. The old CSVs do not separate
SendKeys from query cost, so they do not prove which stage caused the gap.

`tool/windows_layout_timing.ps1` keeps the original end-to-end interval and
lookup strategy while recording send, cumulative/max query, polling/match
overhead and approximate process CPU/working-set data. No observer cost is
subtracted. A causal contract test makes selection ready immediately, then
delays the observer: raw latency still fails 100ms. It also covers slow sends
and repeated polls. CI records per-sample stage CSVs; its historical 3-second
movement sanity check remains distinct from the strict Ally all-sample
maximum below 100ms. Opt-in layout traces join committed focus to raster
timings by engine frame number; raster completion does not establish physical
scanout time. Optional post-state visual probes report capture cost separately.

The Standard Search → folder → Back → Home dock case failed identically
using main a62aa91 and PR83 HomeScreen implementations. A one-use Search
origin bookmark now restores that Home pin; ordinary Library-to-Standard tab
selection and the successful Carousel/XMB focus logic are unchanged. The
regression verifies the original pin and one correct launch after return.
Remove focus/page restoration belongs to the media worker. M60 publication
is unchanged and its in-flight busy proof remains unresolved.

The separate PR80 a2cf5a0 Search transcript has a different failure: physical
`y` opens `keyboard=on key=q`, physical typing produces `query=native`,
and Enter produces `query=nativeq` rather than opening the folder. Main
and this PR intentionally show the keyboard when a controller is connected;
the packaged Search smoke assumes no controller. A regression with a
connected in-memory controller reproduces that exact sequence with both
main a62aa912's HomeScreen and this PR, then confirms Back hides the
keyboard and Enter opens Native without launching a game. The archived
transcript does not directly record controller connection state, so device
setup remains an inference. Record actual connection/keyboard state and
honor the existing Back-to-results step before testing folder activation;
do not count the dependent folder/detail failures as an isolated product
regression or conflate them with the Standard Home bookmark fix.

### M76-core Home "Jump back in" row (iiSU parity: Recents on Home)

Home page 0 shows a "Jump back in" strip of the last five played games
(M67 Recents still in the library, most recent first) with cover art (or
the icon / letter face) and a "last played" line (`Just now`, `12 min
ago`, `3 h ago`, `Yesterday`, `4 days ago`, then the date; the session end
when tracked, else the launch). The most recent card is larger.

- Placement. Its own row above page 0's grid, inside the Home glass panel
  and spanning Now Playing and the pins; the grid gives up the height.
  Pages 1+ are unchanged. Chosen over "Up past the top row" without a row
  of its own because the strip needs room for art and text, and a
  separate row reads like a console home. Up from the top pin row, or
  from Now Playing, enters the strip on the most recent game (not the
  column above), because the cards are wider than pins and the latest
  game is the usual target. Left / Right move and clamp at the ends, Up
  does nothing, and Down or B return to the grid tile the strip was
  entered from (its focus node is kept; the grid shows no ring while a
  card is focused). Move mode never enters the strip.
- Focus is held by game id, not index, so a relaunch that moves the game
  to the front keeps it focused. If the focused game leaves the strip
  (Clear Recents, removed from the library, setting off) focus returns to
  the grid tile. Any grid focus change, tab or page change leaves it.
- Launch. A focused card is mirrored to the runner exactly like a focused
  tile, so bare Enter runs the M72 native path (`LaunchMirrored`, one
  dispatch, the in-flight / dedupe / 1.5s guards unchanged) and
  `launchedFocused` records Recents with the card's id preferred. A from
  the gamepad, a tap, and the item peer go through `_launch` (the M72
  channel path). The empty-rescan and launch code paths are not touched.
- `-` (Back) opens the card's game detail page; B on the page returns to
  the card. Delete does nothing while a card is focused (the remembered
  grid tile is not on screen, so it is never unpinned unseen).
- Hidden, with no placeholder, while Recents is empty or not yet read (the
  M67 art gate), and on Settings "Show Jump back in" off. The setting
  (default on) sits under Clear Recents in Settings' Recents section and is
  persisted as `showJumpBack` in `library.json`. With Recents seeded the
  first Settings D-pad stop is still Clear Recents.
- Self-contained widget for M75. `JumpBackStrip` (`lib/ui/jump_back_strip.dart`)
  takes the games, entries, focused index, cover lookup and a tap callback,
  and does no traversal of its own; `HomePagedView` places it through a
  `header` slot on page 0. Carousel / XMB can place the same widget and
  reuse `HomeScreen`'s strip focus state.
- UIA (runner `SettingsUiaPeer`s): `jump-back-state` (Text, x 100) with
  Name `count=<n> focus=<id|none> order=<name>|<name>…`, shown while Home
  page 0 is on screen with no overlay and Recents is read (`count=0` when
  the strip is hidden), and `jump-back-item-<i>` (Button, x 101-105,
  shown for i < count). Invoke launches card i. Updates carry a seq. x 105
  is also taken now (the five items and the state peer need six slots).

CI adds `tool/windows_jump_back_smoke.ps1`: a fixture-only profile, M60
Invoke populate, Enter launches of two Start Menu fixture games from the
Library, then bare `h` pins a third onto Home. The strip must read
`order=Bravo|Alpha`; `{UP}` enters it, `{RIGHT}` moves, `{ENTER}` relaunches
Alpha with exactly one fixture launch and one `launch_dispatch` and flips
the order with focus kept; `{ESC}` leaves it with the grid still on the
pinned tile and nothing launched; `jump-back-item-1` Invoke launches Bravo
once. Zero hung WM_NULL probes. Checklist:
`docs/proof/m76-ally-checklist.md`.

### CI: recurring Windows smoke flakes

Main's Windows workflow failed about 1 run in 4 on steps that pass on
retry. CI now starts `tool/windows_stall_watchdog.ps1` before the smokes
(diagnostics only, never fails a run). It sends a WM_NULL probe to every
HomeDeck window every 50ms, logs each UI-thread stall of 250ms or more to
`smoke-diag/stalls.txt`, and has cdb (non-invasive) take the window
thread's stack if a probe goes 700ms unanswered. All smokes now run even
when an earlier one fails (the job still fails), and smoke diagnostics are
always uploaded.

Post-M73 follow-up: on `cb9abe1`, push run 48212881370 passed Settings
stress but failed `stress_it2_saw_busy`. The fixture populated in 108ms,
and the native trace confirmed a real busy Invoke and channel ack; the
harness stopped after its first unsuccessful busy lookup because apps
were already on disk. Empty-rescan stress now uses the same independent
immediate + 50ms / 12s busy poll as Recents. It records the first populate
time separately, keeping the <=90s, path=rescan, no-fallback and sawBusy
gates. Silent iterations still make no post-Invoke UIA calls. The second
same-process Invoke retains its existing info-only busy check. A standalone
PowerShell regression checks populated-before-busy, missing busy, missing
populate, silent, and second-Invoke cases; it fails against the old loop.
The Jump back in, power and Collections steps added by main now also run
after earlier smoke failures, matching the other diagnostic smoke steps.

The two instrumented runs at `cb9abe1` measured 973 whole-tree FindAlls:
maxima 146ms and 129ms, versus 118ms and 91ms for Children scope. Keep the
whole-tree gates: scoped queries do not exercise the same tree. One run
also reproduced ~2s settings Invokes with WM_NULL max replies of 2–39ms
over those calls; that delay is not a blocked HomeDeck window thread.
The STA/MTA control at `3be57f8` reproduced these ~2s calls only in STA;
the MTA pass had no slow Invoke and the same FindAll/WM_NULL gates passed.
This supports a client-apartment effect rather than a HomeDeck input stall;
the original STA coverage stays alongside the MTA control.

Windows validation also exposed Collections widget-test timing races:
copies of one simulated Enter could be delivered more than 450ms apart
in wall time while the test runner rendered frames. The same press then
looked like another press, reopening a picker, entering the next folder or
launching again. `HomeScreen.confirmationClock` now supplies existing
confirmation timestamps (default `DateTime.now`); Collections tests freeze
it during copies and advance it explicitly between presses. A regression
delays a copy by 500ms of real time while keeping its input time fixed.
Runtime guard durations and focus/navigation logic are unchanged.

One of three runs at `3be57f8` then failed only
`jump_back_enter_session_ended`: Alpha launched and dispatched once, both
resume heals and all focus/order checks passed, and 216 probes had no
timeouts, but Recents had no `endedAt` after 30s. `HandleLaunchDone`
started the process-exit waiter before invoking the callback that reports
the launch to Dart. An already-exited process could post its exit before
the new Recents session was recorded, ending the previous session and
then clearing the new entry's `endedAt` with no future exit to repair it.
Tracking/fullscreen state is now initialized first, the completion is
queued second, and only then is the waiter started. URI behavior and the
normal launch guards are unchanged.

The launch smoke's `-FastExitOnly` regression runs both mirrored native
Enter and Dart detail Play against a 500ms local fixture. A CI-only
`HOMEDECK_LAUNCH_WAIT_FOR_EXIT_TEST=1` hook waits for that process on the
launch worker before reporting completion, guaranteeing a signaled
process handle. The gates require one fixture/dispatch, ordered session
start/end events, a persisted `endedAt`, zero WM_NULL timeouts, and preserved
pre-existing F11 fullscreen. The existing local launch gate still checks
windowed-to-fullscreen-to-windowed restoration. Launch and Jump back in gates stay
in place with their existing timeouts. Traces include session notification
and end generations, plus Dart record/end order; the early regression
uploads them even while the remaining smokes run. PR83's worker confirmed
no changed-hunk overlap in these native launch paths.

Fast-exit coverage keeps windowed-native restoration as a separate case
alongside pre-existing-fullscreen native and Dart launches. Each case
verifies its starting native and persisted chrome state. Session-end and
fullscreen traces record the launch-entered/restore flags and resulting
window style, so an already-exited process cannot hide a restoration bug.

The fast-exit fixture sets up fullscreen through the existing HWND-directed
F11 path and waits for both native chrome and Dart's persisted fullscreen
notification within the same 5s deadline. A global SendKeys F11 in that
setup missed fullscreen once while every session/probe gate passed; this
fixture is testing session ordering, while the unchanged ordinary launch
smoke retains the global keyboard-F11 coverage. Fast-exit check results are
uploaded with the early trace artifacts so a setup failure can be diagnosed
without waiting for the complete job log.

Run 48347694327 exposed a second polling race: Recents reported a populate
failure with `apps=4 after 225ms path=rescan`, while busy was observed and
the full scan completed normally. The loop had witnessed populated JSON,
but the assertion read the file again during another in-place scan write;
its diagnostic then read it a third time. Recents and stress now retain
the app count and timestamp from the same first valid observation, without
substituting a later transient read. The <=90s deadline, real Invoke,
rescan path and independent busy gates remain required. Regression checks
include valid-then-incomplete reads and missing population (eight scenarios
total); the old Recents fragment reproduces the contradictory `apps=4`
failure, and the old stress loop fails the transient-read case.

The explicit windowed fast-exit case exposed a second product ordering
bug. Its trace read `launch_session_end ... fullscreen=false entered=false`,
then `fullscreen_request value=true ... watching=false`: Dart had recorded
the exit, but the launch continuation entered fullscreen after its audio
duck finished. `_launch` now skips that late fullscreen entry when
restore-on-exit is enabled and the current session has ended. Recents keeps
that in-memory fact even before its lazy read finishes. Four widget cases
hold the audio pause until an exit, covering both starting chrome states
and restore-on/off; the old code fails the windowed/restore-on case.
Pre-existing fullscreen and restore-off behavior are preserved.

Ally PR80 follow-up (`ctx_0ee224e6e159`) found a separate empty-scan
lifecycle failure. The first exact-AID Invoke returned in 13.44ms, acked
seq1 in 16ms, added zero games and ended the scan after 2502ms; native busy
cleared, but the empty-rescan control never returned. Both ordinary and
silent second-Invoke attempts therefore stopped before seq2. This is
distinct from the unavailable strict in-flight harness evidence.

`LibraryView` returned the body directly at rest and wrapped it in a new
Column while busy. On busy -> empty, Flutter mounted a replacement
`LibraryEmptyView` before disposing the old one. The new view published
the native CTA, then the old view's dispose hid it. The Dart CTA remained
visible, so existing widget-only presence checks missed the failure.
The body now keeps a stable keyed Expanded under the same Column, with
only the banner conditional. A lifecycle regression fails against the
byte-identical a62aa91/main body and passes with the stable shell; on
Windows it also checks the actual visibility channel ends true after an
empty scan, then false after a second scan populates. No UIA lookup is
needed to advance either scan. Native peers, hold durations and scan
timeouts are unchanged, and all a2cf5a0 fixes are retained.

Run 48347676633 still lost a persisted session end despite an ordered
`recents_launch` then `recents_end`. Recents atomically replaces its file,
and Windows readers can allow read/write while denying delete sharing.
A deterministic fault-injection test demonstrates that one replacement
failure previously discarded the save; a Windows-only regression holds
an actual no-delete-sharing reader, first proves replacement fails, then
requires the session end to persist after releasing it. Recents retries
only access-denied/sharing errors four times (10/20/40/80ms, asynchronously),
keeps the atomic replacement and serialized write chain, and retains dirty
state after a terminal failure. Save/retry/error traces distinguish this
failure from launch-event ordering. No smoke deadline is changed.

An MTA Settings failure in run 48352901031 was a real product stall:
whole-tree FindAll took 2651ms, two WM_NULL probes timed out, system CPU
was 20% (not starved), and the independent watchdog caught the window
thread in Dart `NtWriteFile` for a 2581ms stall. Settings open/close emits
Recents diagnostic lines via synchronous ScanTrace appends even without
a preference change. ScanTrace now serializes asynchronous file appends,
capturing each timestamp when called. A blocked-writer regression proves
the caller returns without disk work and later lines remain ordered;
another proves one append failure does not poison the queue. Existing
trace content checks await the explicit queue drain, with no smoke gate
or runtime guard change.

The first async-trace run (48361053450) persisted all sessions correctly
but lost one `recents_launch` diagnostic. Dart's Windows `FileMode.append`
implementation seeks to EOF when opening, then writes later; a native
append between those operations is overwritten. Both writers now use
Win32 `FILE_APPEND_DATA` and a single WriteFile per complete line, so the
kernel chooses EOF at write time. Dart executes this in a background
isolate behind its ordered queue. A Windows regression reproduces the old
seek/write collision explicitly, then requires 200 concurrent kernel
appends to retain every distinct line. Event-order and completeness gates
stay required. Implementation reference:
https://github.com/dart-lang/sdk/blob/main/runtime/bin/file_win.cc (FileOpenW).

Fast-exit CI covers native and Dart launch callbacks from both windowed
and pre-existing-fullscreen states. Native cases move across two mounted
fixture tiles so the launch mirror is synchronized; the trace asserts
the actual `source=native` or `source=channel` route. Windowed cases use
the existing 2s worker delay so the unchanged 1800ms / 250ms probe gate
measures the worker operation before the fullscreen resize, matching the
ordinary local-launch test's separation. Chrome restoration remains a
separate required gate, including the already-exited process.

PR80 hand-off cleanup (2026-12-13, owner decision: Ally M60 keeps its
original four gates; no stricter timing harnesses). Kept: every product fix
above, the independent busy poll and first-observation retention, the
already-exited launch regression, the stall watchdog, the async/atomic
trace appends and the PowerShell poll regressions. Dropped as plumbing for
the parked strict-timing work: the Settings stress in-flight WM_NULL latch
(an unfinished probe no longer counts toward a FindAll's reply latency;
finished probes and the separate hung-probe gate still do), the duplicate
MTA Settings stress step (the STA/MTA question is answered: the ~2000ms
settings-open Invoke is UIA client side, WM_NULL replies stayed <=44ms) and
`workflow_dispatch`. The M60 gates are unchanged: exact-AID
`library-empty-rescan` Invoke, sawBusy during that rescan, populate within
90s via path=rescan without Epic fallback, and no `library-rescanning` at
cold empty rest.

Settings stress gates the scoped Children FindAll. Its native peers
(`settings-open`, `settings-clear-recents` and the rest) are direct child
HWNDs of the top-level window, and the UIA tree is only 15-27 elements, so
Children and Descendants return the same set. Descendants additionally asks
every child for its own children, one more cross-process round trip each.
Over ~25 instrumented runs whole-tree p50 was 25-65ms but the maximum was
146-361ms. Every failure (216, 217, 265, 299, 361ms) came with 89-100%
system CPU and HomeDeck's other threads burning 3+ cores: WARP software
rasterization of the Settings transition on a 4-vCPU runner. Meanwhile the
window thread was idle and answered WM_NULL in <=44ms. So the 200ms
whole-tree gate measured runner scheduling, not HomeDeck. Children over
the same runs: p99 <=111ms, max 179ms (starved) and <=148ms otherwise. Now
the snapshot reads presence from the Children query and gates it at 200ms,
or 500ms when independently measured as starved (the existing split). The
whole-tree FindAll still runs on every snapshot for the original
E_UNEXPECTED UIA-error gate and is bounded at 1000ms
(`settings_stress_tree_findall_bounded`), which still fails a real window
thread stall such as the 2651ms NtWriteFile case in run 48352901031. That
stall also trips the unchanged hung-probe gates.

Other named flakes and their causes, all fixed on this branch:
`stress_it2_saw_busy` and `recents_empty_rescan_saw_busy`: the harness only
polled busy while library.json was empty, and the sync Epic fixture import
filled it in 66-108ms. Busy now uses its own immediate + 50ms / 12s poll.
KEY_SMOKE `responsive_rescan_all` (run 47627716976: 4 consecutive hung
probes 1.2-4.3s after the Invoke): FlushFileBuffers on library.json on the
window thread. Flushes now run off-thread and unflushed saves overwrite in
place. `jump_back_no_hung_probes` (one hung probe of 94, not kept in CI
logs): no reproduction since the trace fix. The only window-thread stalls
over 1s the watchdog sees on green runs are the launch smoke's intentional
UI-thread ShellExecute control (cdb: `Sleep(2000)` under the channel
handler). The known mechanism is the synchronous Dart ScanTrace NtWriteFile
stall that launch and Recents traces hit on the window thread, now
queued and atomic. If it recurs, the watchdog captures the stack.

`detail_music_back_after_steam` (run 49182299846 attempt 3, and twice at
`d659cac`) was a product race in `MenuMusicController.duck`. The launch
duck's fade finished and its gen check passed, so it issued
`player.pause()`. Focus returned while that pause was in flight. unduck
resumed and faded back to 0.35, then the late pause landed. The trace
reads `music_fade_done ducked=true`, `music_resume ducked=false`,
`music_pause ducked=false`, `music_fade_done playing=false volume=0.35`,
and nothing resumed the unducked menu afterward. duck now re-issues the
resume after its pause completes when an unduck has superseded it. It
waits on nothing else, so the stuck-pause launch regression still holds. A
unit regression gates the pause, unducks during it and requires playing
music; it fails against the old duck.

`layout_no_hung_probes` (run 49195336075 attempt 2, one hung of 103 during
the Standard launch). The watchdog's cdb capture showed the window thread
for 3231ms in `NtCreateFile` <- `CreateFileW` <- Dart. The frames above
were a repeating widget-build recursion. `IconCache.absoluteFile`, used by
`LibraryController.iconFile` in every Home, Library, Carousel, XMB and
Search tile build, called `existsSync()`, and Dart's Windows stat opens
the file. One slow open on a busy runner stalls input for the whole frame.
Now a tile PNG touches the disk only until it is first seen (HomeDeck never
deletes them), and misses are re-checked so later writes are found. A unit
test covers both.

- Flushed library.json writes on the UI thread (product). cdb caught the
  window thread for 1.6s in `NtFlushBuffersFile` from Dart, with
  `...\HomeDeck\library.json` on its stack. `_commit` called `saveSync`
  (temp, copy and final write, each `flush: true`), then saved again on
  the write chain, all on the UI isolate. Every window-mode, audio or pin
  change paid for 6–8 FlushFileBuffers, and the CI disk sometimes takes
  hundreds of ms for one. The Bare-key `responsive_rescan_all` hung probes
  (4 × 1000ms WM_NULL timeouts and a 4.3s ack) and the Recents hung probe
  after Esc are window-thread stalls of the same kind and did not recur
  after the fix. The capture came from the Recents smoke's launch and exit
  commits. `_commit` now writes
  library.json synchronously without flushing (the file is complete and
  readable by Ally / CI the moment the commit returns, as before). The
  write chain rewrites the live state without flushing and then calls
  FlushFileBuffers on the file through the off-thread runner
  (`flushOffThread`). That only flushes and never rewrites, so it cannot
  put an older snapshot over a newer UI-isolate write. The M60 breadcrumb
  and the sync Epic fixture's placeholder PNGs no longer flush on the UI
  thread either. They are regenerable, and readers see them without a
  flush. After the fix, no runs show an unexpected UI-thread stall over
  472ms. The remaining ~2s and ~1.1s captures are the launch smoke's
  `HOMEDECK_LAUNCH_SYNC=1` control and the key smoke's `open_cold` Open
  dialog, both intended.
- Recents `recents_empty_rescan_saw_busy` (harness). The fixture-only M60
  populate filled library.json 66ms after the Invoke, before the first
  pass of the busy loop, which stopped polling once apps appeared. The
  loop now polls on its own 50ms clock until it sees `library-rescanning`
  or 12s pass (the Ally's window), independent of when apps appear.
- Search `search_folder_open_invoked` and similar imports (harness). The
  smokes waited for library.json to list the apps, but an import writes
  the file before it returns. Its completion then focuses the first game,
  which opens that game's folder if the Library tab is up, so a folder
  Invoke in that gap was undone. The imports (search, detail, art,
  appearance, paging, settings stress and launch smokes) now also wait for
  that scan's `scan_end <label>` line in the scan trace, which is written
  in the same turn as the focus.
- Settings `settings_stress_findall_fast` (CI environment; the limit is
  split, not raised). 2 of 57 main runs failed it, and #79 hit 256ms and
  205ms. Every slow FindAll was timed with harness and window-thread CPU
  (GetThreadTimes) and HomeDeck process and system CPU. Over ~1,960
  Settings cycles on CI, 209 FindAlls took 150ms or more. In 208 of them,
  HomeDeck's window thread used under half the FindAll's time (15–63ms
  typical) while the CPU was saturated. In 202, HomeDeck's other threads
  used 2 cores or more (median 2.8 cores), which is WARP rasterizing the
  Settings transition on the 4-vCPU runner. In the other 6, the system was
  at 98–100% with HomeDeck at about 1.9 cores. The one exception took
  162ms with the window thread busy for 94ms. All 43 that reached 200ms
  (max 370ms) were in the starved case. A glass-blur-off
  run was no better (p99 235ms against 202ms), and neither was a solid,
  non-animated focus ring (p99 171ms against 162ms), because the
  open/close animation itself keeps WARP busy. The 200ms limit was set
  against UIA calls queued behind UI-thread work (the M67 click-sound stall
  took 1.2–1.5s). It still applies to every FindAll that is not starved. A
  starved FindAll (window thread under half the wall time, and the system
  at 90% or more or HomeDeck's non-UI threads at 2 cores or more) is held
  to 500ms instead (`settings_stress_findall_fast_starved`). That is 1.35×
  the worst starved time seen, and well under the 1.2s the real regression
  showed. The window-thread condition keeps UI-thread busy work under the
  200ms limit even on a saturated runner. The 1000ms hung-probe check is
  unchanged.
- Noted, not changed: with the Sweep focus ring (the default), the
  focused tile animates every frame. On the CI runner that costs about 3.6
  cores at idle (7.1s of process CPU per 2s, against 0.27s with Solid).
  On the Ally the GPU renders it.


Keyboard:

- Arrow keys move focus
- Enter launches (Add sheet also handles Enter / A via `LaunchFocusedIntent`;
  Library remove confirm uses Enter → `confirmFocused`, not ShellExecute)
- Delete / Backspace unpins from Home; in Library it asks to remove the game
  (inside an M73 collection it asks to take the game out of the collection)
  (Ally: `WM_HOMEDECK_REMOVE` — same as UI Remove; menu UIA not required)
- Esc dismisses overlays (Ally: `WM_HOMEDECK_DISMISS` — same as
  DismissOverlayIntent; idle-hide safe)
- M enters rearrange mode (arrows swap tiles; drag also works)
- S scans Steam library into Library (no Home pins)
- P scans Start Menu Programs into Library (no Home pins)
- R scans the configured ROM folder into Library as emulated tiles (no Home pins)
- E scans Epic Games Launcher installs into Library (no Home pins)
- G scans GOG Galaxy installs into Library (no Home pins)
- U scans Ubisoft Connect installs into Library (no Home pins)
- O scans EA App / Origin installs into Library (no Home pins)
- N scans Battle.net installs into Library (no Home pins)
- H pins the focused Library record onto Home (same as UI Add to Home)
- C selects the Achievements dock tab (Ally: `WM_HOMEDECK_GOTO_ACHIEVEMENTS`)
- D opens Recents / app drawer (Ally: `WM_HOMEDECK_OPEN_RECENTS`; B stays Back)
- F11 toggles fullscreen
- Enter / launchFocused enters fullscreen when Settings “Fullscreen on launch”
  is ON (default); Esc / F11 still exit
- When a tracked local `.exe`/`.lnk` exits and Settings “Return to HomeDeck
  when game exits” is ON (default), HomeDeck leaves launch fullscreen and
  comes to the foreground (store `steam://` URIs are not waited on)
- Ctrl+, opens the settings stub

Home is a WiiSU-style paged desktop of pinned shortcuts only — no platform
folders, no By console / By app chips. Page 1 has a large now-playing widget
plus a 5×3 pin grid; later pages are 7×3 with neighbor peeks. Empty slots stay
empty; rearrange with Menu > Move, then D-pad, A to drop. Library is its own
full-screen dock tab (the grid icon), not a sheet over Home: a 5×3 grid of
console or store folders (By console / By app). A opens a platform; B goes
back to the platform grid and stays in Library. LB/RB switch tabs from any
Library level. Opening a folder shows a 3-column game grid and a full-bleed
hero that crossfades after 350 ms. Gamepad X switches grouping only while
already on Library. The only link between the two is Add to Home / Remove
from Home on a Library game. Unpinning from Home never deletes the library
entry. Demo tiles are seeded only with
`--dart-define=HOMEDECK_SEED_DEMO=true` (debug/test); release defaults stay
empty.

Menu music is a ten-track instrumental playlist (Suno Pro, commercial use OK).
On startup a random track starts, then the list plays in order and wraps.
Default volume is modest (0.35) with a fade-in. Launching a game or losing
window focus ducks/pauses; focus fades music back in; exit fades out. Settings
has Music on/off, a volume slider, and a UI-clicks toggle. Clicks are short
code-generated ticks (move/select/back/page), never Suno SFX. Y opens global
search. B is Back only.

Gamepad input on Windows polls XInput directly (D-pad, A, B, LB, RB, Start,
Back) so buttons still work when Flutter does not deliver gamepad keys. Keyboard
arrows / Enter / Esc remain wired through Shortcuts. Battery uses
GetSystemPowerStatus and hides itself when there is no battery.

### M77-core Manage Media per game

Details now includes Manage Media after Add to collection. The Library tile
menu opens the same panel when a game is focused; the platform root keeps
a help panel pointing to Details. B returns to the exact detail/tile context.

- Four independent slots: cover, hero, logo and icon. Overrides merge with
  locally resolved defaults rather than suppressing the other slots. Reset
  removes only that slot's override, including legacy cover/box/grid and
  hero/background aliases. Steam logos resolve from grid/librarycache.
  The detail page displays logos; custom icons flow through every icon consumer.
- The controller browser lists Pictures, Downloads and persisted recent
  folders. D-pad navigates the four-column thumbnail grid, LB/RB switches
  roots, A enters a folder or chooses an image, B cancels browsing.
  Directory listing, image decoding, orientation, resize, PNG encoding,
  copy/reset and recent-folder IO use worker isolates. Invalid files keep
  the existing override. Imports accept PNG/JPEG/WebP, cap input at 128 MiB,
  and resize to 1920 px for hero, 1200 px for cover/logo, 512 px for icon.
- Canonical copies remain in art/<title-slug>/<slot>.png. A temporary file
  is renamed only after successful encoding. Same-path changes bump
  ArtFileImage keys (including ResizeImage keys) and invalidate the per-game
  resolver entry. A generation check rejects stale in-flight resolver results;
  the M65 empty-library/scan gate still controls resolution.
- game-art-state keeps its existing art=... hero=... prefix and adds
  source=override before game= only for overridden games. Existing ArtSource
  custom/steam/gog/icon/placeholder values and old index JSON remain supported.
- Native UIA uses only slots 110–119: media-state, media-open and
  media-choose-<slot>/media-reset-<slot>. Updates carry a sequence and nested
  stale updates stop. Enter is consumed while media is open, including the
  interval immediately after media-open Invoke; PageUp/PageDown route folder
  changes through the real keyboard hook.
- Epic and all other sources can receive custom artwork. An online scraper
  such as SteamGridDB needs a per-user API key and remains a later opt-in.
  This feature does not add an online source.
- Validation: core/widget coverage and tool/windows_media_smoke.ps1 in Windows
  CI; hardware checklist docs/proof/m77-ally-checklist.md. No launch or
  empty-rescan behavior is changed.

### M78-core Steam achievements (offline)

- What is read (all local, read-only, no network, no API key): for each
  Steam game in the library, `<Steam>\appcache\stats\UserGameStatsSchema_<appid>.bin`
  (achievement schema: api name, display name / description per language,
  hidden flag, icon file names) and the newest
  `UserGameStats_<accountid>_<appid>.bin` (unlock bits and unlock times of
  the account that last played on this PC). Both are Valve binary KeyValues;
  `parseBinaryKeyValues` in `lib/core/steam_achievements.dart` reads them.
  Icons are taken from `appcache\librarycache\<appid>\<icon>` or the flat
  `appcache\librarycache\<icon>` when Steam has cached them, else a trophy
  glyph. Last played comes from `userdata\*\config\localconfig.vdf`
  (`LastPlayed`), merged with HomeDeck's own Recents. Language: English
  display strings, falling back to the first non-token string.
- The Steam root is the first scanner candidate root (HOMEDECK_STEAM_ROOT,
  Program Files guesses) that has `appcache\stats`, then the registry
  SteamPath. With HOMEDECK_STORES_FIXTURE_ONLY=1 only the fixture root is
  read and the registry is never queried.
- Reads run in one worker isolate per batch (`AchievementsLoader`), never on
  the UI isolate and never while a scan is busy. Results are cached for the
  session. A batch runs the first time the Achievements tab opens; again
  after Rescan all / Scan Steam finishes, after a tracked game exits, and
  when HomeDeck returns to the front (lifecycle resume, at most every 20 s;
  Steam launches are store URIs that are not waited on, so resume is the
  "after a game exits" signal for Steam). A detail page reads one game the
  first time it opens if nothing is cached. A refresh during a read is
  queued (latest wins).
- Missing schema = "No achievement data" (not an error). A corrupt or
  truncated schema is treated the same; corrupt / missing user stats show
  the schema with everything locked. Bit 31 of an on-disk signed int32 is
  honoured. Several Steam accounts on one PC: the most recently written
  stats file wins.
- Tab: "Recent unlocks" (newest 8 across games) on the left, Steam games
  most recently played first on the right (unlocked / total, percent, bar;
  games without data say so). D-pad Up / Down in a column, Left / Right
  between columns; A opens that game's detail page directly in its
  achievements section; B from there returns to the same row. Non-Steam
  games are not listed; with no Steam games the existing empty chrome
  ("No achievements yet") stays.
- Detail page: Steam games show an Achievements fact (progress, bar, newest
  unlock icons) and an Achievements action placed after Remove, before
  Back (the order before it is unchanged: Play / Pin / Collection / Media
  / Game settings (M82) / Remove). The section lists unlocks newest first,
  then locked ones greyed (Steam's grey icon or a desaturated colour icon);
  locked hidden achievements read "Hidden achievement". B closes the
  section back to the page (or to the tab when opened from it). Non-Steam
  detail pages are unchanged.
- Enter: the Achievements tab clears the native focused-launch mirror (the
  Home tile focused before the tab must not launch) and, while
  `achievements-state` is shown, the runner turns Enter into one
  WM_HOMEDECK_CONFIRM, consumed. Launch and empty-rescan paths are
  otherwise untouched.
- UIA (x slots 120-129; 122-129 reserved): `achievements-state` (Text,
  `tab=open games=<n> recent=<n> focus=<appid|none> col=<games|recent>
  state=<loading|ready>`, shown while the tab is up with nothing over it)
  and `game-achievements-state` (Text, `game=<appid> unlocked=<u>
  total=<t> state=<loading|none|ready> section=<open|closed>`, shown while
  a Steam game's detail page is open). Updates carry a rising seq.
- Other stores: no local achievement data HomeDeck can read offline (Epic,
  GOG Galaxy, Xbox, EA, Ubisoft, Battle.net keep it online or in encrypted
  stores), so their games show nothing new. RetroAchievements (ROMs) needs a
  user login and is a later opt-in, like Friends and Notifications, which
  stay as they are (online-only).
- Tests use synthetic fixtures only (`test/helpers/binary_kv.dart` writes
  them; `test/fixtures/steam_achievements` is checked byte-for-byte against
  the generator and marked `-text`). No real user data is committed.
  Validation: core/widget tests, `tool/windows_achievements_smoke.ps1` in
  Windows CI, hardware checklist `docs/proof/m78-ally-checklist.md`.
- Ally fixes after @ 8e4d26f:
  - Unlock times: the stats file's per-bit `AchievementTimes` disagreed with
    the Steam client by days for some Armello achievements (Kingdom:
    Classic matched). The client's own library page reads
    `userdata\<account>\config\librarycache\<appid>.json` (the account is
    the one in the chosen `UserGameStats_<account>_<appid>.bin`); its
    `achievements` entry lists objects with `strID` (api name) and
    `rtUnlocked` (unix seconds). HomeDeck now takes `rtUnlocked` from there
    when it is non-zero and falls back to the stats file's time otherwise.
    Unlock state still comes from the stats file's bits (counts matched).
    Each read traces `achievements_game app=<id> unlocked=<u> total=<t>
    times_json=<n> times_bin=<n> time_diff=<n> library_cache=<n>
    icons=<n>` so a remaining mismatch can be traced to its source.
  - Times are stored in UTC and shown in local time like Steam:
    "Jul 30, 2026 @ 7:48pm" (`formatUnlockTime`).
  - Percent is rounded to nearest (6 / 34 = 18%), as Steam shows it.
  - `game-achievements-state` is hidden while Manage Media, a collection
    sheet, the remove confirm, a launch error, Settings or the menu is over
    the page, and comes back when it closes.
  - Rows have fixed heights and each column / the detail section shows only
    as many whole rows as fit its measured height, so the focused row
    (including the last one) is never clipped at the Ally's 1920x1080 with
    Windows scaling.
  - Icons: Steam normally does not keep achievement icons on disk (the
    client loads them from its CDN into the web-view cache, which is not a
    plain file store). HomeDeck searches `appcache\librarycache\<appid>\`
    and two levels of subfolders, the flat `appcache\librarycache\`, and
    `appcache\stats\`, for the schema's icon name or the library cache's
    `strImage` file name. When none is found (the Ally case) the trophy
    glyph stays; locked ones use a dimmed glyph. No network fetch.
=======
### M79-core Home edit mode behind a pencil icon

Owner request (2026-12-13): "If we want to edit the Home Screen, they can do
it by selecting a Pencil icon." Editing Home was only reachable through the
Start tile menu (Move, Remove from Home, New Home page) and the hidden `M`
key. The pencil makes it discoverable.

- **Pencil on the Home top bar.** A round Material `edit` glyph left of the
  status pill (time / battery), shown on the Home tab whenever Home has
  content in any layout. It is not shown over the empty-Home call to action
  (nothing to edit; the M52/M60 empty paths are untouched). Mouse / touch
  tap, the `home-edit-button` UIA peer, or the D-pad: Up from the top tile
  row, Now Playing, the Jump back in strip, the top of an XMB list or the
  Carousel row (when there is no strip) moves onto the chrome. Left / Right
  walk pencil ↔ notifications bell (A on the bell opens Notifications), Down
  or B return to the remembered tile. Like the strip, the chrome holds focus
  while `_focusedId` keeps the grid tile, so Delete, `-` and Enter can never
  act on a tile that is not ringed.
- **Edit mode.** A on the pencil turns it on (banner "Editing Home — A: pick
  up / B: done", every tile outlined, pencil filled) and puts focus back on
  the tile. A picks up the focused tile (lifted, thick accent border, banner
  switches to the move hint); the D-pad carries it by swapping with its
  neighbour, crossing pages at the left / right edges (page 1's left edge is
  Now Playing, so it stops there); LB / RB (PageUp / PageDown) carry it to the
  same row / column on the previous / next page; A drops; B puts every slot
  back as it was at pick-up. Every step is committed (and flushed) at once,
  so a crash mid-move keeps the last position; cancel writes the snapshot
  back. Home stays a sparse desktop: carrying swaps, it never compacts.
- **Edit bar** (Up from the top row in edit mode; mouse / touch; UIA):
  Done, Remove (X), Media, Add page, Remove page, Layout. Remove (X,
  Delete, bar, `home-edit-remove`) unpins the focused tile — the game stays
  in the Library — and leaves focus on the empty slot. Media opens the M77
  Manage Media panel for the focused game; B returns to edit mode. Layout
  opens Appearance > Layout (M75). Add page appends an empty page and shows
  it; Remove page removes the page on screen only if it is empty, never page
  1 and never below the two-page minimum, and later pages move back one.
  Feedback for a refused action is a line under the banner.
- **Pages persist.** Added pages were an in-memory counter (`New page` was
  lost on relaunch, and it did nothing once pins already filled past the
  minimum). The count now lives in `library.json` as `home.extraPages`
  (written only when > 0, so older files load unchanged) and Add page sets
  it so the total grows by exactly one. The tile menu "New Home page" uses
  the same path without leaving the current page.
- **Leaving.** B (with nothing picked), Done, the pencil again or
  `home-edit-done` leave edit mode. Switching tab (dock tap), Home becoming
  empty (last tile removed) or the layout losing content also end it.
- **Nothing in edit mode can launch.** Enter / A go through the existing
  paths: the Dart launch mirror is cleared while editing or while the chrome /
  bar has focus, and the runner consumes Enter as one `WM_HOMEDECK_CONFIRM`
  while Dart reports edit mode (and for 2 s after a `home-edit-button`
  Invoke, before Dart reports, same rule as `media-open`). `_launch` refuses
  while editing (traced `home_edit launch_blocked`), taps pick up / drop
  instead of launching, XMB items do nothing, and the Start tile menu, `-`
  detail page (it has Play), Recents drawer and Search are not opened from
  edit mode (Search is blocked; Media is a bar row). The pencil's own Enter reaches Dart twice
  (hook + Flutter); a 450 ms guard after a toggle drops the echo.
- **Tile menu Move and `M` now enter edit mode with that tile picked up.**
  One move implementation instead of two. Because the user came for a
  single move, dropping (A) or cancelling (B) also leaves edit mode, which
  keeps the old Move flow (Move → D-pad → A) unchanged. "Reorder home"
  enters edit mode with nothing picked up. Behaviour change: B during a
  Move used to keep the new position; it now puts the tile back (B is
  cancel everywhere in edit mode). Remove from Home and New Home page in
  the tile menu work as before.
- **Carousel / XMB (M75).** The pencil is present and edit mode offers
  Remove, Media, Layout and Done only. Carousel's row and XMB's Home column
  are Home pins in slot order, but neither layout shows slots or pages, so
  carrying a tile there would move it between invisible positions; reorder
  stays a Standard action (switch Layout from the bar, reorder, switch back).
  A does nothing in those layouts while editing; X removes the focused game
  from Home if it is pinned (XMB Library / Recents items are not pins).
- **Ally re-smoke fixes (@ 0dcf113).** (1) The Jump back in strip is
  *hidden* while editing in Standard and Carousel (not dimmed): it was still
  drawn although `jump-back-state` was gone, and a click on a card only hit
  the launch guard. Visuals and peers now agree (both gone; Up from the top
  row goes to the edit bar) and it returns on Done. (2) The
  `home-edit-add-page` / `-remove-page` peers show only where the bar offers
  pages (Standard); `setHomeEditPeers` carries a `pages` flag. (3) Search is
  blocked in edit mode (Y, the dock button, bare `y`, `search-open`), like
  Start, `-` and Recents. It no longer opens Manage Media: Media is the bar
  row / `home-edit-media` only, and the bar label lost "(Y)".
- **Resume (M74).** A suspend / resume while editing or with the pencil /
  bar focused keeps that focus (`heal=ok`) instead of re-focusing a tile.
- **Not a wiggle.** Tiles get an outline rather than a repeating animation:
  a perpetual animation keeps the frame pump busy on the Ally and hangs
  `pumpAndSettle` in widget tests.
- UIA (runner `SettingsUiaPeer`s, x slots 130-137; 138-139 spare):
  `home-edit-state` (Text, 130) Name `edit=<on|off> picked=<id|none>
  focus=<id|pencil|bell|bar:<item>|strip:<id>> page=<n> pages=<n>
  layout=<id> home=<slot>:<id>|…`, shown on Home with content (hidden under
  Settings and the detail page); `home-edit-button` (131, Invoke toggles,
  hidden while an overlay is up); `home-edit-done` (132), `-remove` (133),
  `-add-page` (134), `-remove-page` (135), `-media` (136), `-layout` (137),
  shown while editing. Updates carry a seq. Invoke posts `homeEditPeer`
  `<action>` to Dart.

CI adds `tool/windows_home_edit_smoke.ps1`: a fixture-only profile, M60
Invoke populate, three Start Menu fixtures pinned to slots 0-2 in
`library.json`, then `{UP}` onto the pencil and `{ENTER}` through the hook,
`{RIGHT}{ENTER}` picks Alpha, `{RIGHT}` x5 carries it to slot 15 (page 2),
`{ENTER}` drops, `{DELETE}` removes Charlie, add / remove / add page peers,
`home-edit-media` opens Manage Media for Bravo and `{ESC}` returns, Enter
picks Bravo and `{ESC}` cancels, `{ESC}` leaves. Zero fixture launches and
zero `launch_dispatch` lines in edit mode; a relaunch keeps
`0:<Bravo>|15:<Alpha>` and three pages, and outside edit mode Enter
launches Bravo exactly once. Zero hung WM_NULL probes. Checklist:
`docs/proof/m79-ally-checklist.md`. The empty-rescan, force-wake and launch
paths are unchanged.

### M80-core Global Search: fuzzy matching and recent searches

Global search row of the parity gap: Search (M70) only found titles that
started with or contained the query, forgot every query, and its on-screen
keyboard had Latin letters and digits only.

- Ranking (`lib/core/global_search.dart`). The index now keeps, per title,
  its letters-and-digits key, the offsets where each word starts and the
  initials. Case is ignored and common accented Latin letters are folded
  (é → e, ñ → n, ß → ss, æ → ae, …) on both sides; other scripts are kept.
  A hit's match kind, best first: exact, prefix, word start (a later word,
  or every query word starts some title word in any order), initials
  ("boi", "hl2"; two letters or more), contains, fuzzy. Each kind is a
  strict tier, so an exact or prefix match is always above every fuzzy one;
  inside a tier Library order is kept (the M70 order), and fuzzy hits sort
  by typo count, then a match on the first title word, then shorter titles.
- Fuzzy = the query, or each query word, within its typo budget of the
  title at one of its word starts: an edit distance (insert, delete,
  substitute, swap two neighbours) against the closest prefix there, so
  "thronfall" matches Thronefall and "bindng isaac" The Binding of Isaac.
  The budget is 0 up to 3 letters, 1 up to 8, then 2 — short words never
  drift ("sun kart" does not list Moon Kart). The DP uses three reused
  rows and stops a row as soon as it exceeds the budget. It runs on the UI
  thread after the existing 120ms debounce: 1000 titles take well under
  1ms per keystroke on a dev machine (the unit test fails at 50ms), so an
  isolate hop would cost more than it saves.
- Recent searches (`lib/core/search_history.dart`). The last 8 queries
  that led to a launch, an opened folder or a detail page (`-`), newest
  first; a repeat (any case / spacing / accents) moves to the top. Stored
  in `<support>/search_history.json`, written atomically off the UI
  isolate, with the same gate as Recents and collections: no disk IO while
  the library is empty or a scan is busy, so the M60 empty rescan and the
  scan / commit path never touch it. Changes made before the first read
  are applied on top of the file.
- `mode=recent`: while the query is empty and there is history, Search
  lists the recent queries instead of the whole library. D-pad up / down
  (keyboard hidden) or LB / RB (always) move, A / Enter re-runs the focused
  query (results at once, nothing launches; the 450ms Search confirm guard
  is stamped so a late copy of that Enter cannot also launch), X (keyboard
  hidden) or the row's × removes it, `-` does nothing. With the keyboard
  up, A still presses keys. Clearing the query returns to the list on its
  first row. Settings → "Clear recent searches (n)" sits under Show Jump
  back in and only appears while there is history, so the Settings D-pad
  order and the Settings smokes are unchanged when it is empty.
- Keyboard. `SearchKeys.rows` gains a sixth row of common accented letters
  below Space / ⌫ / Clear / Done (so the action row stays one press below
  the letters, and the M70 / M73 cursor paths are unchanged).
  `SearchKeys.actionRow` names that row for the collection name entry,
  which still starts on Done. Rows shrink to fit narrow sheets (the
  collection name sheet). Physical typing accepts any letter or digit in
  any script. While Search or the name keyboard is open the runner hook
  translates every key with `ToUnicodeEx` in the foreground thread's
  layout, with the live Shift / Caps Lock / Num Lock / AltGr (Right Alt)
  state and wFlags bit 2, so the system dead-key buffer is never touched.
  Letters and digits of any script (Spanish ñ on VK_OEM_3, French é on the
  2 key and ç on the 9 key, Shift + 2 = 2 on AZERTY, Polish AltGr + a = ą)
  and space type; symbols, control characters and plain Ctrl / Alt / Win
  chords do not (their bare-key actions, such as `-` for details, still
  run). A dead key is consumed and sent as `searchChar` `dead:<accent>`;
  Dart (`DeadKeyComposer`) combines it with the next letter (`^` + `e` →
  ê, `¨` + `u` → ü, `~` + `n` → ñ), Backspace cancels just the accent, and
  any other key types itself. `VK_PACKET` (SendInput Unicode) types its
  character. `searchChar` is UTF-8. Ally FAIL @ b44c6d7: the first version
  mapped only A–Z / 0–9 through the layout and dropped OEM keys.
- UIA. `search-state` keeps its M70 slots and appends ` recent=<n>
  mode=<recent|results>`; in `mode=recent`, `focused=` is the focused
  recent query. New Buttons at x 140–143, shown only in `mode=recent`:
  `search-recent-run`, `search-recent-remove`, `search-recent-next`,
  `search-recent-previous`. `search-result-activate` re-runs the focused
  recent query in that mode.

CI: `tool/windows_search_smoke.ps1` adds a Thronefall fixture and a step 7:
`y` opens on the recent list (turbo, native, sun kart, moon from steps
2–6), "trubo" and "thronfall" typed through the hook put Moon Kart Turbo /
Thronefall first, `{ENTER}` launches Thronefall once, reopening shows
"thronfall" first, `search-recent-remove` drops it from the list and the
file, `{DOWN}{ENTER}` re-runs "native" without launching, and the peers
re-run "sun kart". The M70 checks read `search-state` without the new
tail. Bare `y` with a controller connected (the Ally) opens the on-screen
keyboard, so the smoke's `Open-SearchY` hides it with {ESC} when
`search-state` says `keyboard=on` and the same steps run on CI and on a
handheld (Ally FAIL @ b44c6d7 typed into the keyboard instead). With
`-Layouts` (CI passes it) a step 8 loads Spanish, French and Polish
(programmer), switches HomeDeck's thread to each with
`WM_INPUTLANGCHANGEREQUEST`, presses real VK codes with `keybd_event` and
expects ñ, á (dead acute), é, `2` (Shift), ê (dead ^), ç and ą (AltGr),
then restores the layout and unloads what it loaded. Zero hung probes. Checklist: `docs/proof/m80-ally-checklist.md`.
The M60 empty-rescan and launch paths are unchanged.

### M81-core First-run setup: look & layout and ROM folder steps

The parity-gap first-run row still said "No theme or ROM-folder step yet".
M81 adds both, so setup is welcome → look → stores → ROM folder → scan →
pins → start at sign-in → Home.

- Look & layout. Two rows: Theme (the five M71 presets; a saved custom
  theme shows as "Custom (current)" until a preset is picked) and Home
  layout (M75 Standard / Carousel / XMB). Left / Right step the focused row,
  A steps it forward. The preview is local: the setup screen itself repaints
  in the pending theme (backdrop, accent focus rings, readable text via
  `readableOn`), and a sketch shows the layout. Nothing is written until
  Next on this step, which applies the preset with `applyThemePreset`
  through `LibraryController.updateAppearance` and the layout with
  `setLayoutSelection`, the same edits Appearance makes, so Appearance and
  Home show the same values afterwards. Skip before that Next leaves the
  theme alone; Skip after it keeps it (like games a scan already imported).
- ROM folder. "Do you keep emulator ROMs in a folder?" Rows: No (default),
  Yes (opens the browser; with a saved folder it reads "Yes: <path>" and
  starts there), and on Windows "Choose with the Windows folder dialog…"
  (`getDirectoryPath`). The browser is a single D-pad list: the starting
  places (`HOMEDECK_ROM_BROWSE_ROOTS` entries, then the drives from
  `GetLogicalDrives` minus CD / DVD and rootless letters via `GetDriveTypeW`,
  never probed, then home, Documents, Downloads). The first CI run probed
  C:–Z: with `existsSync` and the list took 15s on the runner: an idle or
  missing drive can block for seconds, so drives are not touched until
  opened (opening one is off-thread with `busy=1` meanwhile). Even then
  one of two CI jobs saw the starting list stay `busy=1` for 15s while the
  window answered every WM_NULL probe, and it appeared at once after the
  diagnostic UIA dump: the isolate result was not picked up (the starved
  async completion pattern from M60). The starting list costs a bitmask
  and a few local `existsSync` calls, so it is now read on the UI isolate.
  After the M80 merge the ROM count hit the same stall (`roms=?` for 15s;
  the stall watchdog saw no UI-thread stall in that window). The count now
  walks up to 3000 entries on the UI isolate (`countRomFilesBudgetedSync`,
  a few ms for a typical ROM folder) and only a bigger tree goes to the
  worker. Opening a folder in the browser is still one worker listing per
  folder (it passed every CI run); the Ally checklist watches it, and inside a folder "Use this folder",
  "Up" and the subfolders (hidden / `$` names skipped, 400 at most). A opens,
  B goes up (from a starting place or drive root back to the list, from the
  list out of the browser). The M77 Manage Media browser was not reused: it
  is an image grid tied to an art session and bumper-switched recent
  folders, not a folder picker. Listing and the ROM count
  (`countRomFilesSync`, the `kRomExtensions` list, capped at 20000) run off
  the UI isolate. Picking a folder ticks the "ROM folder" store for the
  scan; No unticks it but does not clear a folder saved earlier (that stays
  a Settings action). Next saves the folder with `setRomRoot`, the same
  value Settings shows, before the scan runs. `HOMEDECK_ROM_ROOT` still
  overrides the saved folder for scans, as before.
- Every step opens with Next focused (Up reaches the rows), so A / Enter
  through setup and Start through setup both keep the defaults (HomeDeck
  theme, Standard, the detected stores, no ROM folder, no pins, sign-in
  off). Ally re-smoke @ 3c33064 gate 8: Stores, Pins and Autostart still
  opened on their first row (as in M69), so a bare Enter ticked Epic,
  pinned the first game or turned sign-in on. They now open on Next too. Next on these steps waits for its write before
  moving on, and input is ignored meanwhile, so a double press cannot skip
  a step. The stores step's Next label is now "Next"; "Scan" moved to the
  ROM step.
- Run setup again starts from the saved theme, layout and ROM folder (and
  counts it).
- `--skip-first-run` / `HOMEDECK_SKIP_FIRST_RUN=1` are unchanged: no setup,
  no `setup.json`, nothing written. Home, the empty-rescan kick chain, the
  force-wake drain and the launch path are untouched.
- UIA. `setup-state` (x 20) Name is now `step=<welcome|look|stores|rom|
  scan|pins|autostart> stores=<n> pins=<n> theme=<id> layout=<id>
  roms=<n|?> rom=<path|none>` (`?` while counting; `rom` is last because
  paths have spaces). New runner peers (x 150-158, 159 spare):
  `setup-theme-next` (150) and `setup-layout-next` (151) on the look step;
  `setup-rom-yes` (152) and `setup-rom-no` (153) on the ROM step;
  while browsing, `setup-rom-browse` (Text, 154) Name `busy=<0|1>
  items=<n> path=<roots|path> focus=<use|up|none|path>`, and
  `setup-rom-down` (155, focus the next row), `-open` (156, open the
  focused folder), `-up` (157) and `-use` (158, use the folder on screen).
  Invoke posts `setupPeer` with `theme`, `layout`, `rom-yes`, `rom-no`,
  `rom-down`, `rom-open`, `rom-up`, `rom-use`; Dart ignores each off its
  step.

CI extends `tool/windows_first_run_smoke.ps1`: on the fresh profile it
picks Sunset and Carousel with the peers, checks Esc / Next keep them
unsaved and Next saves them to `library.json`; on the ROM step it browses
from `HOMEDECK_ROM_BROWSE_ROOTS` (the fixture root) to a fixture `Roms`
folder with 3 ROMs, uses it (`roms=3`), and after the scan checks
`romRoot`, 3 emulated apps, Carousel on Home (`home-layout-state`) and the
first pin; Run setup again shows the saved theme and layout. Zero hung
WM_NULL probes. Checklist: `docs/proof/m81-ally-checklist.md`.

**Ally fixes @ 3c33064 (M81).**

- Windows folder dialog. Escape did not close it and leaked to setup
  (Back to Stores), and the first open painted blank and ignored input for
  about 80s. Cause: the runner did not know a modal dialog was up. The
  low-level hook still treated HomeDeck as foreground (same PID), consumed
  Esc as `dismissOverlay` and arrows as `nudge`, and `FlutterWindow`'s
  per-message force-wake drain kept the dialog's modal loop busy, the same
  interaction M61 fixed for classic Open (~35s there). Fix: Dart wraps the
  file_selector call (`pickFolderModal`, also used by Settings "Choose ROM
  folder") in a new `setModalDialog(true/false)` runner method, which sets
  M61's `picking_file_` gate: the hook passes every key to the dialog, the
  drain and the empty-rescan kick drain pause, and bare-key actions are off
  until it closes. Setup also ignores every input (D-pad, A/B/Start, keys,
  peers) while the dialog is up. CI opens the real dialog in the first-run
  smoke, checks it answers WM_NULL, closes it with Esc and checks setup is
  still on the ROM step.
- ROM extensions. `kRomExtensions` (`lib/platform/rom_library.dart`, the
  one list, used by the scanner and the setup count through
  `isRomFileName`) now covers nes, sfc, smc, snes, gb, gbc, gba, nds, 3ds,
  cia, n64, z64, v64, wbfs, rvz, xci, nsp, md, gen, smd, sms, gg, pce, a26,
  lnx, ngp, ws, iso, cue, bin, chd, cso, pbp and the archives zip (already
  scanned) and 7z. A `.bin` in a folder that has a `.cue` sheet is a track,
  not a game (the `.cue` is the game); a lone `.bin` still counts.


### M82-core Per-game settings (game detail → Game settings)

The parity-gap Game detail row still said "no achievements or per-game
settings". M82 adds iiSU's per-game options as a controller panel, opened
from the detail page (new "Game settings" action after Manage Media) or the
Start / `+` tile menu ("Game settings" on a focused game).

- Storage. `library.json` gets `gameOverrides: {<game id>: {name, hidden,
  folder, args, workingDirectory, maximized, shortcutTarget,
  shortcutArgs}}` (only set keys are written) and `showHiddenGames`. The
  scanned `AppRecord` is never edited. Scans only ever append records and
  dedupe against `LibraryController.rawApps` (what the scans found), so a
  rescan cannot wipe or duplicate a renamed / relaunch-optioned game, and
  Reset is "drop the entry". Removing a game drops its entry.
- One effective record. `LibraryController.apps`, `byId`, `recentApps`,
  `librarySections` / `libraryFolders` (and so Search, which indexes the
  sections), collections and the Home slots all read
  `applyGameOverrides(raw, overrides)`, cached per state. That is how a
  change applies live everywhere (tiles, detail page, Search, Recents,
  collections, Jump back in) without each screen knowing about it. Art and
  the Steam detail facts stay keyed on the raw record, so a rename never
  re-keys `art\<slug>\` overrides.
- Hide. Hidden games drop out of Library folders, Search, collections,
  Recents and Jump back in, and their Home slot reads empty (the pin stays,
  so unhiding puts the tile back in place). `apps` (and so the empty
  library / M60 empty-rescan path) still counts them: hiding every game
  never shows the empty-library call to action. Settings → "Show hidden
  games" (shown once any game is hidden, or while on, so the Settings rows
  and their D-pad order are unchanged for everyone else) brings them back
  to Library and Search only, to find and unhide them.
- Folder override. Native games pick a store folder (`store:<wire>`, the
  Storefront list; "Other / Standalone" is labelled "PC"), ROMs a console
  (`console:<wire>`). It changes `store` / `console` on the effective
  record, so it shows in "By app" for native games and "By console" for
  ROMs; "By console" keeps every native game in Native, as before.
- Launch options by kind (`gameLaunchKind`):
  - local `.exe`: extra arguments (tokenised like ROM templates, quotes
    honoured) appended to the target's own, a working folder, and a
    "Start maximized" hint (ShellExecute `SW_SHOWMAXIMIZED`).
  - `.lnk`: the same. The shell runs a shortcut in its own "Start in"
    folder whatever lpDirectory says, so saving a working folder resolves
    the shortcut once (the existing `resolveShortcut` runner method) and
    the launch runs its target with the shortcut's arguments plus the
    extra ones.
  - ROM: the arguments replace the emulator template (`{rom}` is the ROM;
    the default template is shown), plus working folder and maximized.
  - Steam (`steam://rungameid/<id>` with a real 32-bit app id): one
    "Steam launch options" text. Valve documents arguments only for
    `steam://run/<id>//<args>/`; `rungameid` has no documented arguments
    form, so a game with options launches through `steam://run/...` (spaces
    and quotes percent-encoded) and one without keeps `rungameid`. Steam
    may ask the user to confirm a launch with arguments; the Ally checklist
    watches it. Non-Steam shortcuts (64-bit ids) are read-only.
  - Other store URIs (Epic, GOG, Xbox, EA …): read-only, "Set in <store>".
- Launch path. Nothing new: the effective target goes through the same
  mirror (`setFocusedLaunch`, now with `workingDirectory` / `maximized`)
  and channel `launch` into `HomedeckWin32::Launch`, whose worker thread
  calls `RunShellExecute` with `lpDirectory` and `nShow`. The dispatch
  trace adds ` cwd=<dir> max=<0|1>` only when either is set. A working
  folder that does not exist: the adapter's validation reports it before
  ShellExecute on the Dart path. On the mirrored Enter path the launch
  worker checks the folder (`GetFileAttributesW`) before ShellExecuteExW,
  which otherwise starts the game anyway from the default folder (the
  first CI run saw exactly that), and reports `launch_result ok=false`;
  the runner asks Dart, which validates and shows the launch error toast
  (`launch_failure` is traced). A launch with a working folder or maximized hint never falls
  back to the Dart FFI / `Process.start` paths, which would drop them.
- Panel. Rows: Name, Hide, Library folder, launch arguments (labelled for
  the kind), Working folder and Start maximized (local / shortcut / ROM
  only), Reset all, Done. D-pad up / down pick a row; left / right step the
  folder, toggle hide / maximized, and flip the working folder between
  Default and the game's own folder; A opens the on-screen keyboard for
  name / arguments / folder. The keyboard is M70's with, for arguments and
  folders, a symbol row (`- _ . : \ / = " + , ( )`); physical typing works
  too: while the panel keyboard is open the runner hook types letters,
  digits, printable ASCII symbols, space and Backspace into it
  (`TranslateSearchKey(..., symbols)`), and Enter is one consumed confirm.
  Done saves; an empty name resets to the store name; B on the keyboard
  cancels, B on the panel returns to the detail page (or the tile). When
  the change moved the game out of the open folder (hidden, or moved to
  another folder) focus goes to the game that took its cell.
- UIA (x slots 160-169). `game-settings-state` (Text, 160) Name
  `game=<id> ui=<open|keyboard> row=<name|hidden|folder|args|cwd|
  maximized|reset|back> hidden=<0|1> max=<0|1> folder=<wire>
  kind=<local|shortcut|rom|steam|store> field=<none|name|args|cwd>
  text="<keyboard text>" cwd="<..>" name="<..>" args="<..>"` (quoted, `\`
  and `"` escaped). Buttons `game-settings-open` (161: a focused game with
  nothing open, or a detail page), `-rename` (162), `-hide` (163, toggles),
  `-folder` (164, next folder), `-args` (165), `-cwd` (166), `-reset`
  (167), `-done` (168: keyboard Done, else close the panel). Toggle
  `settings-show-hidden` (169) while Settings is open. Invoke posts
  `gameSettingsPeer`. An empty library never calls `setGameSettingsPeers`.

CI adds `tool/windows_game_settings_smoke.ps1`: a Start Menu fixture with a
compiled `ArgvFixture.exe` that appends its argv and current folder to a
file. Rename, hide / Show hidden games / unhide, move to Steam, then
arguments and a working folder typed through the hook (VK_PACKET) and one
Enter: the fixture saw exactly those args and that folder, launched once on
the worker thread. A missing working folder ends in the error toast with no
run. A rescan and a relaunch keep `gameOverrides` byte-for-byte; reset
clears one game. Zero hung WM_NULL probes. The game detail smoke now steps
five actions to reach Remove. Checklist: `docs/proof/m82-ally-checklist.md`.

**Ally fixes @ 369d55d (M82).**

- G10, the working folder after Reset. A Start Menu shortcut the scan
  resolves to its `.exe` launched with `lpDirectory` null, so the game
  inherited HomeDeck's own current directory instead of the shortcut's
  "Start in". This was already so on `main` @ 2bd1ca3 (`RunShellExecute`
  never set `lpDirectory`); M82's Reset only made it visible. Now the
  runner's `resolveShortcut` also returns the shortcut's working directory
  (`IShellLinkW::GetWorkingDirectory`, environment variables expanded), the
  Start Menu scan stores it as `LaunchTarget.startIn` (persisted), and a
  launch passes it as an optional folder (`workingDirectoryOptional`). The
  launch worker uses, in order: the Game settings working folder (strict:
  missing fails the launch, as before), the scanned "Start in" (lenient:
  missing is skipped), then the `.exe`'s own folder. A `.lnk` launch keeps
  `lpDirectory` null so the shell applies the shortcut's own folder; a URI
  has none. Games scanned before this fix have no `startIn` and start in
  their `.exe`'s folder until a fresh scan adds them again.
- Typing scope. The name keyboard now takes symbols too (`-`, `=`, `\`,
  `:`, …; "Half-Life: Alyx"), on screen and through the hook. With the
  panel up and no field open, the runner hook swallows the bare action keys
  (letters, digits, OEM symbols, Delete, Backspace, Space; trace
  `game_settings_key_blocked`) so `=` / `-` / `s` / `p` / `a` cannot act on
  the screen behind it, and Start / `=` never open the tile menu over the
  panel in Dart either. Confirm guard after opening the panel or a field:
  150ms for the runner's consumed Enter (one confirm per press, so only a
  duplicate delivery can be that close), 450ms for a Flutter key copy. The
  Ally saw an Enter about 350ms after opening dropped by the old 450ms
  guard.
- Hidden pinned games. Hiding a pinned game now takes it off Home and
  closes the page up (`HomeLayout.collapsing`) instead of leaving a blank
  slot; `GameOverrides.homeSlot` remembers its slot in the "full" Home
  (every hidden game put back), so unhiding, Reset, or "Show hidden games"
  inserts it back exactly where it was whatever order games were hidden
  in. While "Show hidden games" is on, hidden pinned games are on Home too,
  dimmed with a hidden badge (the badge also marks them in Library);
  turning it off takes them off again. Pinning a hidden game while hidden
  games are not shown only records the slot; unpinning forgets it.
- Steam's own "launch with arguments" confirmation cannot be answered
  with Enter or the controller (it needs a click). The panel shows "Steam
  asks to confirm launch options; use the touchscreen or mouse" for Steam
  games. HomeDeck does not click or drive Steam's UI.

### M83-core Local Notifications and the parity-gap refresh

The bell opened an empty panel fed by Steam scan status lines only (kept in
memory, lost on restart). M83 makes it list events HomeDeck itself saw, with
no network: what iiSU's notification centre does for a local library.

- Store. `NotificationsStore` (`lib/core/notifications.dart`), newest
  first, at most 50, in `<support>/notifications.json` (version 1),
  written atomically through the isolate runner. It follows the
  `SearchHistoryStore` rules: no disk IO while `active` is false, and the
  app keeps it false while any scan is busy and at cold empty rest (the
  same scan gate as art, Recents, collections and search history), so no
  notification IO starts on the M60 empty-rescan path or a scan commit.
  Once loaded, or after a local event, it can write at empty rest so
  removing the final game and scan errors are persisted too. Events posted
  before the first read show at once and are merged on top of the file.
  A corrupt file starts empty.
- Kinds (`NotificationKind`, wire names in the file and the UIA state):
  `games-added`, `game-removed`, `launch-failed`, `scan-error`,
  `setup-error`, and `achievement` — a typed hook with an
  `achievementUnlocked(gameId, name, count:)` poster and its row, icon and
  A action, but no data source: Steam achievements are PR #85 (open,
  pending the owner). When #85 lands its "unlocked since last check" calls
  that poster.
- Where events come from. All in `LibraryController`, so every caller is
  covered without touching the screens:
  - Scan batches. `importDiscovered` (every store scan, including Rescan
    all, first-run setup, the M74 background rescan and the bare-key
    scans) opens a batch; `_importFound` collects the ids it commits;
    Rescan all, first-run setup and `backgroundRescan` wrap their whole
    run in an outer `beginScanBatch` / `endScanBatch`. The outermost end
    posts one "N new games added" (names: "A, B and 3 more") for the
    games still in the library. No timer: nesting is explicit, so tests
    and the Rescan all loop are deterministic. The M60 sync Epic fixture
    import (`importEpicFixtureSync`) is deliberately untouched: it does
    not post (its games then dedupe in the async Epic scan, which adds 0).
  - Scan errors. A store whose discover throws posts "<Store> scan
    failed" with the error text (trimmed to 200 characters) and rethrows
    as before, so Rescan all still moves to the next store.
  - Removal. `remove(id)` posts "Game removed" with the old name.
  - Launch failures. `launch(id)` posts "Couldn't start <name>" with the
    failure headline and detail on any `LaunchFailure`. The runner's
    mirrored Enter asks Dart to validate on a failed ShellExecute
    (`RequestDartLaunch`), which lands in `launch`, so native and Dart
    launches are both covered. The same game failing again within a
    minute replaces the newest entry instead of stacking.
  - Setup errors. First-run `_advance` (the look / ROM steps' preference
    writes) posts "Setup: <step> failed" instead of swallowing the error.
- Never in the way. Posting only repaints the badge: the panel never opens
  by itself, nothing requests focus, no toast. A game in front never sees
  HomeDeck move (the widget test launches a game, posts two events and
  checks the primary focus is the same node and the panel closed).
- Panel. Slide-over as before, now with rows: an icon per kind, or the
  first game's cover with a small kind badge; title, detail, relative time
  ("Just now", "5 min ago", "3 h ago", "Yesterday", "Thu 09:05",
  "11/02"); a dot and bold title on rows that were unread when it opened.
  D-pad up / down walk the rows and then "Clear all" (stops at the ends);
  A on a row goes to its place and closes the panel; X dismisses the
  focused row; A on Clear all empties the list; B closes. Pointer: tap a
  row, its ×, Clear all. Opening marks everything read (the badge clears
  at once).
- A goes to: games added → the Library tab, the folder holding most of
  the new games, focused on the first of them (`_focusLibraryRecord`); a
  removed game → the Library root; a launch failure or an achievement →
  the game's detail page (Play / Game settings are one D-pad move away;
  Achievements tab if the game is gone); scan / setup errors → Settings.
- Badge. A red count (9+ above nine) on the bell in the top bar, on every
  tab; the Semantics value reads "<n> unread".
- Runner routing. While the panel is open `_overlayOpen` is true, so the
  Enter mirror is cleared and the runner's Enter becomes `launchFocused`,
  which now counts as a confirm for the panel (same as the Recents
  drawer); the duplicate Flutter Enter is dropped by
  `_isSecondConfirmOfPress`. Arrows reach `_onDirection` through the
  hardware-key path while it is open.
- UIA (x slots 170-175, 176-179 spare). `notifications-state` (Text, 170)
  Name `open=<0|1> unread=<n> count=<n> focus=<id|clear|none>
  kind=<wire|none> first=<wire|none>`, shown once the library has games
  and the file has been read (never on the empty library, so the M60
  dumps are unchanged). Buttons: `notifications-open` (171, panel closed
  and no other overlay), `notifications-activate` (172, A on the focused
  row), `notifications-dismiss` (173, a row focused), `notifications-clear`
  (174), `notifications-close` (175). Invoke posts `notificationsPeer`.
- Dropped: the old in-memory Steam status lines (`_rememberNotification`).
  "Added N Steam games" is now the games-added entry; "No new Steam
  games" was noise for a notification centre and stays in Settings.

CI adds `tool/windows_notifications_smoke.ps1`: a Start Menu fixture
populated through the M60 empty rescan shows `unread=1
first=games-added`; `notifications-open` reads all; Enter opens the folder
with a new game focused and launches nothing; a bare `p` scan that adds two
more posts again; a shortcut whose exe was deleted fails on Enter
(`launch_failure` traced, toast) and posts `launch-failed`;
`notifications-dismiss` removes it; a kill + relaunch keeps two read
entries; `notifications-clear` empties it and a relaunch stays empty; zero
hung WM_NULL probes. Checklist: `docs/proof/m83-ally-checklist.md`.

Windows validation: the notification widget tests use the existing
`HomeScreen.confirmationClock` to advance between distinct gamepad presses.
Pumping fake widget time does not advance the wall clock used by the echo
guard; the second A in the scan-error → Settings → setup-error → Settings
test could therefore be dropped on a fast Windows runner. Runtime guard
durations and notification activation behavior are unchanged.

Parity gap. `docs/parity-gap.md` is rewritten against `main` @ `becbf6c`
plus M83: the feature table now matches main (folders page since M64,
Carousel / XMB, Collections, Jump back in, Manage Media, Home edit mode,
fuzzy search, first-run look / ROM steps, per-game settings, sleep /
resume, CI fixes), each row with its milestones; the M64 ranked list is
kept as "Closed gaps" with where each closed; what remains is ranked:
achievements (#85, pending owner), physical controller checks (deferred
by the owner), small offline polish, and the online-only features
(Friends, online notifications, online art scraper, exact Steam
achievement times).

### M84 AMD driver crash hardening (art / texture lifetime)

Ally evidence: three Application Error 1000 entries on three builds (Dec 5
17:02:05, Dec 13 20:05:49, Dec 14 16:19:34), all `homedeck.exe`, faulting
module `amdxx64.dll` 32.0.32015.14001 (AMD's D3D11 user-mode driver),
0xc0000005 at offset 0x9d215. Unlike M77 (RIP=0 after
`imageCache.clear()` / `clearLiveImages()`), the fault is inside the driver.
The Dec 14 one came during `windows_search_smoke.ps1 -Layouts`, right after
focus moved to the Moon Kart folder result and before Sun Kart: quick focus
moves over art with crossfades running. Twelve reruns did not reproduce it.

Minidump (`homedeck.exe.29380.dmp`, read later with CDB on the Ally): the
faulting thread was unnamed thread 20, a c0000005 read of address 0x4c at
`amdxx64+9d215`. Its stack holds only AMD driver frames down to
`BaseThreadInitThunk`, so the fault happened on one of the AMD driver's own
worker threads. No Flutter, Impeller or ANGLE caller was on that stack. The
read of 0x4c looks like a null object plus a field offset inside the
driver. That fits a driver-internal race on work queued earlier (texture
uploads or blur passes from the render / IO threads) rather than a bad
pointer passed in by HomeDeck. It does not identify which submission
triggered it.

Renderer. The runner never chose one: the stock 3.50 engine renders with
**Impeller on OpenGL ES through ANGLE's D3D11 backend**, and ANGLE takes
the D3D11 hardware device first, then feature level 9_3, then WARP only if
hardware fails (`egl/manager.cc`). The engine has no runtime switch for
WARP. Its only levers are `GpuPreference`, which does nothing on the
Ally's single iGPU, and `ImpellerSwitch`.

Suspected cause (the dump confirms only that the fault is inside the
driver, on its own thread): a fast D-pad sweep
put too much art on the GPU at once, and the AMD driver faulted under that
load. Each focus change (1) started a new 1920 px hero decode and texture
upload, (2) keyed a new `ArtBackdrop` into an `AnimatedSwitcher` whose
fading-out children all stayed mounted, each a blurred (`ImageFiltered`),
`Opacity`, `RepaintBoundary` full-screen layer, and (3) did the same for
the folder portrait. Uncapped concurrent decodes of skipped-over tiles,
search thumbnails at a second decode size, and width-only `ResizeImage`s
(a tall custom image gets an unbounded height) added to it. No path still
evicts or disposes cached or live images. The M77 fix holds, and
`ArtFileImage.changed` only bumps a revision.

Changes. The default renderer is unchanged.

- **Bounded decodes everywhere.** `artImage(file, width:, height:)` in
  `lib/core/art_file_image.dart` is the only way art reaches an `Image`:
  `ResizeImage` with `policy: fit` and both sides bounded (height defaults
  to 2× width), no upscaling, and a 4096 px ceiling. Tile covers are
  360×720, tile icons 256, the folder portrait 720, the backdrop hero
  1920×1080, detail art 520 and its logo 600×300, Manage Media thumbnails
  240. Search results, Jump back in, Recents, notifications and the
  collection mosaic now use the tile bounds, so they share the tile's
  decode and texture and don't start a second one.
- **At most two concurrent decodes.** `ArtFileImage` reads, decodes and
  takes the first frame inside one of two shared slots (newest request
  first), then disposes the codec before the image reaches the cache. Art
  is single-frame, so it uses `OneFrameImageStreamCompleter`. Dynamic
  border sampling (`sampleArtColor`) runs in the same slots.
- **Swaps wait for focus to settle.** `SettledArt` (`lib/ui/settled_art.dart`)
  changes the Home backdrop key and the folder portrait only after focus
  has rested for 120 ms (`artSettleDelay`). If focus returns to the game
  already shown, the pending swap is cancelled. Colour and appearance
  changes for the shown game apply at once. Both `AnimatedSwitcher`s use
  `newestOutgoingLayout`, so at most one layer fades out under the new
  one. Older layers leave the tree; their `ui.Image`s are released by the
  framework's own reference counting, not by our code.
- **Generated icons** dispose their `picture.toImage` texture right after
  the PNG bytes are read (awaited), instead of leaving it to the GC.
- **Opt-in renderer.** `--renderer=skia|impeller` or
  `HOMEDECK_RENDERER=skia|impeller` (the flag wins) calls
  `DartProject::set_impeller_switch` in `windows/runner/main.cpp`; any
  other value keeps the engine default. Dart traces `renderer <default|
  skia|impeller>` at startup. Use it only for an A/B on the Ally if the
  crash survives this hardening. Switching the default needs a crash-free
  long stress on Skia **and** a reproduction on Impeller.

Tests: `test/ui/settled_art_test.dart` (immediate first key, a 20-key sweep
swaps once, return-cancel, ≤2 layers), `test/core/art_file_image_test.dart`
(bounds, shared cache key, slot cap and LIFO order, release on failure,
renderer parsing). `test/ui/game_art_test.dart` now waits
`artSettleDelay` before the crossfade.

Harness: `tool/windows_art_stress_smoke.ps1`. A 30-game Steam fixture
(3840 px heroes; every fifth game has a 600×9000 cover and a 1000×6000
hero), with pins and recents seeded while stopped. Rapid one-key D-pad
sweeps cycle through the Library folder, Search results, Carousel, XMB,
Standard and Jump back in. Gates: the process is still alive, 0 hung WM_NULL
probes, no event 1000/1001 for homedeck.exe, and every phase moved focus.
CI runs `-Minutes 3`, plus `-EmptyHome -Minutes 1`: the same fixture with
no pins and no recents, where Jump back in must SKIP. The Ally runs
`-RealProfile -Minutes 20` or longer (nothing written, scanned, pinned or
launched).

Harness fix after the Ally run @ d143d86. The product passed: about 70
minutes of stress with no crash and 0 hung probes, plus M60 ×2, M72, M77,
M80 with `-Layouts` ×5 and Settings over Library. The harness failed on the
real profile, whose Standard Home has no pins, no recents and heroes off.
`OnHome` wanted `jump-back-state` or Carousel / XMB, so "Home not reached"
repeated and every phase ran 0 times. Home is now detected by
`home-layout-state`, which the app shows on the Home tab in every layout,
including an empty Standard Home, and hides on other tabs. A phase with
nothing to move over is logged as SKIP with its reason instead of FAIL:
Jump back in with no cards, or a Home layout that moved nothing while it
showed `index=0/0`. Library folder and Search never skip and must move
focus. A copy of the same profile with 10 pins, six recents and heroes on
had already passed all six phases over 25 minutes. Checklist:
`docs/proof/m84-ally-checklist.md`. Empty-rescan, launch and M60 paths
are untouched.

M78 follow-up after Ally FAIL @ fa3b896 (premature refresh on 3 of 8
launches): a Steam launch can flap HomeDeck back to the front for a second
while Steam starts the game (`src=lifecycle` 4 s after a Recents dispatch,
game in front 2 s later); that flap consumed the one per-launch return and
the real return 16 s later, which came with no focus event, got nothing.
Now focus and lifecycle events never decide a return on their own.
`LaunchReturnTracker` (`lib/core/launch_return.dart`) is armed by every
successful launch and fed one foreground sample per second
(`isForeground` from the runner, falling back to the last focus /
lifecycle state off-runner). The return counts only after HomeDeck was away
for 2 consecutive samples (`achievements_game_front` in the trace) and then
in front for 3 consecutive samples; any away sample in between restarts the
count, so a flap never counts. A tracked `.exe` / `.lnk` exit confirms at
once. Each confirmed return logs `achievements_return src=<foreground|
game_exit|session_end>` then `achievements_refresh why=resume`, exactly
once per launch; during a scan it waits and retries on the next sample, so
it never reads mid-scan. The refresh lands about 3 s after HomeDeck is back
in front. Resumes with no launch armed keep the 20 s throttle.

M78 follow-up after Ally FAIL @ 886456b (gate 15): `achievements_game_front`
fired while Steam's own window (steamwebhelper.exe) was in front, before the
game's window, on 4 of 8 launches; a long enough Steam window followed by 3 s
of HomeDeck would have confirmed a false return. The runner now answers
`foregroundProcess` (`self`, `shell`, and the foreground window's exe file
name). Samples are classified: HomeDeck; neutral (Steam's client / web
helper / service / overlay / crash reporter exes, the shell, desktop, lock
screen, or an unknown process); or game (any other process). Neutral
samples neither add to nor reset the game count, and they break HomeDeck's
front streak. `achievements_game_front exe=<name>` is logged only after
2 consecutive game samples (a HomeDeck sample resets that count). If no game
window is ever seen, only a tracked `.exe` / `.lnk` exit or session end
confirms the return (Steam launches that never show a game window get no
refresh, which loses nothing: no game ran). The next launch re-arms.

M78 follow-up for M84: the Achievements tab's game icons and every
achievement icon decode through `artImage()` (bounded width and height,
96 / 128 px), like all other art; no achievements surface creates its own
`ResizeImage` / `FileImage`.

### M85 Achievement-unlocked notifications

`docs/parity-gap.md` listed M83's `achievementUnlocked` kind as defined but
not fed. M85 feeds it from M78's offline Steam reads. Still no network and
no API key.

- Snapshot. `<support>/achievement_snapshot.json` (version 1) maps each
  Steam app id to the api names HomeDeck has seen unlocked
  (`lib/core/achievement_notify.dart`). Every batch read diffs the fresh
  data against it (`diffAchievementSnapshot`):
  - A game the snapshot has never seen is seeded silently, with its
    unlocks (even none) recorded and nothing posted (trace
    `achievement_notify_seed app=<id>`). That covers a fresh profile, a
    newly found game, and the many games a Rescan all brings in at once.
  - A known game reports the unlocked api names that are not in the
    snapshot, newest first.
  - Games with no data (no schema, unreadable) are left alone. Games
    missing from a read keep their entry, so a removed game that comes
    back is compared, not re-seeded.
  - The snapshot only grows (union). A stats file that reads "everything
    locked" for one refresh (corrupt or half-written while Steam syncs),
    or a stats reset, can never make the same unlocks post again.
  - A corrupt or missing file is an empty snapshot, so every game seeds
    and nothing posts. A failure never causes a burst.
- Where it runs. Inside the existing off-thread batch job
  (`readAchievementsBatchSync`, through `AchievementsLoader`): read Steam,
  read the snapshot, diff, write it atomically (temp file + rename,
  retried on sharing violations), return the news. There is no extra
  isolate hop, no IO on the UI isolate, and no new work at scan_end. The
  rescan refresh is the M78 one: it still runs only after the scan ends
  and only once achievements have been read in the session. Single-game
  reads (detail page) never touch the snapshot.
- Dedup across restarts. The snapshot is saved before the news returns.
  If the write fails, the batch reports nothing
  (`achievement_notify_save_failed`). The next refresh diffs against the
  old file again and posts once it can save, so an unsaved unlock is
  late, never doubled.
- When it posts. `AchievementsLoader.refresh(apps, why:)` passes the
  reason back with the batch (`onBatch`). A queued refresh keeps a
  notifying reason over `tab`. Reads for `rescan` and a return from a game
  (`resume`, `game_exit`, `session_end`) post one notification per game:
  "<Game>: N new achievements" ("1 new achievement"), detail
  "Newest: <name>", game id attached, trace
  `achievement_notify app=<appid> new=<n>`. The tab's own first read
  (`why=tab`) updates the snapshot without posting
  (`achievement_notify_absorbed`), because the user is already looking at
  the unlocks. Unlocked hidden achievements post their real name. Locked
  ones are never part of a diff, so a locked hidden name is never shown.
- Launch return reads before the tab. In M78 a confirmed return skipped
  the read (`skipped=not_loaded`) until the tab had been opened in the
  session. Now a confirmed return from a launched game always reads (when
  the library has Steam games): one off-thread batch per launch, never
  during a scan (it waits as before). Without this, unlocks earned in the
  first game of a session would only show up once the user opened
  Trophies. M78 gates 15 / 16 still hold: one `achievements_return` then
  one `achievements_refresh why=resume` per launch. Resumes with no
  launch armed, and rescans, still need an earlier read.
- Quiet, as M83. Posting only repaints the bell badge. It never opens the
  panel, moves focus or shows a toast, and a game in front keeps the front.
  The notification store's IO gate is unchanged. M83 has no on / off
  setting for notifications, so there is nothing more to respect.
  Achievement entries are exempt from M83's one-minute collapse (same kind
  and game replaces the top entry), because each carries distinct unlocks.
  The snapshot already dedups them.
- A on the entry opens the game's detail page with the achievements
  (Trophies) section open (`_openGameDetail(app, achievements: true)`).
  If the game has left the library, it opens the Trophies tab.
  Back (fix after Ally gate 4 FAIL @ 55321d9, where one B skipped the page
  and went straight back to Library): from a notification the first B
  closes the section onto the game's page with the Achievements action
  selected, and the second B returns to where the bell was opened (the
  Home tile, or the Library folder and tile, focus restored). Entering
  the section from the Trophies tab still goes straight back to the tab
  on one B (M78). `_openGameDetail(..., sectionBackToPage: true)`. Row art is
  the game's cover through M83's existing `artImage()` path. No
  achievement icon is decoded for a notification, so nothing adds image
  work when many games arrive (the Ally AMD crash after a 57-game Rescan
  all, M84).
- Test hook. `HOMEDECK_ACHIEVEMENTS_UNLOCKS=<file.json>` overlays extra
  unlocks on every batch read, so harnesses can make "a new unlock"
  without playing. Per app id it takes either a list of api names, or
  `{"unlock": n}` for the first n locked achievements in schema order,
  which works on the Ally's real library without copying Steam's files.
  Overlay unlocks are timed at the file's modification time. The file is
  re-read on every refresh, and when the variable is unset nothing
  changes.
- UIA (x slot 180; 181-184 spare). `achievement-notify-state` (Text) Name
  `snapshot=<games> seeded=<n> posted=<n> last=<appid>:<n>|none
  why=<last batch reason> save=<ok|failed>` (session counters). It is
  shown after the first compared batch of the session while the library
  has games, so it never appears at cold empty, where the M60 dumps stay
  unchanged.

CI adds `tool/windows_achievement_notify_smoke.ps1` on the M78 fixture
Steam root:
- A fresh profile imports with `s`, and `c` seeds silently
  (`snapshot=2 seeded=2 posted=0`, two seed lines, no achievement entry).
- The overlay unlocks Alpha's hidden achievement, and `s` posts exactly
  one (`posted=1 last=900001:1 why=rescan`, `first=achievement`, the panel
  stays closed). A second `s` adds nothing.
- `notifications-open` then Enter opens `game-achievements-state
  game=900001 unlocked=4 total=5 state=ready section=open` with no launch.
- After a kill and relaunch with the same overlay, `c` and `s` post
  nothing and the notification count is unchanged.
- WM_NULL probes report 0 hung.

Checklist: `docs/proof/m85-ally-checklist.md`.

### M86 Collections polish: pin a collection to Home, reorder its games

Closes the first two items of parity-gap "Remaining gaps" 3. Offline, no
new files, no new image work.

- **Second Home slot kind.** A Home slot holds a game id or a collection
  slot id `collection:<collection id>` (`lib/core/models/home_layout.dart`
  `collectionSlotId` / `collectionIdOfSlot`). Game ids are UUIDs, so the
  prefix never collides with one. It is stored as that plain string in
  `home.slots` in `library.json`: a profile without collection slots loads
  and saves byte for byte as before (unit-tested), and an older build
  reads the string as an unknown game id (an empty cell) and writes it
  back unchanged, so a downgrade and upgrade keeps the pin. A
  `{"collection": "<id>"}` entry also reads as a collection slot, and a
  bare `collection:` reads empty. No version bump. Swap, move, carry,
  restore-on-cancel and page removal treat a collection slot like a game
  slot. `restoreHomeSlots` keeps a collection slot while its collection
  exists.
- **What Home shows.** `LibraryController.homeSlots()` reads a collection
  slot as empty until `collections.json` is read (the store is inactive
  on a cold empty library and during scans, as M73) and once the
  collection is gone. `homeCollection(slotId)` returns its Library folder
  (the games it shows, hidden ones left out). The tile
  (`HomeCollectionTile`, `lib/ui/platform_folder.dart`) is the Library
  folder's face, square like a game tile: one cover, or a 2×2 mosaic of
  the first four games' box art, through the same bounded `artImage()`
  path (M84; the same files the folder tile already decodes, so nothing
  new is decoded), the collection badge, and "Name · count" on a band.
  Carousel and XMB get the same face via `HomePin` (game or collection,
  slot order) and `XmbItem.collection`; Carousel's title / subtitle and
  XMB's row title show the collection name and "Collection · N games".
  Jump back in, Recents and the XMB Recents column are built from recents
  and never read Home slots, so they stay games only.
- **Pin / Unpin.** From the collection folder's options (`-` / View on
  the Library folder: Rename, Pin to Home / Unpin from Home, Reorder
  games, Delete collection) and the Start menu ("Pin collection to Home",
  "Unpin collection from Home"). Pin takes the first empty slot and
  leaves focus on the folder in the Library (unlike a game's Add to Home,
  which jumps to Home: a collection pin is usually one of several Library
  edits). `-` on a Home collection tile opens the same options, and the
  Start menu on it offers Unpin.
- **A / B.** A (or Enter, a tap, `collection-home-open`) on a Home
  collection tile opens its folder in the Library on the first game.
  `_collectionConfirmedAt` drops a late copy of that Enter for 450 ms,
  and the runner consumes Enter while a collection tile is focused, so a
  slow second copy can never launch the folder's first game. B (or the
  breadcrumb) from that folder returns to Home with the same tile focused
  (same page; the XMB column it was in). Opening any other folder or
  changing tabs forgets the way back.
- **Rename / delete.** The slot holds the collection id, so a rename
  shows on the next frame. `LibraryController` listens to the collections
  store and, once it is read, empties any slot whose collection is gone
  (one library.json commit; only when such a slot exists). Deleting from
  the Home tile's options leaves Home focus on the emptied cell.
- **Home edit mode.** A collection tile is picked up / carried / dropped /
  cancelled like a game tile (Standard), and X / Remove takes it off Home
  in every layout (the collection stays). Media on a collection tile says
  "Pick a game tile to change its art."
- **Reorder.** "Reorder games" (options sheet, Start menu, or
  `collection-reorder`; collections with two or more shown games) opens
  the folder if needed and carries the focused game (from the Library
  root: the first). D-pad moves it one place (Up / Down a row of three),
  A / Enter drops, B cancels and writes the order from before Reorder
  back. LB / RB, Start and `-` do nothing while carrying, a tab change
  cancels, and the runner consumes Enter (one confirm, never a launch).
  Each step is stored through `CollectionsStore.reorder` (coalesced
  off-thread writes as every M73 edit), so the folder, Search's folder
  result and XMB show it at once. `movedInCollection` moves a game among
  the games the folder shows, and hidden or removed games keep their
  stored positions.
- **UIA (x slots 190-196; 197-199 spare).** `collection-home-state`
  (Text): `pins=<n> slots=<i>:<id>,… focus=<id|none>
  where=<home|library|folder|none> pinned=<yes|no|-> reorder=<off|i/n>
  last=<action> order="<game>"|…`. Buttons `collection-home-pin`,
  `collection-home-unpin`, `collection-home-open`, `collection-reorder`,
  and while carrying `collection-reorder-drop` /
  `collection-reorder-cancel`. Hidden until `collections.json` is read and
  under Settings / full-screen pages (as M73), so the M60 cold-empty dumps
  are unchanged.
- **Traces.** `collection_home_pin id= slot=`, `collection_home_unpin id=
  from=<library|home|home_edit|delete> slot=`, `collection_home_open id=
  games= layout=`, `collection_home_back id= on_home=`,
  `collection_reorder_start id= at=i/n`, `collection_reorder_move id=
  from= to=`, `collection_reorder_drop id= at= changed=`,
  `collection_reorder_cancel id=`, and the runner's
  `enter_confirm target=collection_home|collection_reorder`.

The M73 options sheet now has more rows, so its widget test walks Down to
Delete. CI adds no new smoke; the widget tests cover pin, open, back,
edit-mode remove, rename / delete propagation, reorder drop / cancel and
Carousel / XMB.

Checklist: `docs/proof/m86-ally-checklist.md`.


### Optional SteamGridDB covers (opt-in follow-up to M65/M77)

M65/M77 deliberately left online covers for a later opt-in; no implementation
or overlapping open PR existed when this slice began from origin/main.
Manage Media now adds a separate SteamGridDB entry after the existing Close
row. It searches only on explicit action using the displayed game title,
requires a matching game selection, lists static portrait covers with their
artist/id, downloads only the chosen preview, then requires explicit Save.
Reset cover removes the resulting local override using the existing slot flow.
B cancels key entry or returns to local slots without changing art.

- Local resolution, local import/reset, offline startup, art priority and all
  four existing slots remain intact. Saved covers are normalized PNG files in
  the existing art/<title-slug>/cover.png location and refresh through the
  existing art cache invalidation. No key, remote URL or API response is
  persisted in preferences, recent folders, artwork indexes or exports.
- A dedicated generic Windows Credential Manager target,
  HortonPress/HomeDeck/SteamGridDB, stores the per-user API key with
  CRED_PERSIST_LOCAL_MACHINE (same Windows user on this computer only).
  Masked physical/controller entry supports replacement, cancellation and
  explicit removal. No bundled key, environment key, Keychain access or
  fallback plaintext storage exists. Vault errors fail closed. The native
  keyboard hook forwards characters only while this masked entry is open;
  status exposes a typing boolean, never input content.
- Bearer authorization is restricted to https://www.steamgriddb.com:443
  under /api/v2/. Every redirect is rejected. Cover bytes come only from
  https://cdn2.steamgriddb.com/grid/ without authorization, credentials,
  query strings or redirects. Identity encoding, 1 MiB API / 12 MiB image
  limits (declared and streamed), 10-second connection and 25-second whole
  request limits bound transfers. Failures expose fixed messages only.
- Only static PNG/JPEG downloads are accepted; worker-isolate decoding
  checks metadata before pixels, caps dimensions at 4096 and allocation at
  8 million pixels, rejects animations and resizes to 1200 px. Existing
  atomic same-name replacement is reused after validation; failure preserves
  prior artwork. Remote metadata never drives an automatic preview or save.
- Tests use synthetic credentials, an in-memory vault and mocked HTTP only.
  Security tests cover origin tricks, redirects, auth/rate failures, byte
  limits, malformed data and decode limits. Widget coverage exercises the
  keyboard/controller route through preview/save/removal. Windows credential
  ABI and physical-device behavior remain pending; checklist:
  docs/proof/steamgriddb-windows-checklist.md.
- The M60 paths, peers, force-wake drain and harness are unchanged. No Ally
  access, release, merge or changes to PR #94 are part of this work.

Validation on Orca Mac: `flutter test` passed 726 tests (5 existing skips),
then 17 focused security/media tests passed after final keyboard-bridge
changes. `flutter analyze --no-fatal-infos` passed with 7 existing infos.
Official contracts consulted: [SteamGridDB API v2](https://www.steamgriddb.com/api/v2)
and [Windows CREDENTIALW](https://learn.microsoft.com/en-us/windows/win32/api/wincred/ns-wincred-credentialw).


### SteamGridDB review follow-up: empty focus and cancellable reads

Independent review of PR #97 at 863a8ee found two controller usability gaps:
empty game/cover results selected a nonexistent row, and the write guard also
blocked Back for read-only requests. Regression tests reproduced both on the
original archive before fixing them. Empty results now focus the visible,
actionable Search row. Lookup, cover-list and preview operations have a
separate generation guard: Back immediately returns to local slots, while
late results, errors and busy cleanup cannot affect a departed or newer flow.
Explicit credential writes/deletion and cover saves retain their persistence
and refresh dismissal guards. Bounded abandoned HTTP may finish in the
background; no late result is published.

Tests cover empty game and cover paths, visible selected Search, stalled HTTP,
late success/error after Back and newer requests, preview invalidation,
genuine cover persistence/refresh and synthetic credential save/removal guards.
The Windows same-name image replacement test now runs persistence on the real
worker and pumps fake-async image read/close callbacks concurrently, preventing
its own synchronous retry loop from starving handle cleanup under CI load.
Product local-file replacement and all M60 code/harness paths are unchanged.

### Per-game artwork ownership (SteamGridDB follow-up)

The temporary #94/#97 combination reproduced a pre-existing offline gap:
distinct game IDs named "Pilot: One" and "Pilot One" shared the same title
slug and editing one overwrote the other's cover. Four lasting regressions
failed on 5ecf270 for same-title and punctuation collisions with both local
imports and mocked SteamGridDB downloads.

New media writes use art/games/<sha256(UTF-8 stable HomeDeck game ID)>/
<slot>.png. The fixed lowercase hex namespace is bounded, filesystem-safe
and case-sensitive by identity even on Windows; it never includes a title
or launch path. Existing stable record IDs survive rename and persistence.
The existing atomic replacement and image revision invalidation are reused
for local and downloaded art. Legacy art/<title-slug>/ files remain read-only
per-slot fallbacks when no owned override or reset marker exists; there is
no automatic move, copy, rename or deletion of shared legacy files.

Reset first durably writes the game's <slot>.default marker, then removes
only that game's owned slot aliases. The marker suppresses legacy art for
that slot and ID, so reset means resolved Steam/GOG/icon/placeholder default
rather than silently resurrecting the old shared image. Other slots and
games retain their art. A new explicitly chosen override takes precedence
over a marker; subsequent reset keeps suppression. Marker-write failure
leaves the old image intact. To deliberately opt back into legacy fallback,
a user can remove that game's marker manually; no automatic migration or
restore action changes shared files.

The resolver fingerprint is versioned for the new precedence. A custom-art
disk-index entry is validated off-thread before it may paint in a new
session: an index saved before a reset must not resurrect a still-existing
legacy cover. Store-default index entries retain their existing fast path.
The lazy/scan gates and M60 code paths are unchanged. Media smoke resolves
the stable fixture ID to the same SHA-256 directory.

Coverage includes safe/long/case-varied IDs, same-title and punctuation
collisions, local/downloaded writes, non-destructive legacy reads, per-slot
reset markers, alias suppression, ordinary Steam fallback, rename,
reopen/persistence, reset failure, image refresh and stale index handling.
Device checks remain in docs/proof/steamgriddb-windows-checklist.md; Mac
mocks do not prove Windows file sharing or native credential behavior.

### Artwork identity review: malformed strings and file candidates

Two independent controls reproduced failures on 9d4ba2e: imported JSON IDs
containing distinct lone surrogates aliased through UTF-8 replacement, and
a directory named cover.png shadowed a surviving box.jpg after a failed
replacement. Lasting regression tests now cover both failure paths.

Every well-formed UTF-16 string still uses the exact prior UTF-8 SHA-256
directory, including literal U+FFFD, composed/decomposed text and valid
surrogate pairs. No valid-ID path is migrated or reinterpreted. An ID with
any unpaired surrogate instead uses art/games/utf16/<sha256(UTF-16BE code
units)>/. All original code units are retained without replacement, and
the namespace is disjoint from every valid-ID digest directory. Former
lossy malformed-ID folders are left untouched and are not read as owned
art for a malformed ID: they may belong to a legitimate U+FFFD-containing
ID, so automatic assignment or migration would be unsafe. A user may
explicitly reselect an old image; legacy title-folder fallback otherwise
keeps its established read-only behavior.

Image candidates now require a non-empty real file. A directory (or empty
file) named as an image cannot suppress a valid owned alias or legacy
fallback after import/download failure. Reset suppression and non-destructive
legacy handling are unchanged.

Frozen cross-language path vectors cover valid UTF-8 and malformed UTF-16
identities, and the Windows media smoke extracts/tests its pure path helper
against those same vectors before normal Flutter tests in CI. No M60 polling,
Search, Library or credential code is changed. Windows runtime and device
checks remain deferred; the path helper contract is tested on Mac PowerShell.

### M87 Search: collections as results, store / platform filters

`docs/parity-gap.md` listed two small Search gaps (Global search row,
"Remaining gaps" 3): collections were not results, and you could not
narrow Search to a store or platform. Both are closed offline. The
collection model is unchanged (M86 builds on the same `GameCollection`).

- **Collections are results.** `buildSearchIndex` takes the Library's
  `collectionSections()` and adds one hit per collection after the store /
  console folders and their games, which is also where the Library puts
  them. The hit is a folder (`isFolder`) with `collectionId` set, and its
  id is the collection's folder focus id. The row says "Collection" and
  "Collection · N games". Ranking is the M80 `_rank` unchanged, so exact /
  prefix / word start / initials / contains / fuzzy apply to collection
  names as they do to games and folders. Ties keep index order, so a
  collection sorts after games with the same match.
- **Cover.** The row shows the box art of the collection's first game that
  has art (`coverApp`), through the same `artImage(cover, width:
  tileCoverDecodeWidth)` call as game rows. That is one bounded decode per
  visible row and no 2×2 mosaic, so Search adds no image burst (M84).
- **A opens, B returns.** A on a collection (or `search-result-activate`)
  records the query (M80), opens the collection's Library folder and
  *sets Search aside*: the `SearchSession` is kept (not disposed) with the
  tab, folder and tile Search was opened from. B in that collection (the
  gamepad / Esc / `library-back` path) puts that tab, folder and tile back
  and shows the same session: query, filter and focused row are as they
  were. Any other way out of the collection (LB / RB or a dock tab, a new
  Search, the folder closing for another reason) drops the held session,
  so a later B in the same folder is an ordinary folder back. Store and
  console folder results still close Search as in M70. Traces:
  `search_collection_open id=<id> games=<n>`, `search_collection_back
  query=<q>`.
- **Filters.** Every game hit carries its store-mode folder title (Steam,
  Epic, GOG, Xbox / Microsoft Store, …, Other / Standalone) and its
  console-mode title (SNES, …). `searchFiltersOf` offers one chip per store
  that has a game (Storefront order), then one per ROM console that has a
  game (ConsoleSystem order). The catch-all "Emulated" and "Native" groups
  are left out because the console chips and store chips already cover
  them. A filter narrows the index to its games *before* ranking. Folders
  and collections never match a filter. Filters combine with the query,
  and an empty query with a filter lists all of that store's games in
  Library order instead of the recent searches. `recentMode` is now "query
  empty, no filter, some history". The filter list is rebuilt on
  `reindex()` (library or collections changed), and a filter whose last
  game left is dropped.
- **Controller.** The D-pad belongs to the keys while the on-screen
  keyboard is up, and there LB / RB keep moving the results (the M70 / M80
  contract, and the M80 smoke relies on it). With the keyboard hidden the
  D-pad moves the results, and **LB / RB cycle the filter** (All → first
  store → … → last console → All, wrapping both ways). **D-pad Up from the
  first row** (result or recent) reaches the chip row. Left / Right move
  along it, A picks a chip (All clears), and Down / B go back to the
  results. Y brings the keyboard back and leaves the chips.
- **Clearing is one press.** Chosen order for B with the keyboard hidden:
  leave the chip row if on it, else **clear the filter** if one is set,
  else close Search. X on the chip row, the header pill (tap) and
  `search-filter-clear` also clear in one press. The header shows the
  active filter as a pill next to the result count, and the query
  placeholder reads "Search <store>".
- **Session only.** HomeScreen keeps the last filter in `_searchFilter`
  (memory only, never in preferences), and a new Search starts on it. A
  restart starts with no filter. Because B clears before it closes, the
  filter outlives Search when you leave by launching or opening something,
  which is the case that matters ("Steam" → launch → Y again is still
  Steam).
- **Peer / status.** `search-state` gains ` filter=<label>` while a filter
  is set and ` chip=<label|All>` while the chip row has the D-pad, both
  after the M80 `recent=<n> mode=<m>` tail and only when used. Without a
  filter the Name is byte-for-byte the M80 one, so the M70 / M80 harness
  is unchanged. New peers (x slots 144-146; 147-149 spare):
  `search-filter-next` / `search-filter-previous` (shown while Search is
  open and the library has filters) and `search-filter-clear` (while a
  filter is set). Traces: `search_filter_set kind=<store|platform>
  label=<l> results=<n>` and `search_filter_clear`, once per change.
- **Typing.** Physical typing, the runner hook and the on-screen keyboard
  are unchanged and work with a filter on.

CI adds `tool/windows_search_filters_smoke.ps1` (Start Menu + Epic
fixtures, a "Racing" collection made through the M73 peers): the
collection is a result, A opens it and Esc returns to the same Search
Name. `search-filter-next` narrows to Epic with an empty query, and
`search-filter-clear` clears it. The chip row works on {UP} / {RIGHT} /
{ENTER} with no launch. One Esc clears and the next closes. 0 hung
probes.

Checklist: `docs/proof/m87-ally-checklist.md`.

### Home dock reveal UIA peer (`dock-reveal-hit`)

On the Ally X the bottom dock reveal strip (`dock-reveal-hit`, Semantics
`Show tabs` + `onTap`) never showed up as a UIA element, so device smokes
switched tabs (PageDown / LB / RB) to bring the dock back and could not
reveal it in place.

**Root cause.** Same as M59: stock Flutter Windows compiles out pure UIA
and serves MSAA only, so `Key` / `Semantics.identifier` never become a UIA
AutomationId. No Dart-side change could produce AutomationId
`dock-reveal-hit`, which is why every other harness handle is a native
`SettingsUiaPeer`; the strip simply never got one. The strip's Semantics
also had a defect the other hint buttons do not: its `GestureDetector`
child added a second, nameless tap node covering the whole 52-pixel strip
under the `Show tabs` button (the `menu-open-hit` / `details-open-hit`
buttons wrap visible Text, so their child carries a Name). A nameless
clickable over the same rect is a likely reason a Name search for
`Show tabs` also missed; that part is not device-proven.

**Fix.**
- Runner: a new `SettingsUiaPeer` Button, AutomationId `dock-reveal-hit`,
  Name `Show tabs`, ClassName `HomeDeckDockRevealUiaPeer`, **x slot 200
  (201-204 spare)**. MethodChannel `setDockRevealPeer {visible, seq}`
  (stale `seq` ignored); Invoke posts `dockRevealPeer` to Dart on the UI
  thread. The peer HWND is `WS_EX_NOACTIVATE`, so Invoke never moves
  keyboard focus.
- Dart: HomeScreen shows the peer exactly while the dock is hidden, no
  overlay is open and no launch failure is up (`_syncDockRevealPeer`, also
  called right after the idle hide and the reveal so the peer does not
  wait for a frame). `dockRevealPeer` runs the strip's own path,
  `_revealDock(forceInsideFolder: true)`: Home / Library root reveal and
  re-arm the 2.5 s idle hide; inside a folder it force-shows the dock.
  Focus, tab and folder are unchanged. Ignored while the dock is visible
  or an overlay is open. Traces: `dock_reveal_peer visible=<bool>` and
  `dock_reveal_invoke focus=<id>`.
- The Flutter strip Semantics is now one leaf button
  (`excludeSemantics: true`); pointer taps and widget tests are unchanged.
  Both the native peer and the Flutter button are named `Show tabs` and
  do the same thing, so a Name-based Invoke of either is safe; harness
  code should use the AutomationId.

CI: `tool/windows_home_edit_smoke.ps1` step 7 (after the relaunch, before
the one intended launch) waits for `dock-reveal-hit` once the dock
idle-hides, checks its Name, Invokes it, requires the peer to disappear
within 2 s (dock shown) with `home-edit-state` focus unchanged, requires
the peer back after the next idle hide, and 0 launches / 0
`launch_dispatch` across the step.

Ally gate (pending device pass): on Home with the dock idle-hidden,
Inspect shows Button `dock-reveal-hit` / `Show tabs`; Invoke brings the
dock back on the same tab with the focus ring where it was, and the
element is gone until the dock hides again. Repeat on Library root and
inside a folder (dock stays until dismissed). Nothing launches.

### M89 Settings "Start on" (Home / Library)

**Why this gap.** `docs/parity-gap.md` lists no offline gap left; the
remaining ranked items are owner-deferred physical controller checks and the
unconfirmed AMD crash, and Friends / online notifications / art scraping are
out of scope. Re-reading our own iiSU study (`docs/research/iisu-findings.md`,
Settings → General) turned up one console-home setting HomeDeck never had:
**Default launch page**. On a handheld that boots into the launcher, a
Library-first user had to press LB / RB (or Invoke `library-open`) after
every start. It is offline, controller / keyboard reachable and visible on
the device, so it ranked above polish and above re-opening the #100 private
bytes follow-up (no product defect proven there).

- **Setting.** `HomeDeckState.startPage`, `home` (default) or `library`
  (`lib/core/start_page.dart`; unknown / missing values load as Home). Only a
  non-default value is written (`"startPage": "library"`), so every existing
  `library.json` is byte-for-byte unchanged until the user picks Library.
- **Row.** Settings → **Start on**, right after "Start HomeDeck at sign-in"
  (the other "what happens at start" row). A / Enter / tap switch to the
  other page; the value shows on the right ("Home" / "Library", never
  ellipsized at 960×600/150%). Settings still ignores Enter / A until a row
  is focused (the row sits well below the first D-pad stop, so the M80 /
  #76 Settings focus smoke order is unchanged).
- **When it applies.** Only to the first HomeScreen of a process, read once
  in `initState` (`HomeScreen.startPage`, passed by `HomeDeckApp`): a normal
  launch or the sign-in Run key (`--autostart` still forces fullscreen; the
  page follows the setting). Changing the row never switches tabs or focus.
  Resume does not recreate HomeScreen, so sleep / wake keeps the current tab.
  After first-run setup (first launch or "Run setup again"), HomeScreen
  opens on Home, where setup's pins are, whatever the saved page.
- **Library start.** `_tab = HomeTab.allApps` before the first frame; the
  first post-frame callback runs `_focusFirstForTab()`, so the ring lands on
  the first Library root folder exactly as after LB / RB onto the tab. An
  empty library shows the Rescan view (no focus); the M60 empty-rescan gates
  and harness are untouched and still start on Home (the default). Nothing
  ever launches: the start path never touches the launch mirror.
- **UIA (x slots 205-206; 207-209 spare).** Native `SettingsUiaPeer`s, since
  Flutter Semantics never reaches AutomationId on stock Windows (M59):
  `settings-start-page` Button (Name `Start on: Home|Library`, shown while
  Settings is open, Invoke = A on the row; ignored if Settings closed) and
  `start-page-state` Text (`start=<home|library> tab=<home|games|
  achievements|friends|library>`, shown on Home / Library, hidden in setup).
  MethodChannel `setStartPagePeers {rowVisible, rowName, status, seq}`
  (stale `seq` ignored) and `startPagePeer` back to Dart. Traces:
  `start_page page=<p> tab=<t>` at start, `start_page_set page=<p>` on a
  change.

Tests: `test/core/start_page_test.dart` (normalize / cycle / JSON),
`test/ui/start_page_test.dart` (default Home, Library start focuses the
first folder with 0 launches, empty Library start, row + peer + keyboard
route, persistence across a restart, 960×600/150% fit) and a first-run case
(Library start, then Run setup again lands on Home).

CI: `tool/windows_start_page_smoke.ps1` — fresh profile is Home, Invoke
`settings-start-page` → Library (saved, tab unchanged), Esc read back,
PageDown to Home, restart opens the Library root on the first folder,
switch back, restart opens Home; 0 fixture launches, 0 `launch_dispatch`,
0 hung probes.

Checklist: `docs/proof/m89-ally-checklist.md`.

### M90 Settings "Home music" (Shuffle or one looped track)

**Why this gap.** `docs/parity-gap.md` still lists no offline gap; its
ranked items are the owner-deferred physical controller pass and the
unconfirmed AMD crash, and Friends / online notifications / art scraping
are out of scope. Our iiSU study's own prioritized list
(`docs/research/iisu-findings.md`, §2 item 11) asks to "expose a music
picker and volume in Settings", and iiSU's Settings → Audio has a **home
music** choice ("iiSU Home Menu Theme"). HomeDeck had the toggle and the
volume but no way to choose what plays: every start was a random track.
It is offline, controller / keyboard reachable and audible on the device,
and it ranked above the study's "optional later" motion page and above
custom music (which needs a file picker and file-backed playback).

- **Setting.** `AudioPrefs.homeTrack`: `kHomeMusicShuffle` (-1, default)
  or a playlist index 0-9 (`lib/core/home_music.dart`; missing / bad /
  out-of-range values load as Shuffle). Only a chosen track is written
  (`"audio": {..., "homeTrack": 3}`), so existing `library.json` files are
  unchanged until the user picks a track.
- **Row.** Settings → **Home music**, right after "Menu music". A / Enter /
  tap cycles Shuffle → track 1 … track 10 → Shuffle; the value (Shuffle or
  the track title) shows on the right and ellipsizes only if it really
  overflows (the longest title fits 960×600/150%). Settings still ignores
  Enter / A until a row is focused; the row is far below the first D-pad
  stop, so the Settings focus smoke order is unchanged. Picking never
  changes tab or focus and never launches.
- **Playback** (`MenuMusicController.setHomeTrack`). A track plays at once
  (short fade out, fade in) and loops when it ends; Shuffle keeps the
  current track and walks on from it in order (pre-M90 behaviour). While
  music is off, paused (Now playing) or ducked (a game is running) the pick
  is saved and the next enable / resume / unduck plays the picked track
  rather than resuming the old one. The next start plays the saved track
  instead of a random one. Skip on Now playing still moves to the next
  track; with a pick set, that track then loops until the next start.
- **UIA (x slots 210-211; 212-214 spare).** Native `SettingsUiaPeer`s
  (Flutter Semantics never reaches AutomationId, M59):
  `settings-home-music` Button (Name `Home music: <Shuffle|title>`, shown
  while Settings is open, Invoke = A on the row; ignored while closed) and
  `home-music-state` Text (`pick=<shuffle|menu-NN> now=<menu-NN>`, shown on
  Home / Library). MethodChannel `setHomeMusicPeers {rowVisible, rowName,
  status, seq}` (stale `seq` ignored) and `homeMusicPeer` back to Dart.
  Trace: `home_music_set pick=<n>`.

Tests: `test/core/home_music_test.dart` (cycle / normalize / labels, JSON,
start on the pick, loop, switch while playing / paused / ducked / off,
Shuffle walks on, Skip) and `test/ui/home_music_test.dart` (default
Shuffle, row plays + loops + saves without leaving Settings, wrap to
Shuffle, restart plays the pick, music off, Enter ignored until a row is
focused, peer only while Settings is open, peer callback disposal,
960×600/150% fit, one-tap Home launch after closing Settings).

CI: `tool/windows_home_music_smoke.ps1` — fresh profile is Shuffle, Invoke
`settings-home-music` twice → track 2 (saved, Settings open), Esc read
back, restart plays track 2, 9 more Invokes wrap to Shuffle (key removed),
restart is Shuffle; 0 fixture launches, 0 `launch_dispatch`, 0 hung probes.

Checklist: `docs/proof/m90-ally-checklist.md`.

### M91 Settings "Swap A/B and X/Y" (controller face buttons)

**Why this gap.** `docs/parity-gap.md` ranked three remaining offline iiSU
settings after M90: "Add Custom Music", a Motion page, and Input "Swap A/B
and X/Y". This one changes every controller press on every screen, not one
sound or one animation, so it is the most visible core UX of the three. It
matters on Windows handhelds: the ROG Ally X, Legion Go and MSI Claw use
the Xbox layout (A is the bottom button and selects), while players coming
from a Switch or Retroid expect the right button to select. iiSU exposes
the same switch (Settings → Input, off by default). It works offline and
needs no file picker or audio pipeline. Custom music and the Motion page
stay ranked below it.

- **Setting.** `HomeDeckState.swapFaceButtons` (default off). Only an
  enabled swap is written (`"swapFaceButtons": true`); missing or non-bool
  values load as off.
- **Remap point.** `FaceButtonGamepad` (`lib/core/face_buttons.dart`) wraps
  the real XInput source once, in `HomeDeckApp`, below `SharedGamepad`. So
  Home, every overlay and first-run setup ("Run setup again") get the same
  swapped buttons, and no screen has to know about the setting. Swap on:
  A ↔ B and X ↔ Y. Shoulders, triggers, D-pad, Start and View do not change.
  The setting is read on every press, so the press right after the toggle
  already uses the new layout.
- **Not remapped.** Keyboard keys (Enter, Esc, bare Y / X, Backspace) and
  the runner key hook keep their meaning, and so do the UIA peers. The
  swap applies only to the controller. Flutter's `gameButton*` logical keys
  in the Shortcuts maps are not generated by the Windows embedder (XInput
  is polled by `WindowsXInputGamepad`), so they are left as they were.
- **Hints.** `FaceButtonScope` (provided by `HomeDeckApp`) names the
  physical button for each job: the corner hints `(A) Select` / `(B) Back`
  become `(B) Select` / `(A) Back`, the dock's Search badge `Y` becomes `X`,
  the Library grouping badge `X` becomes `Y`, and the move-mode line, the
  "Start on" / "Home music" row hints and first-run setup's hint line and
  ROM browser follow. Widgets built without the scope (tests, previews)
  show the standard layout. The only edit in `lib/ui/menu_chrome.dart` is
  to `CornerHints` and the dock's Search badge; the top bar (PR #122) is
  untouched.
- **Row.** Settings → new **Controller** heading → **Swap A/B and X/Y**
  switch, placed after the Volume slider so every earlier row keeps its
  D-pad position (the Settings focus smoke walks from the top). A / Enter /
  tap toggles it. The hint says which button selects, goes back and opens
  Search. Toggling never changes tab or focus, never closes Settings and
  never launches. With the swap on, physical B toggles the row back off, so
  the user cannot lock themselves out. Physical A (now Back) closes
  Settings.
- **UIA (x slots 212-213, the M90 spares; 214 spare).** Native
  `SettingsUiaPeer`s: `settings-swap-buttons` Button (Name `Swap A/B and
  X/Y: <On|Off>`, shown while Settings is open; Invoke toggles; ignored
  while closed) and `face-buttons-state` Text (`swap=<on|off>
  select=<A|B> back=<B|A> search=<Y|X> group=<X|Y>`, shown on Home /
  Library). MethodChannel `setSwapButtonsPeers {rowVisible, rowName,
  status, seq}` (a stale `seq` is ignored) and `swapButtonsPeer` back to
  Dart. Trace: `face_buttons_set swap=<on|off>`.

Tests: `test/core/face_buttons_test.dart` covers the mapping (only A/B/X/Y
change), the wrapper reading the live value and passing stop / resync
through, the labels and peer names, and JSON defaults and round-trip.
`test/ui/face_buttons_test.dart` covers:
- default A launches once and B does not
- the Settings row turning the swap on: hints, peers, Settings stays open,
  physical A closes it, physical A on Home never launches, physical B
  launches once, then off again
- physical X opening Search and physical Y switching By console / By app
- keyboard Enter / Esc unchanged
- the swap saved across a restart
- the D-pad-only route: A turns it on, B turns it off, A closes
- the peer acting only while Settings is open, and peer disposal
- 960×600/150% fit and the first-run hint line

CI: `tool/windows_swap_buttons_smoke.ps1`. A fresh profile reads swap=off
with no key. Invoking `settings-swap-buttons` gives On, swap=on, the key is
saved and Settings stays open. Keyboard Esc still closes Settings. A
restart keeps swap=on. Invoking again gives Off and removes the key, and a
restart reads swap=off. Each process has 0 fixture launches, 0
`launch_dispatch` and 0 hung probes. CI has no XInput pad, so the remap
itself is covered only by the widget tests and the device checklist.

Checklist: `docs/proof/m91-ally-checklist.md`.

### M93 Settings "Right stick pages" (right stick turns pages)

**Why this gap.** After M91 `docs/parity-gap.md` listed two small offline
iiSU settings: "Add Custom Music" (M92, in flight in #124) and a Motion
page. A re-read of the iiSU study (`docs/research/iisu-findings.md`,
Settings → Input: "right stick is Scroll") found a third that the audit had
not listed, and it is core navigation rather than polish: HomeDeck read the
right stick's axes but ignored them, and a controller user had no way to
jump a page. Library folders page through every game (M64), but only the
on-screen chevrons (touch) and the UIA page peers turned a page; the D-pad
walks one row at a time. On a real library (a 300-game Steam folder is 34
pages of 9) reaching the end took about 100 D-pad presses. The right stick
fixes that with no network, no file picker and no new screen, and it is
independent of M92 (no audio code, no music rows). The Motion page stays
ranked below it: HomeDeck's fixed motion values block nothing.

- **Input.** `WindowsXInputGamepad` reads `sThumbRX` / `sThumbRY` through
  `rightStickDirection` (dead zone 24000 of 32767, larger than the left
  stick's 20000 so a resting or drifting stick never pages; the stronger
  axis wins so a diagonal pages once) and `RightStickRepeater` (one press
  per push, then 450 ms, then every 260 ms while held — slower than the
  D-pad because each repeat is a whole page). They arrive as new
  `GamepadButton.rsUp / rsDown / rsLeft / rsRight`. After a resume a stick
  still held is not a new push (`hold`), like the buttons' baseline.
- **Setting.** `HomeDeckState.rightStickPaging`, on by default (iiSU's
  right stick scrolls by default, and the stick did nothing before). Only a
  disabled stick is written (`"rightStickPaging": false`); a missing or
  non-bool value loads as on. `RightStickGamepad` drops the four stick
  buttons while it is off, in `HomeDeckApp` next to M91's
  `FaceButtonGamepad`, read on every press.
- **Where it pages.** `HomeScreen._rightStickPage`: Library root / folder →
  `_pageLibraryGrid` (the chevrons' path: `GridPager.pageJump`, same row /
  column, clamped on a short last page); Standard Home →
  `_pageHomeStandard` (same row / column, Now playing is row 0 / column 0);
  Carousel → `_carouselPage` (5 tiles, like LB / RB). Down / Right = +1,
  Up / Left = −1. At either end nothing happens: unlike LB / RB on
  Carousel the stick never hands over to the dock, and unlike D-pad Down
  on a folder's last row it never reveals the dock. Ignored in every
  overlay, in Home edit / move / collection reorder, on XMB (its columns
  are not pages), with focus on the Home chrome or Jump back in, and in
  first-run setup. It never launches and never changes tabs. Lists
  (Search results, Recents, Notifications, Trophies, Settings) are not
  paged by the stick in this milestone.
- **Row.** Settings → Controller → **Right stick pages**, after "Swap A/B
  and X/Y" so every earlier row keeps its D-pad position. A / Enter / tap
  toggles it; tab, focus and Settings stay; nothing launches.
- **UIA (x slots 220-221; 222 spare; 212-214 are M91's and 215-219
  M92's).** `settings-right-stick` Button (Name `Right stick pages:
  <On|Off>`, shown while Settings is open; Invoke toggles; ignored while
  closed) and `right-stick-state` Text (`paging=<on|off> last=<none|
  library-root page=P/N|library-folder page=P/N|home page=P/N|carousel
  tile=I/N>`). MethodChannel `setRightStickPeers {rowVisible, rowName,
  status, seq}` and `rightStickPeer` back to Dart. Traces:
  `right_stick_set paging=<on|off>`, `right_stick_page delta=<±1> <last>
  focus=<id>`.

Tests: `test/core/right_stick_test.dart` covers the dead zone and dominant
axis, the page delta, the repeater (push, first repeat, repeat, direction
change, centring, resume hold), the wrapper (drops only the stick while
off, live value), JSON and the peer names. `test/ui/right_stick_test.dart`
covers a 30-game folder (row / column kept, clamped last page, ends do
nothing, A afterwards launches the focused game once), the Library root
reaching Add, Standard Home pages, Carousel (no tab switch at the ends),
Search and Settings ignoring the stick, the Settings row off / on with
persistence, and the 960×600 fit. CI adds `tool/windows_right_stick_smoke.ps1`
(row, state peer, Esc, restart; 0 launches). The physical stick is
record-only in `docs/proof/m93-ally-checklist.md`.

### M92 Settings "Custom music" (a user audio file as home music)

**Why this gap.** After M91 (Input "Swap A/B and X/Y", #123, merged) the
remaining offline iiSU Settings items in `docs/parity-gap.md` are "Add
Custom Music" and a Motion page. Custom music ranked first ("how often a
handheld user would notice"): it is audible on every Home visit, iiSU's
Settings → Audio has it next to the home music choice, and HomeDeck could
only loop one of its own ten tracks. The Motion page is fixed-value polish.
Custom music is offline, controller-only, and independent of M91 (Audio,
not Input; no gamepad mapping touched; UIA x 215-218, not 212-214).

- **Setting.** `AudioPrefs.customMusic` (full path; written only when set)
  and `homeTrack = kHomeMusicCustom` (-2), which is valid only while a file
  is set (`normalizeHomePick`; a hand-edited -2 with no file loads as
  Shuffle). Removing the file turns a custom pick into Shuffle and writes
  neither key.
- **Rows.** Settings → **Custom music**, right after "Home music": value
  `None` or the file name without its extension; A / Enter / tap opens the
  browser. The Home music row now cycles Shuffle → track 1 … 10 → `<file>
  (custom)` (only while a file is set) → Shuffle, so the user can switch
  between their song and the playlist without re-picking.
- **Browser** (`lib/core/custom_music.dart` `MusicPickerSession`,
  `lib/ui/custom_music_picker.dart`). A centered panel over Settings with a
  scrim that takes taps. Starting places: `HOMEDECK_MUSIC_ROOTS` entries
  (`;`-separated, for harnesses), the user's Music, Downloads and home
  folders, then the drives (`GetLogicalDrives`, never probed). A folder
  lists its visible subfolders, then its audio files (`.mp3 .m4a .aac .wav
  .wma .flac .ogg`), both sorted, at most 400, off the UI isolate; it opens
  on its first audio file. D-pad moves, A opens a folder or picks a file,
  B goes up one folder (a starting place or drive root returns to the
  starting places, selecting where you came from) and from the starting
  places closes the browser. While a file is set the first row is "Stop
  using custom music". Picking or removing closes the browser; Settings
  stays open with focus on the Custom music row. The browser never takes
  Flutter focus: the Settings row keeps it, and its own Enter (the ListTile
  consumes Enter before HomeScreen's shortcuts) is routed to A in the
  browser. The selected row stays revealed on moves, new listings, resize
  and text scale. Nothing in the browser can launch.
- **Playback** (`MenuMusicController.setCustomMusic` / `clearCustomMusic`,
  `MenuMusicPlayer.playFile` → audioplayers `DeviceFileSource`). Same rules
  as a picked track (M90): plays now after a short fade and loops; while
  off / paused / ducked it plays on the next enable / resume / unduck; the
  next start plays it. A missing file (checked before opening) or one the
  player cannot open falls back to the playlist at once, marks
  `customFailed` and walks the playlist instead of retrying every loop; the
  pick and path stay saved so a reinserted SD card works on the next start
  or pick. Shuffle chosen while the file plays lets it finish, then the
  playlist resumes. Skip moves to the playlist. Trace: `custom_music_open`,
  `custom_music_set`, `custom_music_cleared`, `music_custom_play`,
  `music_custom_failed`.
- **UIA (x slots 215-218; 219 spare; 212-214 are M91's).** Native
  `SettingsUiaPeer`s: `settings-custom-music` Button (Name `Custom music:
  <None|file>`, shown while Settings is open and the browser closed; Invoke
  opens the browser), `custom-music-state` Text (`file=<none|name>
  failed=<bool> picker=closed` or `... picker=<roots|folder> path=<folder>
  focus=<name|remove|none> items=<n> busy=<bool>`), `custom-music-select`
  Button (Invoke = A in the browser) and `custom-music-back` Button (Invoke
  = B in the browser), both shown only while the browser is open.
  MethodChannel `setCustomMusicPeers {rowVisible, rowName, status,
  pickerOpen, seq}` (stale `seq` ignored) and `customMusicPeer
  <open|select|back>` back to Dart. `home-music-state` gains `pick=custom`
  / `now=custom`.

Tests: `test/core/custom_music_test.dart` (cycle with / without a file,
labels, JSON round-trip and clearing, listing order / filtering, browser
navigation, remove row, empty folder, late listing after dispose, playback:
plays + loops + saves, missing / unplayable fallback, replace, remove,
Shuffle while playing, paused / ducked / off, restart, gone at start, Skip)
and `test/ui/custom_music_test.dart` (row + peer gating, D-pad + Enter pick
keeps Settings open on the row with 0 launches, B up then close, tap select
/ tap pick, remove row, Home music cycles through the file, peers only
while Settings is open, restart plays the file, the scrim blocks taps and a
one-tap Home launch still works after B B, 40-file list at 960×600/150%
keeps the selection on screen, callback disposal).

CI: `tool/windows_custom_music_smoke.ps1` — fixture `Songs` folder via
`HOMEDECK_MUSIC_ROOTS`; Invoke `settings-custom-music`, `custom-music-select`
into the folder, `{DOWN}` / `{UP}`, select the WAV → saved (`customMusic`,
`homeTrack` -2), rows renamed, Settings open; Esc; restart keeps it;
`custom-music-back` closes the browser; the remove row clears it; restart
is `file=none` / Shuffle. Playback (`now=custom`) is record-only (runners
may lack an audio device); 0 fixture launches, 0 `launch_dispatch`, 0 hung
probes.

Checklist: `docs/proof/m92-ally-checklist.md`.

**Ally follow-up (#124 @ 7d19e7f, C2).** After a pick the Custom music
row's value grew from `None` to the file name, its description wrapped and
the row grew past the Settings viewport (960×600 @144: 4 px of the
description visible; 1280×800 @96: 2 px), still clipped 2.7 s later. With
the browser driven by UIA peers the row was never focused, so nothing
scrolled it at all. Settings now re-reveals the focused row whenever its
height changes, and on every browser close or file change (HomeScreen's
`revealRequest`) brings the focused row, or with none focused the Custom
music row, fully into view, description included. Widget tests at both
client sizes (D-pad + Enter and peer routes) fail on 7d19e7f and pass.

### M94 Settings "ROM folders" (several linked ROM folders)

iiSU's Settings → Library lists linked game library folders and has "Add
game library folder" (see `docs/research/iisu-findings.md`). HomeDeck
scanned exactly one ROM folder, chosen with the Windows folder dialog
(not usable with a controller). A handheld often keeps ROMs in more than
one place, typically the internal drive and the microSD card (the Ally X
has a card slot). Before M94 the games in a second folder could not reach
the Library at all, short of moving files. This was the highest-value
offline gap left that is independent of M92 (no audio code, no music
rows). The Motion page stays below it: fixed motion values block nothing.

- **Model.** `HomeDeckState.romRoot` stays the first (primary) folder, so
  first-run setup, `tool/windows_first_run_smoke.ps1` and older builds keep
  reading it. New `extraRomFolders` holds the rest, written only when a
  second folder is linked. `romFolders` = primary then extras, compared
  case-insensitively with `\` / `/` unified (`romFolderKey`). Up to
  `kMaxRomFolders` (8). Setup's `setRomRoot` moves an already-linked extra
  to the front instead of duplicating it.
- **Scan.** `RomFolderScanner.defaultRomRoots(configured, extra)` walks
  every linked folder in one ROM scan (Settings scan, keyboard R, Rescan
  all, the setup scan). Import already dedupes by ROM path, so a parent and
  child both linked never import a game twice. `HOMEDECK_ROM_ROOT` still
  overrides all of them, and `HOMEDECK_STORES_FIXTURE_ONLY` still scans
  none.
- **Add.** Settings → **ROM folders** → **Add ROM folder** (the old
  `settings-pick-rom-root` key) opens a controller folder browser over
  Settings (`RomFolderSession`, `lib/ui/rom_folder_browser.dart`). It
  lists the same starting places as the setup ROM browser
  (`HOMEDECK_ROM_BROWSE_ROOTS`, drives, home, Documents, Downloads). Inside
  a folder, "Add this folder" and "Up" come first, and focus lands on the
  first subfolder (or on "Add this folder" in a leaf). D-pad moves, A
  opens or adds, B / Esc goes up one level and closes at the starting
  places. Settings never closes from inside the browser. The Add button
  keeps focus under the browser, so keyboard Enter is A there (the same
  pattern as M92's custom music browser). Listing runs off the UI isolate
  (`compute`). A folder already linked (`duplicate`) or inside a linked
  folder (`inside`) is refused with the reason, and the browser stays open.
  A new folder is saved, the browser closes, and a ROM scan starts at once.
  Focus returns to Add, fully inside the Settings viewport.
- **Remove.** Each linked folder is a row (path + **Remove**). The first
  press arms it: "Press again: remove + N games", where N counts the
  Library games whose ROM lies in that folder and in no other linked
  folder. Focus leaving the button disarms it. The second press unlinks
  the folder and removes those games from the Library, Home, Recents and
  collections in one commit, with one "N games removed" notification. ROM
  files are never touched. Removing during a ROM scan is refused (message)
  so a scan cannot re-add games from an unlinked folder. Focus moves to
  Add (the Remove button is gone), fully in view.
- **D-pad order.** With no linked folder, the section keeps exactly its two
  buttons (Add, Scan), so every Settings row below keeps its D-pad position
  for the existing smokes. Folder rows (one Remove each) appear only once a
  folder is linked. Add stays enabled during a scan so it keeps focus.
- **Viewport.** `_KeepFocusedRowVisible` now also reveals the focused row
  after a ROM folder add / remove / browser close (`romRevealRequest`), with
  an 8 px margin: a Material button's focus box sits inside its 48 px tap
  target, and a bare `ensureVisible` left 4 px of the Add button outside the
  viewport at 960×600 (widget test). The browser keeps its selected row
  fully inside its own list.
- **Folder rows in view (Ally #126 a78b83d RF4).** The device smoke found
  the focused folder row clipped. Focus traversal revealed only the Remove
  button's focus box. Arming widened the button ("Press again: remove + 1
  game"), wrapped the path to two lines and grew the row below the viewport
  (1280×800 @96: about 6 px of the button and 12 px of the path hidden). At
  960×600 @144 the focused folder's path was clipped before arming too. Each
  folder row now puts its Remove button on its own line, right-aligned under
  the path, so the armed label never squeezes the path and arming does not
  change the row height. While its Remove has focus, the row reveals its
  whole box (path and button, 8 px margin) after every layout: focus,
  arming / disarming, wrapping, text scale and resize. A just-added row
  reveals itself first, then the focused Add button (one frame later).
  Widget tests at 1280×800 @1 and 960×600 @1.5 failed before the fix (path
  and button below the viewport after D-pad Down).
- **UIA (x slots 223-229; 230-239 spare; 212-214 M91, 215-218 M92,
  220-222 M93).** `rom-folders-state` Text (shown while Settings is open:
  `folders=N armed=<i|none> scan=<idle|busy> last=<none|added|duplicate|
  inside|full|busy|removed games=N> <browse=closed|browse=<roots|folder>
  path=P focus=<use|up|folder|none> items=N busy=<bool>> paths=P1|P2`),
  `settings-rom-add` Button (Settings open, browser closed; Invoke opens
  the browser), `settings-rom-remove` Button (Name `Remove ROM folder: P`,
  or armed `Confirm remove ROM folder: P (N games)`; targets the armed
  folder, else the last one; Invoke = one press), and `rom-browse-down` /
  `rom-browse-open` / `rom-browse-up` / `rom-browse-use` Buttons (browser
  open: next row, A, B, add the listed folder). MethodChannel
  `setRomFolderPeers {addVisible, removeName, status, browseOpen, seq}` and
  `romFolderPeer <action>` back to Dart. Traces: `rom_folder_browse_open`,
  `rom_folder_add result=<…>`, `rom_folder_removed games=N`.

Tests: `test/core/rom_folders_test.dart` covers path keys, nesting, the add
check, the remove label, `defaultRomRoots` with extras, the browser session
(roots, open, leaf, Up row, B back to the folder left, clamps, a late listing
dropped), JSON (round trip, legacy `romRoot` only, junk) and the controller
(add / duplicate / inside, the scan receiving every folder, setup moving an
extra to the front, remove taking only its games with pins / collections /
one notification, a game kept when another linked folder covers it).
`test/ui/rom_folders_test.dart` covers the controller-only add at 960×600
(browse, add, scan, focus on Add fully in view), a second microSD folder
with a nested pick refused, Esc / B walking up and closing only the browser,
the two-press Remove with disarm on focus move (focus on Add fully in view),
the UIA peer actions, persistence across a restart, and the browser at
960×600 with 150% text keeping the selected row inside its list over 30
folders. CI adds `tool/windows_rom_folders_smoke.ps1`. Device checklist:
`docs/proof/m94-ally-checklist.md`; physical controller gates are
record-only.

### M95 Settings "Motion" (page transition, animate heroes, art settle)

**Why this gap.** After M93 the only offline iiSU gap left in
`docs/parity-gap.md` (Remaining gaps, item 4) was the Motion page: iiSU's
Settings → Appearance → Motion has a page transition (Pop), "animate
heroes" and an asset settle delay (350 ms), and HomeDeck used fixed values
(pages cut instantly, hero art always crossfaded, 120 ms / 350 ms settle).
A re-read of the study (`docs/research/iisu-findings.md` §1 Settings,
§2 item 13, "Sound and motion") found nothing larger left offline: Friends,
online notifications and the scraper need the network, "Find a setting"
would index every Settings row, and the remaining Appearance toggles (button hints, system status)
are smaller. Motion is visible on every page turn, works offline, and is
independent of M94 (no ROM code; the new rows sit after Controller, above
the ROM section, developed in parallel with #126). Selection-gradient and grid "domino" animations are not
built: HomeDeck has no domino entrance, and adding one is new motion, not
a setting.

- **Defaults keep the pre-M95 behaviour.** Page transition Off, Animate
  heroes On, Art settle Standard (120 ms Home backdrop, 350 ms folder
  portrait). Nothing moves differently until the user picks a value, so
  every existing smoke, geometry gate and the M84 crash hardening are
  unchanged by default. Only non-default values are written
  (`pageTransition`, `animateHeroes`, `artSettle`); unknown values load as
  the defaults.
- **Page transition (Off / Slide / Pop).** `PageMotion` wraps the Standard
  Home grid, the Library root folder grid and the folder interior grid.
  When the page index changes in the same context (same grouping / folder)
  it plays 220 ms: Slide moves the new page in 8 % of its width from the
  side paged toward, Pop scales it from 92 %; both fade in from 40 %.
  Opening a folder, switching grouping or layout never animates.
  **Paint-only:** `RenderPageMotion` applies the offset / scale / opacity
  in `paint` only, not in `applyPaintTransform`, so layout, hit testing,
  semantics / UIA rectangles and `localToGlobal` always see the settled
  page. `RevealWhenSelected`, viewport containment and every geometry gate
  measure the final layout even mid-transition, and there is never an
  outgoing copy of the page (no duplicate focus nodes, tiles or peers). A
  settled page has no layer at all (compositing only while moving).
  Carousel and XMB have no pages and are untouched.
- **Animate heroes (On / Off).** Off sets the Home / Library backdrop
  (280 ms) and the folder portrait (420 ms) `AnimatedSwitcher`s to zero:
  art switches at once. With M84's newest-outgoing layout that also means
  no second full-screen art layer during the swap.
- **Art settle (Standard / Calm / Slow).** Feeds M84's `SettledArt` delay
  for the backdrop (120 / 400 / 900 ms) and `FolderHero` for the portrait
  (350 / 600 / 1000 ms). Longer values swap art less during a fast sweep,
  which is also a user-side lever on the M84 AMD crash path (fewer
  decodes). Tests that zero `FolderHero.settle` keep zero.
- **Rows.** Settings → **Motion** heading after Controller: "Page
  transition" and "Art settle" cycle on A / Enter / tap (like "Start on"),
  "Animate heroes" is a switch. Each description is the same for every
  value and each value sits in a slot as wide as its widest label
  (measured with the trailing text style and scale), so a value change
  never changes the row's height: the focused row stays fully inside the
  Settings viewport on every frame, not only after the next reveal (an
  earlier draft with value-specific descriptions grew a row by one line at
  960×600 / 150 % and failed the per-frame containment test for one
  frame). Focus, tab and Settings stay; nothing launches.
- **Peers (native, x 230-233; 234 spare; 223-229 are M94's).**
  `settings-page-transition`, `settings-animate-heroes`,
  `settings-art-settle` Buttons while Settings is open (Invoke = A on the
  row; Names `Page transition: Pop`, `Animate heroes: Off`, `Art settle:
  Calm`) and `motion-state` Text always (`transition=<off|slide|pop>
  heroes=<on|off> settle=<standard|calm|slow> played=N last=<none|home
  page=P/N style=S|library-root …|library-folder …>`; `played` counts the
  transitions this process started).

Tests: `test/core/motion_test.dart`, `test/ui/page_motion_test.dart`
(paint-only: rectangles, semantics and hit tests unchanged mid-transition),
`test/ui/motion_settings_test.dart` (rows, peers, saving, Home / folder
turns, per-frame containment of the focused tile at 960×600 / 150 %, every
value of every row fully inside the Settings viewport after every frame by
keys and by peers at 1280×800 @ 1 and 960×600 @ 1.5, art settle timing).
CI adds `tool/windows_motion_smoke.ps1`.

Checklist: `docs/proof/m95-ally-checklist.md`.

**Ally @ 1c4e559 MO5 (fixed).** On the home-standard fixture (24 pins,
Recents, so "Jump back in" shows on page 1) D-pad page turns moved focus to
page 2 and back, but `motion-state` stayed `played=0`: Home page 1 wrapped
the grid in a Column under the strip and page 2 used the bare grid, so the
grid (and its `PageMotion` state) was rebuilt on every turn and never saw a
page change. The CI widget tests had no Recents, so they passed. The grid
now always sits in the same Column under a stable key.
`test/ui/motion_home_pages_test.dart` turns Home pages by raw arrows, the
right stick and the page peeks at 1280×800 @1 and 960×600 @1.5, with and
without the strip, and asserts the `motion-state` text; it failed before
the fix. Carousel and XMB have no pages (their own scroll / column motion
is unchanged), and a test checks they never report a page transition.

### M96 Settings "Display" (button hints, system status)

**Why this gap.** `docs/parity-gap.md` (after M95, #127) listed the small
offline iiSU Settings left after Motion; the two display toggles were the
ones a handheld user sees on every screen. iiSU's Settings → Appearance has
"Button Hints" and "Show System Status" (both on in the study,
`docs/research/iisu-findings.md` §1); HomeDeck always drew the corner hint
pills and the top-bar clock / date / battery. "Find a setting" (an index
over a one-page panel) and UI haptics (felt, only checkable in the owner's
deferred physical pass) stay listed. Developed in parallel with M95 (#127)
and rebased onto it: the new rows sit after Motion.

- **Defaults keep the pre-M96 look.** Both on (iiSU's default too). Only a
  hidden one is written (`showButtonHints: false`, `showSystemStatus:
  false`); a missing or non-bool value loads as shown, so every existing
  smoke, geometry gate and screenshot is unchanged by default.
- **Button hints** removes the `CornerHints` pills (`(B) Back · (-)
  Details` bottom left, `(A) Select · (+) Menu` bottom right) on Home and
  Library. They float in a `Stack` over the bottom band; the band's height
  (`CornerHints.reservedHeight` under the dock, or the dock-reveal strip)
  is not tied to them and stays, so the dock and grid never move. Their
  tap / UIA targets (`details-open-hit`, `menu-open-hit`) go with them;
  the − and + buttons, keys and every native peer still work. Key legends
  inside panels (game settings, media, browsers) belong to those panels
  and are not affected: iiSU's toggle is about the chrome hint bar, and a
  panel legend is the only place its keys are named.
- **System status** hides the clock, date, battery and FULLSCREEN
  readout; the notifications bell is a control (D-pad chrome stop, badge,
  `Open notifications`) and stays. **No reflow:** each hidden part stays
  laid out (`Visibility` with `maintainSize`, so unpainted, not hit, not
  in semantics) and the pill keeps a transparent 1 px border so its
  padding is unchanged. The cluster keeps its exact size: the bell, the
  M79 pencil, the title pill, the RT tail and `TopBarBands`' band / second
  band / tail-drop decisions are the same as with status shown, at every
  width and text scale. A first draft dropped the pill decoration and the
  geometry test caught a 2 px shift (the border is padding). The pill
  background is drawn as a round chip behind the bell alone
  (`status-bell-chip`), so no empty pill is left.
- **Rows.** Settings → **Display** heading after Motion: "Button
  hints" and "System status" switches (A / Enter / tap). Each description
  is the same for both values, so a toggle never changes the row's height;
  the focused row stays fully inside the Settings viewport on every frame
  (the M92 / M94 bug class), checked by keys and by peers at 1280×800 @ 1
  and 960×600 @ 1.5. Focus, tab and Settings stay; nothing launches.
- **Peers (native, x 241-244; 240 is `native-trace-state`, 245-249
  spare; 230-233 are M95's).** `settings-button-hints` and
  `settings-system-status` Buttons while Settings is open (Invoke = A on
  the row; Names `Button hints: On|Off`, `System status: On|Off`) and
  `display-state` Text always (`hints=<on|off> status=<on|off>`), and
  `display-geometry` Text (`bell=L,T,W,H title=T,H profile=… pencil=…
  search=… back=… select=…`, logical px or `none`; the title pill as top
  and height only, since its width follows the focused title and would
  change the peer on every focus move): HomeDeck measures
  those chrome boxes 250 ms after a build. The first CI smoke tried to read
  Flutter's own semantics rectangles through UIA, but the hosted runner
  exposes none of them (the only `Open notifications` element was the
  native 1×1 peer), so the "hiding moves nothing" gate reads HomeDeck's
  numbers instead.
  MethodChannel `setDisplayPeers {rowVisible, hintsName, statusName,
  status, geometry, seq}` and `displayPeer <hints|status>` back to Dart. Traces:
  `display_set hints=<on|off>`, `display_set status=<on|off>`.

Tests: `test/core/display_toggles_test.dart` (defaults, only "off" saved,
junk values, names), `test/ui/display_settings_test.dart` (rows, peers only
while Settings is open, D-pad + A, saving, a hidden status not painted /
hit / read out, every value of both rows fully inside the Settings viewport
after every frame by keys and peers at 1280×800 @ 1 and 960×600 @ 1.5, and
geometry: the title pill, profile, bell, pencil, status pill, dock tabs,
search, tiles and Library folders keep their exact rectangles through every
hints / status combination on Home and Library at 1280×800 @ 1, 960×600 @
1.5, 960×600 @ 1.5 with 150 % text (reflowed top bar) and 900×600 @ 1
(second band), none pushed off screen). CI adds
`tool/windows_display_smoke.ps1` (UIA peers, persistence across restarts,
`display-geometry`: the hint boxes gone and every other chrome box
unmoved, back at the baseline when shown again). Checklist: `docs/proof/m96-ally-checklist.md`.

### M97 Optional RetroAchievements sign-in (read-only, offline by default)

**Why.** Owner-approved 2026-12-27 (via Chief of Staff): an optional
RetroAchievements sign-in for ROM games, with offline operation staying the
default. Hard rules for this milestone: no real account access and no real
network call to RetroAchievements anywhere (tests, CI, local runs, Ally);
no user name, key, password or response body in any log, trace, plain-text
file or UIA Name; Credential Manager (or user-scoped DPAPI) only; sign-out
deletes the credential and every cached RetroAchievements value.

#### Step 1: supported integration methods (research before code)

Read on 2026-12-27 from RetroAchievements' own sources on GitHub (so no
request went to retroachievements.org): the API documentation repository
`RetroAchievements/api-docs` (commit bde28a2, 2026-12-09: `docs/index.md`,
`docs/getting-started.md`, `docs/connect/standalone.md`, the `docs/v1/*`
endpoint pages), the site source `RetroAchievements/RAWeb` (commit f3f983d,
2026-12-24: `app/Api/RouteServiceProvider.php`, `config/api.php`,
`resources/js/pages/terms.tsx`, the source of retroachievements.org/terms)
and the emulator library `RetroAchievements/rcheevos` (`include/
rc_consoles.h`, `src/hash/rc_hash.c`, `src/hash/rc_hash_rom.c`).

- **Web API (v1, `https://retroachievements.org/API/API_<Name>.php`).**
  The documented API for third-party clients. Authentication is the
  caller's own **Web API key**, passed as the `y` query parameter. Any
  account holder copies it from the "Keys" section of their control panel
  (`retroachievements.org/controlpanel.php`, the settings page). There is
  no app registration, client id or extra terms step. The docs say to
  "store your API key as though it is a secret, like a password". The
  official clients (`api-js`, `api-kotlin`) take user name + Web API key.
  User endpoints take `u` (user name or, since 2025, the stable ULID; names
  can change).
- **Rate limits.** "Rate limiting is enabled"; the docs publish no number
  for v1 and ask clients to "be reasonable about your usage", cache or
  preload where possible (game data is "very static"), and to ask in the
  Discord `#coders` channel if the per-user limit is not enough. RAWeb's v2
  and internal APIs throttle at 60 requests / minute by default
  (`config/api.php`). `API_GetGameList` carries an explicit warning to
  "aggressively cache" it (huge per-console responses).
- **Endpoints for this feature.** User profile `API_GetUserProfile` (`u`;
  returns `User`, `ULID`, points; used once to check a sign-in). Recent
  unlocks `API_GetUserRecentAchievements` (`u`, `m` minutes back, default
  60). Per-game progress `API_GetGameInfoAndUserProgress` (`g`, `u`; one
  game) and `API_GetUserProgress` (`u`, `i` list of game ids), and the
  docs' recommended `API_GetUserCompletionProgress` (`u`, `c` up to 500,
  `o`; unlocked / possible for every game the user has played). Hashes:
  `API_GetGameHashes` (`i` game id) and `API_GetGameList` (`i` console,
  `h=1` hashes, `f=1` only games with achievements).
- **Password login.** Not part of the Web API. `dorequest.php?r=login2`
  with user name and password belongs to the **Connect API**, which the
  docs call "private and locked down, used by emulators". Standalone
  integrations get a dedicated integration account set up with the admin
  team. Third-party apps are not offered a password login: "We will
  support OAuth2 in the future, but it's not production-ready yet". RAWeb
  has OAuth / v2 routes in code, but they are undocumented for third
  parties. So password login is unsupported for this use and is rejected;
  HomeDeck never asks for or stores a password.
- **Terms of use.** retroachievements.org/terms: by using the services the
  user agrees to the current Terms of Use and the Users Code of Conduct
  (accepted when the account was created). Achievement titles,
  descriptions and related metadata "may be referenced or reused by third
  parties (eg: for tracking sites or community tools)". Achievement
  trigger logic is proprietary and must not be reused (HomeDeck never reads
  it). RetroAchievements keeps API usage logs. No API-specific agreement,
  registration or key request exists beyond the user's own account.
- **Game matching.** RetroAchievements identifies a game by the MD5 of the
  ROM contents under per-console rules (rcheevos `rc_hash_*`: whole file
  for most cartridge consoles; NES / FDS skip a 16-byte header; SNES skips
  a 512-byte copier header when the size is 512 over a multiple of 8 KiB;
  PC Engine skips 512 when `size & 512`; Lynx skips its 64-byte `LYNX`
  header; N64 normalizes v64 / n64 byte order to z64; disc systems use
  per-format sector reads; files are hashed up to 64 MiB). The site's
  "Supported Game Files" are these hashes. Title matching is not
  supported. RetroAchievements titles, No-Intro names and HomeDeck display
  names differ (regions, revisions, hacks, `~Hack~` / `~Homebrew~`
  prefixes), and a wrong match would show another game's progress.

**Decision.** Use the Web API v1, read-only, with the user's own user name
and Web API key: the method RetroAchievements documents for third-party
clients, with no registration and no terms beyond the user's account, so
no owner decision is pending. Match ROMs by RetroAchievements hash only,
computed locally for the cartridge consoles whose rule is the whole file
or a fixed header: NES, SNES, Game Boy / Color / Advance, N64, Mega Drive,
Master System, Game Gear, PC Engine, Atari 2600, Lynx, Neo Geo Pocket and
WonderSwan. Disc images, archives (`zip`, `7z`) and other consoles are
"not supported" and cause no request; a later milestone can port more
rcheevos rules. Password / Connect API login is not implemented.

#### Step 2: product

- **Settings → RetroAchievements** (after Display, so every row above
  keeps its D-pad order): heading, "Optional, off by default. Shows
  RetroAchievements progress for ROM games. Needs a network connection
  while signed in; HomeDeck works offline without it." Then `Not signed
  in` / `Signed in as <name>` and one button. The button keeps one
  HomeScreen-owned focus node across Sign in → Sign out → Sign in.
  - **Sign in** opens a sheet over Settings (drawn like the M94 ROM folder
    browser; it never takes focus, so the button's Enter is A on it). It
    has a user name field and a Web API key field (dots), and the shared
    on-screen keyboard (`OnScreenKeyboard`, now with host labels and wide
    keys) with Shift (both values are case-sensitive letters and digits),
    ⌫, Clear, a field switch and Next / Sign in. D-pad moves, A presses, B
    / Esc cancels (both drafts dropped). A hardware keyboard (or the runner
    hook, which now also types while the sheet is up) types into the
    active field; Tab switches fields. Sign in checks the pair with one
    `API_GetUserProfile` read. Success saves it and closes the sheet with
    focus on the button, now Sign out. A refusal keeps the sheet, clears
    the key and shows the reason.
  - **Sign out** asks for a second press ("Press again to sign out", red,
    like ROM Remove); moving focus away disarms. It then deletes the
    Credential Manager entry and the cache folder and clears every value
    in memory, and says so under the row.
  - The user name is painted but kept out of semantics (`Signed in` /
    `Not signed in`); no UIA Name ever carries it.
- **Signed out or offline, nothing changes outside that row.** While
  signed out `RetroService.refresh` returns before hashing, reading the
  cache or touching the client, `progressFor` reports "unsupported" (the
  detail line is hidden) and `trophyRows` is empty. Production builds the
  client with `IoRetroTransport`; `flutter test` gets a transport that
  refuses every request and an in-memory store.
- **Signed in.** A ROM game's detail page gets a `RetroAchievements` fact
  (`12 / 40 unlocked · 30%`, `Reading progress…`, `No RetroAchievements
  set for this ROM`, or the offline line; `· saved` when shown from the
  cache after a failed refresh). Matched ROM games join the Trophies tab
  as rows `ra:<game id>` labelled RetroAchievements, with their recent
  unlocks in "Recent unlocks". The column heading reads "Games" then (Steam
  only: "Steam games", unchanged). Opening one opens its detail page.
- **Request volume.** Profile once at sign-in. `API_GetGameList` (`h=1`,
  `f=1`) once per console the user has a hashable ROM for, reused for 7
  days. `API_GetUserCompletionProgress` (`c=500`) plus
  `API_GetUserRecentAchievements` (`m` = 30 days) together at most every
  10 minutes, and only when the Trophies tab or a ROM game's detail page
  asks and at least one ROM matched. Nothing at startup, on resume or
  after a launch. A typical session asks 0-5 times.
- **Client.** `RetroClient` over an injectable `RetroTransport` (dart:io
  `HttpClient`: 10 s connect, 20 s whole request, no redirects, 2 MiB cap
  (24 MiB for hash lists), `User-Agent: HomeDeck/1.0.0 (Windows)`). 401 /
  403 / 404 / an empty profile / an "Unauthenticated" message mean
  `bad_key`; 429 `rate_limited`; socket / TLS errors `offline`; no answer
  in time `timeout`; anything else `server`. After rate_limited / offline
  / timeout / server it backs off 30 s, doubling to 15 min, or the
  server's Retry-After when longer (capped at 1 h). During the backoff it
  answers without a request. A refused key does not back off. Errors keep
  only their kind: exception texts (which can carry the URL, and so the
  key) are dropped. Everything is async IO; ROM hashing runs in an isolate
  and is cached by path, size and modified time. Nothing waits on it: no
  launch, focus move or frame does.
- **Storage.** The sign-in (user name, key, ULID) is one Credential
  Manager generic credential, `HortonPress/HomeDeck/RetroAchievements`
  (CredWriteW / CredReadW / CredDeleteW via FFI like the SteamGridDB key;
  persist local machine, visible only to the signed-in Windows user; the
  credential's UserName field is the fixed `HomeDeck`). Nothing goes to
  library.json or preferences. The cache folder
  `<support>/retroachievements/` holds parsed values only (ROM hashes,
  per-console hash → game id / title / count, progress and recent unlock
  titles), never a response body, user name or key. It is written only
  while signed in, deleted on sign-out (after any in-flight write
  finishes) and wiped on a new sign-in.
- **No secrets in output.** Traces record only kinds
  (`retro_signin result=bad_key`, `retro_refresh failed=offline
  backoff=false`, `retro_signout ok=true`). `RetroCredentials.toString`
  is redacted. `retro-state` carries `signed_in=yes|no`, `busy`,
  `requests`, `last`, `matched`, `sheet`, `armed` and, while the sheet is
  open, field / lengths / keyboard selection. Never a value.
- **Test / smoke origin.** `HOMEDECK_RA_BASE_URL` may point the client at
  a local fake. Only a loopback `http(s)` origin (127.0.0.1, localhost,
  ::1) with no path, user info or query is accepted, so the key can never
  be sent to another host by configuration. Anything else means the
  production origin.
- **Native UIA peers (x slots 250-252; 253-259 spare).** `retro-state`
  Text (250, always). While Settings is open: `settings-retro-signin`
  Button (251, signed out; Name `Sign in to RetroAchievements`, and with
  the sheet open `Submit RetroAchievements sign-in`, which acts like
  Next / Sign in) and `settings-retro-signout` Button (252, signed in;
  `Sign out of RetroAchievements`, armed `Confirm sign out of
  RetroAchievements`). Invoke posts `retroPeer` `signin` / `signout`;
  nothing launches.

#### Step 3: tests

`test/core/retro_achievements_test.dart`: rcheevos hash rules; the
loopback-only override; the fake client (success, bad key in five forms,
rate limited with Retry-After and no second request during the backoff,
offline with doubling backoff, timeout, server errors); failure texts free
of key / user / URL; credential records and redacted `toString`; the store
(saved on success, nothing on a refusal or a malformed value, read back at
load with no request, write failure leaves HomeDeck signed out); zero
requests and no cache folder while signed out; hash match, one read each,
cached within 10 minutes and across runs; offline backoff; sign-out
deleting the credential, the cache folder and every value (also during a
refresh, and when the store refuses); a log-scrubbing test that captures
every ScanTrace line and debugPrint through every outcome and checks
traces, statuses, messages and cache files for the user name, key, ULID
and URL. `test/ui/retro_settings_test.dart`: the signed-out row and
peers; the whole RetroAchievements section inside the Settings viewport
after every row change (focus, sheet open, sign-in, arm, disarm, sign-out,
cancel) at 1280x800 @1 and 960x600 @1.5; the sheet fitting at 960x600 @1.5
with D-pad and A on its keys; refused, offline and rate-limited sign-ins;
no semantics label / value / identifier or peer Name with the user name or
key; zero requests and an unchanged Trophies tab and detail page while
signed out; progress on the detail page and the Trophies tab when signed
in (3 requests in all). CI `tool/windows_retro_smoke.ps1` drives the row
against `tool/retro_fake_server.ps1` (a TcpListener on 127.0.0.1 that
logs endpoint names only). It checks signed out (0 requests, no
non-loopback TCP connection from HomeDeck, no credential, no cache), a
refused key, sign-in through hook typing and peers, the Credential
Manager entry (`cmdkey /list`), one read each from the Trophies tab and
none on the second visit, the restart, the two-press sign-out deleting the
credential and the cache folder, a signed-out restart with 0 requests, and
the user name and key absent from every profile file, the trace and UIA.
Device checklist: `docs/proof/m97-ally-checklist.md` (local fake or
signed-out path only).

#### M97 Ally follow-up: keyboard focus after a RetroAchievements peer Invoke (RA3)

**Finding (Ally X, 206b433, 1280x800 @96).** RA3 opened the sign-in sheet
by Invoking `settings-retro-signin` and typed `FakeUser01`. The second
Invoke (Next, to the key field) left HomeDeck foreground but the Flutter
view without Win32 keyboard focus, so the driver's focus guard stopped
before typing the key. A screen-reader user would meet the same state.

**Read-only analysis.** The two Invokes do the same focus-related work.
The native Invoke only posts the action, and `SetVisible` / `SetName` use
`SW_SHOWNA` and never call `SetFocus`. Flutter primary focus stays on the
RetroAchievements button after both (widget test). So the Next path does
not drop focus by itself. What was missing is anything that keeps focus
on the view.

**Evidence (CI 6301a9e, HomeDeck's own trace).** At every
`settings-retro-signin` action in the smoke, Win32 keyboard focus sat on
the top-level `FLUTTER_RUNNER_WIN32_WINDOW`, not on `FLUTTERVIEW`. An
activation can leave focus on the top-level window (the template moves it
to the view only in its own WM_ACTIVATE handler, which runs after plugins
and other handlers). Typed keys still worked: the runner forwards keys
from the top-level window to the view. A peer child HWND could also take
focus (a UIA client focusing it). Neither was ever given back to the view.

**Fix (runner).**
- The top-level window hands keyboard focus to the Flutter view as soon as
  it receives `WM_SETFOCUS`, before plugins see the message. Keys posted
  to the top-level HWND are always forwarded to the view; real keyboard
  input goes to the focused view itself.
- Every `SettingsUiaPeer` refuses keyboard focus. `WM_SETFOCUS` hands it
  to the `FLUTTERVIEW` sibling, and `WM_MOUSEACTIVATE` returns
  `MA_NOACTIVATE`.
- At a RetroAchievements peer action HomeDeck traces
  `retro_peer_focus action=<a> view=0 holder=<class>` if the view still
  lacks focus (diagnostics only). An earlier attempt (fcf53b3) moved focus
  inside the Invoke. It reordered the view-focus event with the sign-out
  action, and the final sign-out state reached UIA about 15 s late in
  both CI runs, so focus is no longer moved there.
- Dart traces each RetroAchievements peer action (armed / focus / sheet),
  focus loss and sign-out start and end (booleans and kinds only).

Tests: `test/ui/retro_settings_test.dart` (Next keeps focus on the button,
like open, and hardware keys type the key). `tool/windows_retro_smoke.ps1`
reads the focus window on HomeDeck's UI thread with `GetGUIThreadInfo`. It
must be `FLUTTERVIEW` after open, Next and submit, and after the smoke
pushes Win32 focus onto the sign-in peer HWND. The trace must hold no
`retro_peer_focus` line, meaning the view had focus at every peer action.

**Sign-out state lag (found while fixing RA3).** In CI the sign-out's
final `retro-state` (`last=signed_out`) sometimes reached UIA only at the
next Settings change, ~15 s later, although Dart had finished the sign-out
in 40 ms (traces `retro_signout_done ok=true last=signed_out`).
`SetRetroPeers` checked its `seq` once and then showed / hid peer HWNDs
and raised UIA events, which can pump messages. The newer call ran nested
inside it, and the interrupted older call then wrote its stale Name last.
It now writes `retro-state` first and stops as soon as a newer call has
run.

### M98 Automatic artwork: provider research (Step 1, 2026-12-27)

**Question.** Which sources could fill *empty* art slots automatically,
with no new registration, cost or account decision by the owner? Checked
on 2026-12-27 against each provider's own pages (quoted). The checks were
read-only HTTP requests from the Orca Mac during research; HomeDeck code,
tests and CI make no such requests.

| Provider | API / endpoints | Key / registration / cost | Rate limits | Licence / permission for automatic download and caching | Match method |
|-|-|-|-|-|-|
| **Steam public CDN** (`shared.steamstatic.com/store_item_assets/steam/apps/<appid>/library_600x900.jpg`, `library_hero.jpg`, `logo.png`) | Plain HTTPS GET, no API. Legacy unhashed paths; newer apps only publish hashed paths (`…/<appid>/<hash>/library_600x900.jpg`, seen on SteamDB) and the legacy path returns 404 (checked: appid 1145350 → 200 for all three; appid 3505060 → 404). | None. | None published; responses carry `cache-control: max-age=315360000, public`. | No explicit grant for third-party apps. [Steam Web API Terms](https://steamcommunity.com/dev/apiterms) license "Steam Data" to "end users for their personal use", do not mention images, and say "All rights not explicitly granted are reserved". [Steam Subscriber Agreement](https://store.steampowered.com/subscriber_agreement/) §2.A "personal, non-commercial use". These are the same publisher-supplied library assets the Steam client itself downloads into `appcache/librarycache` for the user's owned games, which HomeDeck already reads locally. | Exact Steam appid from the game's own `steam://rungameid/<appid>` target. No title search. |
| **libretro-thumbnails** (GitHub `libretro-thumbnails/<System>` repos, served raw from `raw.githubusercontent.com/libretro-thumbnails/<System_repo>/master/Named_Boxarts/<name>.png`; RetroArch's default host `thumbnails.libretro.com` returned 404 even for files present in the repos on 2026-12-27) | Plain HTTPS GET of a static PNG. `Named_Boxarts` / `Named_Snaps` / `Named_Titles`; "The online thumbnail repositories do not contain logo collections." ([docs](https://docs.libretro.com/guides/roms-playlists-thumbnails/)) | None (GitHub account only for contributing). | None published by libretro; GitHub's raw host applies its own unauthenticated limits (undocumented). | No licence file (`LICENSE` 404; GitHub API `license: null` for the system repos). The README credits the art to "each respective game's developers and publishers". RetroArch, a GPL front-end, downloads and caches these automatically by design. | Exact No-Intro name (the ROM filename stem; `&*/:`<>?\|"` → `_`) plus a system known from an unambiguous ROM extension. RetroArch 1.17+ also tries "name with everything from the first bracket removed": that is fuzzy and HomeDeck does not do it. |
| **SteamGridDB API v2** (`/games/steam/{appid}`, `/grids/steam/{appid}`, `/heroes/…`, `/logos/…`; [OpenAPI 2.10.0](https://www.steamgriddb.com/static/openapi.yml)) | JSON API, then CDN download. Steam appid lookup is exact. | Per-user API key from a free account ("Generate an API key here", Bearer token). #97 already stores a user-entered key in Windows Credential Manager. | None published in the spec. | [Terms of Use](https://www.steamgriddb.com/terms) (effective 2019-07-31): users may not "make any automated use of the Site, the Service or the related systems" and may use it only for "personal, non-commercial use solely as permitted by the normal functionality of the Service". A background downloader conflicts with the first clause. Community art, user-uploaded. | Exact (platform id), or title search (fuzzy). |
| **IGDB** (Twitch) | v4 POST API with `external_games` (steam uid). | Twitch account with 2FA plus a registered app (client id and **secret**, which a shipped desktop app cannot keep secret). "Free for non-commercial usage under the terms of the Twitch Developer Service Agreement"; "commercial partnership" otherwise ([docs](https://api-docs.igdb.com/)). | 4 requests/s, 8 open. | By agreement only. | Title search or external id. |
| **ScreenScraper** | `jeuInfos.php` with crc/md5/sha1 + size. | Developer id/password requested from the site, user account optional. | Per-user quotas by contribution level. | Site content "Creative Commons Attribution-NonCommercial-ShareAlike 4.0"; integration limited to free apps (summary of the dev page, not verified verbatim). | ROM hash (exact). |
| **TheGamesDB** | REST v1 (Swagger shell only was readable). | API key requested via their forum. | Monthly allowance per key. | Not readable. | Title search / platform id. |
| **RAWG** | REST with key. | API key; [terms](https://rawg.io/tos_api) require attribution and a backlink, "No data redistribution". | 20,000 requests / month free. | Attribution required. | Title search. |
| **GOG public product API / Xbox display catalog / Epic** | Undocumented public JSON (GOG `api.gog.com/products/<id>`, Microsoft `displaycatalog`) or authenticated only (Epic). | None (GOG, Microsoft) / Epic account. | Unpublished. | Unpublished, unofficial endpoints. | Store product id. Not used: no documented contract. |

**Recommendation (taken).** The two sources that need no registration,
key, cost or account decision and match exactly:

1. **Steam public CDN** for games whose target is a Steam appid, filling
   only the cover, hero and logo slots that Steam's own local cache, the
   user's grid folder and HomeDeck's custom art leave empty (a Steam game
   the user has not opened in the Steam client often has none cached).
2. **libretro-thumbnails** (raw GitHub) for ROM tiles whose file name is
   an exact No-Intro name (it has a `(Region…)` group) and whose system is
   known from a single-system extension (`.nes .sfc .smc .n64 .z64 .v64 .gb
   .gbc .gba .nds .md .gen .smd .sms .gg .pce .a26 .lnx .ws .ngp`). Disc
   images and archives (`.iso .bin .cue .chd .cso .pbp .zip .7z …`) name no
   single system and are skipped as uncertain. Cover slot only.

Every other source needs an owner-side registration or key (IGDB,
ScreenScraper, TheGamesDB, RAWG) or relies on unofficial endpoints. **SteamGridDB is not used
automatically**: its terms forbid "any automated use", so it stays the
explicit, per-cover Manage Media flow from #97 and M98 reads no
credential at all (no second key store). Revisiting that needs written
permission from SteamGridDB, which is an owner decision and not part of
M98.

**Licence posture (for the owner's awareness, not a blocker under the
milestone's rule).** Neither chosen source grants an explicit licence for
third-party automatic download. Both serve publisher-made art that the
user's own client software already downloads (the Steam client for owned
games; RetroArch for ROM playlists). HomeDeck keeps the art in a local
cache for the user's own display only, never redistributes it, and the
feature is off unless the user turns it on.

### M98 Settings "Automatic artwork" (opt-in)

**What.** Settings → **Artwork** (after Display and RetroAchievements): an "Automatic artwork"
switch, off by default ("Optional. Uses the internet to fill missing
covers for Steam games and ROMs. Your own artwork is never replaced"),
and a "Download missing artwork now" row with a one-line summary. Only
"on" is saved (`autoArtwork: true`); a missing or non-bool value is off.
Sources and matching are the Step 1 recommendation above.

- **Off is today, exactly.** While off: no HTTP client is constructed, no
  request is planned, `art-auto` is never read, and every art fingerprint
  is the pre-M98 string (`ArtQuery.fingerprint` is unchanged;
  `autoFingerprint` adds `|auto-v1|<romPath>` only while on), so index
  entries and resolution are byte-for-byte the old ones. Under `flutter
  test`, and on every non-Windows host, the production client refuses
  each request before a socket opens. Turning it off again stops reading
  the cache at once (tiles go back to what they showed before); the files
  stay for a later "on".
- **Only empty slots, manual always wins.** Downloads go to their own
  cache, `<support>/art-auto/steam/<appid>/<slot>.png` and
  `art-auto/libretro/<sha256(system/name)>/cover.png`, apart from the
  user's art (`art/games/<sha256(id)>/`, legacy title folders). Resolution
  order is unchanged and auto art is consulted last, per slot: a slot is
  filled only when it has no user override, no Manage Media reset marker
  (`<slot>.default`, treated as a manual choice) and no store art (Steam
  grid / librarycache, GOG webcache); the extracted exe icon standing in
  for a cover counts as empty. `GameArt.autoSlots` records which slots
  came from the cache (`ArtSource.online`, "automatic download" in Manage
  Media), and each cached file has a `<slot>.source` provenance line. The
  planner skips (and counts as `skipped_manual`) every slot the user
  filled or reset, so it is never even requested; a later Manage Media
  choice simply wins on the next resolve. Nothing in M98 writes, moves or
  deletes anything outside `art-auto`.
- **Exact matches only.** Steam appid from the game's own `steam://`
  target; ROMs by exact No-Intro file name (a title plus a `(…)` group;
  `&*/:`<>?\|"` → `_` as libretro does) and a single-system extension.
  Disc images and archives (`ambiguous_system`), bare names
  (`not_exact_name`) and names without an extension download nothing and
  are counted as `skipped_uncertain` with that reason code in the trace
  (`autoart_plan … reasons=ambiguous_system=1`), never a title or path.
  There is no title search and no "strip the brackets" fallback.
- **Transport.** Allowlisted origins only: `https://shared.steamstatic.com`
  under `/store_item_assets/steam/apps/` and
  `https://raw.githubusercontent.com` under `/libretro-thumbnails/`, port
  443, no query, no user info; or, from `HOMEDECK_AUTOART_BASE_URL`, an
  `http://127.0.0.1:<port>` / `[::1]` fake (anything else is ignored, so
  the override can never aim HomeDeck at another remote host). No
  redirects, no credentials or cookies, `Accept-Encoding: identity`,
  10 s connect / 25 s whole request, 12 MiB declared and streamed limit,
  `image/png` / `image/jpeg` only (other types are not read). Bodies are
  decoded on a worker (static PNG/JPEG, dimensions checked before pixels,
  ≤ 4096 px, ≤ 8 M pixels, one frame) and re-encoded as PNG (hero ≤ 1920
  px, others ≤ 1200 px), so only plain pixels are stored; then written
  atomically (`.part`, flush, rename). The cache is capped at 256 MiB,
  oldest images trimmed first, only inside `art-auto`.
- **Minimal requests, never in the way.** One background pass per session
  once the existing art gate opens (scans committed, library not empty:
  the M60 rescan and every scan hold it), plus "Download missing artwork
  now". A slot already cached, filled or recorded as missing
  (`<slot>.miss` after a 404/410) is not requested; only the explicit
  action asks again for misses. Duplicate appids share one request. Two
  requests at most in flight; HTTP runs asynchronously on the UI isolate
  (sockets never block it), planning, decoding and writes run off-thread;
  launches and scans are not touched. 429/503: Retry-After (≤ 60 s) else
  2 s / 4 s, three tries, then that provider stops for the pass (over
  60 s stops at once). A connection failure stops the pass at once; two
  timeouts in a row do too. Failures only change counters and the summary
  line ("Stopped: no connection. N downloaded.", "Paused by the server…",
  "N downloaded, N not found, N uncertain skipped.").
- **No keys at all.** Both sources are keyless; M98 reads no credential and
  adds no credential store. The SteamGridDB key from #97 is not used
  (see Step 1). Traces carry counts and reason codes only (`autoart_set`,
  `autoart_enabled`, `autoart_run_now`, `autoart_plan`, `autoart_done`);
  no URL, host, appid, title or path is logged or put in UIA.
- **Peers (native, x 260-262; 250-252 are M97's, 263-269 spare).**
  `settings-autoart-toggle` and `settings-autoart-run` Buttons while
  Settings is open (Invoke = A on the row; Names `Automatic artwork:
  On|Off`, `Download missing artwork now: Off|Ready|Running`) and
  `autoart-state` Text always (`enabled=<yes|no> queued=N fetched=N
  skipped_uncertain=N skipped_manual=N requests=N last=<idle|running|done|offline|rate_limited>`;
  `requests` counts the session, the rest the last pass). MethodChannel
  `setAutoArtPeers {rowVisible, toggleName, runName, status, seq}` and
  `autoArtPeer <toggle|run>` back to Dart.
- **Rows keep their height.** The switch's description is the same for
  both values and the summary is one ellipsized line, so no value, label
  or summary change resizes a row; tests check the whole focused row
  inside the Settings viewport after every frame of each change (keys
  and peers) at 1280×800 @ 1 and 960×600 @ 1.5.

A review of the first draft (widget test) found a real race: with two
workers, one could take the last job while the other waited at the closed
scan gate, and the second then failed on an empty queue and ended the pass
as "offline". The worker now re-checks the queue after the gate; a core
regression test fails without the check.

Tests: `test/core/auto_art_test.dart` (matching and reason codes, URL
allowlist and loopback override, fake-client success / not found / miss
memory / ambiguous / rate limited / offline / timeout / bad content type /
oversize / concurrency / scan gate / gate race, user overrides, reset
markers and store art kept, including after a re-resolve in a new cache,
offline second session with zero requests showing the cached art, atomic
writes and the cap, zero network and unchanged fingerprints while off, log
scrub of traces and the peer, and `IoAutoArtClient` against a local
`HttpServer` on 127.0.0.1: redirects not followed, types, streamed
oversize, Retry-After, closed port = offline);
`test/ui/autoart_settings_test.dart` (rows, peers only while Settings is
open, D-pad + A and peer toggling, zero clients while off through a full
app session, containment at both sizes). CI adds
`tool/windows_autoart_smoke.ps1` with `tool/autoart_fake_server.ps1`
(127.0.0.1 only). Checklist: `docs/proof/m98-ally-checklist.md`.

### M98 source terms review: Steam public CDN and libretro-thumbnails (owner request, 2026-12-27)

**Scope and method.** The owner asked for an in-depth check of both online
sources in PR #130 before anything else on the PR. All pages below were
fetched read-only on 2026-12-27, from the public web or (for GitHub
issues and repository metadata) the public GitHub API. No account was
registered, nobody was contacted, and no artwork was downloaded. Quotes
are verbatim. This is a reading of public documents for a product
decision, not legal advice. No product code changed for this review.

#### 1. Steam public CDN

**What #130 requests.**
`https://shared.steamstatic.com/store_item_assets/steam/apps/<appid>/library_600x900.jpg`,
`…/library_hero.jpg` and `…/logo.png`, only for an appid taken from a
game's own `steam://` launch target, only for slots that are still empty,
and only after the user turns the feature on. #130 does not call the
Steam Web API (`api.steampowered.com`) or the store `appdetails`
endpoint, and it sends no key.

**Documents read**

| # | Document (URL) | Version | What it says that matters here |
|-|-|-|-|
| S1 | Steam Subscriber Agreement (https://store.steampowered.com/subscriber_agreement/) | "This Agreement was last updated on September 10, 2026 ("Revision Date")" | See S1a–S1e |
| S2 | Steam Web API Terms of Use (https://steamcommunity.com/dev/apiterms) | "Last updated July 2010" | See S2a–S2b |
| S3 | Valve Site Terms of Use (https://www.valvesoftware.com/en/legal) | undated | See S3a |
| S4 | Steam Legal Info (https://store.steampowered.com/legal/) | © 2026 | "All other trademarks are property of their respective owners." Copyright claims go through Valve's notice page. |
| S5 | Steamworks, Library Assets (https://partner.steamgames.com/doc/store/assets/libraryassets) | current | Library Capsule: "Please use the key art and logo that is being used for any retail boxes or marketing." "Library Assets are only visible for applications that have a published store page on Steam." |
| S6 | Steamworks, Steam Branding Guidelines (https://partner.steamgames.com/doc/marketing/branding) | current | Covers the Steam logo and marks only: "The Steam logo may not be used in any manner that might imply that any non-Valve materials are sponsored, endorsed, licensed by, or affiliated with Valve." Nothing about game art. |
| S7 | Steamworks, Onboarding (https://partner.steamgames.com/doc/gettingstarted/onboarding) | current | "You will also need to electronically sign the Non Disclosure Agreement and the Steam Distribution Agreement." The Distribution Agreement, where publishers license their art to Valve, is not public. |
| S8 | `robots.txt` on the CDN hosts | fetched 2026-12-27 | `shared.steamstatic.com`, `shared.cloudflare.steamstatic.com`, `cdn.cloudflare.steamstatic.com`, `shared.akamai.steamstatic.com`, `steamcdn-a.akamaihd.net`: all 404 (no robots file). `store.steampowered.com/robots.txt` disallows only specific paths (`/share/`, `/widget/`, `/email/` …). |

- **S1a, definition (§1.B).** "The Steam client software and any other
  software, content, and updates you download or access via Steam,
  including but not limited to Valve or third-party video games and
  in-game content, … are referred to in this Agreement as "Content and
  Services"".
- **S1b, licence (§2.A).** "Valve hereby grants, and you accept, a
  non-exclusive license and right, to use the Content and Services for
  your personal, non-commercial use … To make use of the Content and
  Services, you must have a Steam Account and you may be required to be
  running the Steam client".
- **S1c, ownership (§2.F).** "All title, ownership rights and
  intellectual property rights in and to the Content and Services and any
  and all copies thereof, are owned by Valve and/or its or its
  affiliates' licensors. All rights are reserved, except as expressly
  stated herein."
- **S1d, restrictions (§2.G).** "you may not, in whole or in part, copy,
  photocopy, reproduce, publish, distribute … the Content and Services …
  without the prior consent, in writing, of Valve. You are entitled to use
  the Content and Services for your own personal use, but you are not
  entitled to: (i) sell … or transfer reproductions of the Content and
  Services to other parties … (iii) exploit the Content and Services or
  any of its parts for any commercial purpose".
- **S1e, automation (§4.C, new in the September 2026 revision).** "You
  may not use any form of scripts, bots, macros, or other
  non-human-controlled systems ("Automation") to interact with Content
  and Services on Steam in any manner, including but not limited to:
  Automating the Steam account creation process, Faking gameplay
  statistics …, Earning rewards or progress without genuine user input,
  Participating in adjudication systems …". §4.D: "Valve may restrict or
  terminate your Account(s) or a particular Subscription for any conduct
  or activity that is … Automation".
- **S1f, fan art (§2.D)** covers only "content from Valve games", and
  "If you incorporate any third-party content … you must be sure to
  obtain all necessary rights from the owner of that content." It grants
  nothing for third-party games' art.
- **S2a, Web API scope.** "The Steam Web APIs are Valve's service allowing
  licensees to retrieve certain data regarding Steam and games available
  via Steam ("Steam Data")"; licensees may "distribute Steam Data to end
  users for their personal use via your Application". Images and CDN
  hosts are not mentioned. The licence requires an API key ("You agree to
  keep your Steam Web API key confidential") and caps use at "one hundred
  thousand (100,000) calls to the Steam Web API per day".
- **S2b.** "You may not use the Steam Web API or Steam Data in any way
  that violates the Steam Subscriber Agreement." "All rights not
  explicitly granted are reserved" (§9 Intellectual Property).
- **S3a, Valve Site Terms** (valvesoftware.com only): "Materials"
  include "any images, logos, designs"; the licence is to "download to
  one (1) computer, solely for your personal use, one (1) copy of any
  Materials … for the duration of your next session of using the Site";
  you may not "use or transmit any Materials on or to any other Web site
  or network". Whether these terms reach the Steam CDN hosts is not
  stated.
- **No Valve statement found** on third-party launchers using CDN art,
  on automated requests to the CDN hosts, or on a CDN rate limit. A web
  search (2026-12-27) found only community projects that fetch the same
  URLs, for example a pull request whose author confirmed the endpoint by
  testing, not by any Valve policy
  (https://github.com/gascarcella/psxstack/pull/98), and community rate
  figures for the separate store API that are not from Valve.

**Who holds the rights.** Each game's library art is the developer's or
publisher's key art, uploaded by them (S5: "the key art and logo that is
being used for any retail boxes or marketing"). Valve's own documents
describe ownership as "Valve and/or its or its affiliates' licensors"
(S1c), and the licence Valve receives from publishers is in the
non-public Steam Distribution Agreement (S7). Valve holds the Steam marks
(S4, S6) and the art of Valve's own games (S1f).

**Permitted (explicitly).** A Steam subscriber's own personal,
non-commercial use of Content and Services through Steam (S1b, S1d).
In practice, the Steam client downloading and caching these images for
the user's library. HomeDeck already reads that local cache (M65), which
needs no network request.

**Restricted (explicitly).** Copying, reproducing, publishing or
distributing Content and Services without Valve's written consent (S1d).
Any automated interaction with Content and Services on Steam "in any
manner" (S1e). Commercial exploitation (S1d). Implying endorsement through
Steam marks (S6).

**Unclear.**
1. Whether publicly served CDN library images are "Content and Services"
   ("any … content … you download or access via Steam"; S1a). If they
   are, an app fetching them by script is within the literal words of
   §4.C, even though every listed example concerns accounts, gameplay or
   moderation.
2. Whether the SSA binds HomeDeck at all. HomeDeck is not a subscriber;
   its user may be one. It fetches only for appids already in that
   user's Steam library, on the user's opt-in.
3. Whether a local display cache is a "reproduction" under §2.G, or
   personal use under §2.A.
4. The unhashed legacy paths are undocumented (newer apps return 404),
   and there is no published rate limit for the CDN.

**Unresolved questions.** Does Valve consider opt-in, per-user fetching
of these public images by a free third-party launcher acceptable, and is
SSA §4.C meant to cover it? Is there a documented, supported way to get
library art for owned appids? Is there a request limit?

**Permission request, if the owner wants certainty.** Ask Valve (no
public contact for CDN use is given; the documents name only
`webapi@valvesoftware.com` for Web API breach reports and the copyright
notice page; the general route is Steam Support / Valve legal): "May a
free, open-source third-party launcher, only when its user turns the
option on, fetch `library_600x900.jpg`, `library_hero.jpg` and
`logo.png` from `shared.steamstatic.com` for appids installed in that
user's Steam library, cache them on the user's device for display only,
never redistribute them, and keep to at most three requests per game per
session? Does SSA §4.C apply, and is there a limit or endpoint you
prefer?" Individual publishers hold the art rights. Asking each of them
is impractical, which is why the Valve answer matters.

#### 2. libretro-thumbnails

**What #130 requests.**
`https://raw.githubusercontent.com/libretro-thumbnails/<System_repo>/master/Named_Boxarts/<exact No-Intro name>.png`,
only for ROM tiles with an exact No-Intro name and a single-system
extension, only for an empty cover slot, and only after the user turns
the feature on. #130 does not use `thumbnails.libretro.com`.

**Documents read**

| # | Document (URL) | Version | What it says that matters here |
|-|-|-|-|
| L1 | Repository licence metadata, GitHub API `orgs/libretro-thumbnails/repos` and `repos/libretro/libretro-thumbnails` | fetched 2026-12-27 | All 133 repositories in the `libretro-thumbnails` organization report `license: null`; there is no LICENSE file. The original `libretro/libretro-thumbnails` is archived, also with no licence. |
| L2 | README (https://github.com/libretro-thumbnails/libretro-thumbnails) | current `master` | See L2a–L2c |
| L3 | Issue #6 "License?" (https://github.com/libretro-thumbnails/libretro-thumbnails/issues/6) | 2017-12-04, closed 2023-06-03 | Maintainer statements on rights; see L3a |
| L4 | Issue #173 "Request for permission to use Libretro Thumbnails in an open-source N64 project" (https://github.com/libretro-thumbnails/libretro-thumbnails/issues/173) | opened 2026-10-29, open, 0 comments | See L4a |
| L5 | Issue #21 "Would like to post the full set as a torrent" (https://github.com/libretro-thumbnails/libretro-thumbnails/issues/21) | 2018, closed | Maintainer: "Seems like a great idea!" Informal; no licence or terms given. |
| L6 | Libretro docs, "ROMs, Playlists, and Thumbnails" (https://docs.libretro.com/guides/roms-playlists-thumbnails/) | current | See L6a |
| L7 | `thumbnails.libretro.com` and the RetroArch site | fetched 2026-12-27 | The server root is an empty "Index of /" listing; `/robots.txt` is 404; `retroarch.com/index.php?page=terms` has no terms (it renders the home page); the RetroArch privacy page covers advertising cookies only. No libretro terms of service for the thumbnails exist that I could find. |
| L8 | GitHub Terms of Service (https://docs.github.com/en/site-policy/github-terms/github-terms-of-service) | "Effective date: April 27, 2026" | See L8a–L8c |
| L9 | GitHub Acceptable Use Policies (https://docs.github.com/en/site-policy/acceptable-use-policies/github-acceptable-use-policies) | current | See L9a–L9b |
| L10 | GitHub changelog, "Updated rate limits for unauthenticated requests" (https://github.blog/changelog/2025-05-08-updated-rate-limits-for-unauthenticated-requests/) | 2025-05-08 | "These changes will apply to operations like … downloading files from raw.githubusercontent.com." No number is published for raw downloads (the REST API's unauthenticated limit is "60 requests per hour", https://docs.github.com/en/rest/using-the-rest-api/rate-limits-for-the-rest-api). |

- **L2a.** "`Named_Boxarts` are scans of the boxes or covers of games".
- **L2b, Credits.** "The files in the repository have many different
  sources. Thank you to the many contributors, in-game photographers,
  scanners, collectors, sites, and site managers" (MobyGames, Fandom,
  volunteer pull requests), and "*The game art itself and promotional
  art originates from the work of each respective game's developers and
  publishers.*"
- **L2c.** "Promotional material are acceptable when no official boxart
  is available." "Thumbnails for RetroArch, organized into separate
  repositories by system/console".
- **L3a, maintainers on rights.** kwyxz (repository contributor),
  2018-01-05: "Sounds complicated, since we don't own the rights to the
  original arts." 2019-09-24: "Screenshots are fair game, but there's no
  way we'd be able to clear every copyright on box arts and flyers. We're
  in a dark grey area. I agree with @RobLoach it's best not to package."
  RobLoach (contributor), 2019-09-24: "May be best to avoid packaging the
  thumbnails until a clear license is figured out." The issue was closed
  in 2023 without a licence.
- **L4a, the same question as HomeDeck's, unanswered.** A third-party
  developer asked: "Is it permitted for an independent open-source
  application to use the Libretro Thumbnails server to download cover
  artwork in this way?", "Are there any restrictions regarding automated
  downloads, caching, or the number of requests?", "Are there any
  additional considerations regarding the copyright of the cover
  artwork?" No maintainer has replied in two months.
- **L6a, RetroArch's own use.** "RetroArch will connect to
  http://thumbnails.libretro.com and retrieve the available thumbnail."
  "RetroArch retrieves thumbnails from a server
  (https://thumbnails.libretro.com/) that is updated periodically with
  imports from the Libretro thumbnail repository on github." "WARNING :
  the Playlist Thumbnails Updater process will over-write custom
  thumbnails set by the user". Nothing addresses other clients.
- **L8a, GitHub D.5.** "By making a repository public, you grant other
  Users a nonexclusive, worldwide license to use, display, perform and
  reproduce (by forking) Your Content through the Service as permitted by
  GitHub's functionality. … If you post Content you did not create or
  own, you are responsible for ensuring it is licensed under terms that
  permit these uses."
- **L8b, GitHub definition.** "Your Content" "does not include the
  underlying Content created by others." The D.5 grant comes from the
  uploader and covers only the uploader's rights, so it cannot license a
  publisher's box art.
- **L8c, GitHub H (API).** "Abuse or excessively frequent requests to
  GitHub via the API may result in the temporary or permanent suspension
  of your Account's access to the API."
- **L9a, GitHub AUP §4.** No "using our servers for any form of
  excessive automated bulk activity, to place undue burden on our servers
  through automated means". **§6:** "You will not reproduce, duplicate,
  copy, sell, resell or exploit any portion of the Service, use of the
  Service, or access to the Service without our express written
  permission."
- **L9b, GitHub AUP §7.** "Scraping refers to extracting information
  from our Service via an automated process, such as a bot or
  webcrawler"; it is allowed for researchers and archivists, and never
  for spam. Fetching a named file is not clearly "scraping information",
  and HomeDeck is neither a researcher nor an archivist.

**Who holds the rights.** Each game's developer and publisher hold the
copyright in the box art (L2b). The repository maintainers say they do
not own it and cannot clear it (L3a). Scanners and contributors may hold
thin rights in their scans or edits. Nobody has granted a licence (L1).

**RetroArch (first party) vs HomeDeck (third party).** RetroArch is
libretro's own client fetching from libretro's own server, a use the
project designed, documents and operates (L6a). That is the project's own
decision about its own infrastructure. It does not settle the artwork
copyright for libretro either: its own contributors call it "a dark grey
area" (L3a). No libretro document extends any permission to other
clients; the one public request for that (L4) is unanswered. #130 does
not use libretro's server: it downloads from GitHub's raw host, so
GitHub's Terms and AUP govern the access (L8–L10). GitHub's terms
allow display "through the Service as permitted by GitHub's
functionality", but that licence comes only from uploaders and does not
cover the publishers' rights (L8a–L8b).

**Permitted (explicitly).** Viewing and forking the public repositories
through GitHub's functionality (L8a). Nothing else is granted.

**Restricted (explicitly).** Excessive automated bulk activity on
GitHub's servers, and reproducing or exploiting "any portion of the
Service" without GitHub's written permission (L9a); unauthenticated
raw downloads are rate-limited, at an unpublished level (L10).

**Unclear.**
1. Whether libretro accepts third-party clients using
   `thumbnails.libretro.com` or the raw files; L4 asks exactly this and
   is unanswered.
2. Whether occasional per-file raw downloads by a desktop app count as
   "excessive automated bulk activity" or "reproduce … any portion of the
   Service" for GitHub. Nothing suggests a small opt-in cache does, but
   GitHub has not said.
3. The artwork copyright itself, which libretro cannot resolve (L3a).

**Unresolved questions.** Will libretro allow other clients, and on what
conditions (attribution, server vs raw GitHub, request limits)? Is there
any licence for contributors' own scans and edits?

**Permission request, if the owner wants certainty.** Ask the
libretro-thumbnails maintainers (GitHub issue on
`libretro-thumbnails/libretro-thumbnails`, or the libretro forum /
Discord): "May HomeDeck, a free open-source launcher, on its user's
opt-in, download `Named_Boxarts` PNGs for exact No-Intro names (from
`thumbnails.libretro.com` or raw GitHub, whichever you prefer), cache
them on the user's device for display only, never redistribute them,
credit libretro-thumbnails, and keep to one request per game? Are there
limits or attribution you require?" Their answer can cover only the
project's own contribution and server; it cannot license publishers' box
art (their own words in L3a). Asking publishers is impractical.

#### 3. Overall

| | Steam CDN | libretro-thumbnails (raw GitHub) |
|-|-|-|
| Explicit permission for a third-party app | None | None (no licence on any repository) |
| Explicit restriction | SSA §2.G (copy/reproduce without written consent), §4.C (Automation "in any manner") if CDN images are "Content and Services" | GitHub AUP §4 / §6 (bulk automation, reproducing the Service), raw rate limits |
| Rights holder of the art | Each game's developer / publisher (licensed to Valve under a non-public agreement) | Each game's developer / publisher; maintainers disclaim ownership |
| First-party precedent | The Steam client caches the same images for the user's own library | RetroArch fetches from libretro's own server |
| Maintainer statement on third-party use | None found | Unanswered request (#173); "dark grey area" (#6) |
| Who to ask | Valve (Steam Support / Valve legal) | libretro-thumbnails maintainers (they cannot license the art itself) |

**What this changes for #130 (owner decision).** Step 1 said neither
source grants an explicit licence. This review makes that firmer:
neither does, the Steam Subscriber Agreement's September 2026 revision
added a broad automation clause, and libretro's own contributors call the
box art a grey area. Options, lowest risk first:

1. **Ship M98 without online sources.** Keep the plumbing (off by default,
   cache, peers, tests) but no provider. The existing M65 local Steam
   cache keeps working.
2. **Ask first.** Keep #130 unmerged, or merged with the providers
   disabled, until Valve and libretro answer the requests above.
3. **Accept the grey area.** Merge as is: opt-in, the user's own games
   only, a local display cache only, no redistribution, minimal requests.
   The risk is Valve objecting under §2.G / §4.C, or GitHub
   rate-limiting or objecting to raw use; the user-facing failure mode is
   simply "no art".

My recommendation is option 2. Merging with the providers disabled costs
little, and an answer from either party removes the main uncertainty.
I took no action on any option.

Rebased onto main ec33824 (#129, M97 RetroAchievements): the Artwork
section follows the RetroAchievements row, M97's peers keep x 250-252 and
M98's keep 260-262; no M97 code, peer or focus handling changed.

### M98 Step A (owner request): SteamGridDB official API v2 with the user's own key

**Question.** Step 1 excluded SteamGridDB from automatic use on the
strength of its Terms of Use clause against "any automated use". The owner
asked for that exclusion to be re-checked against the official API v2
docs and the official `SteamGridDB/node-steamgriddb` client, separating
website scraping from use of the official API with a user's own key. All
sources were read on 2026-12-27 from public pages and the public GitHub
API. No account, key, contact or live API call was involved. Quotes are
verbatim. This is a reading of public documents for a product decision,
not legal advice.

#### Sources

| # | Source (URL) | Version | Relevant content |
|-|-|-|-|
| G1 | SteamGridDB API v2 reference, rendered from https://www.steamgriddb.com/static/openapi.yml (linked as `spec-url` from https://www.steamgriddb.com/api/v2) | `version: 2.10.0` | See G1a–G1f |
| G2 | SteamGridDB Terms of Use (https://www.steamgriddb.com/terms; text from the page's own script bundle) | "(Effective as of 2019-07-31)" | See G2a–G2e |
| G3 | SteamGridDB FAQ (https://www.steamgriddb.com/faq; same method) | current | "as with all of the assets on the site, they may be used anywhere you can imagine from custom front-ends to the Windows start menu tiles." |
| G4 | Official client `SteamGridDB/node-steamgriddb` (https://github.com/SteamGridDB/node-steamgriddb) | MIT, pushed 2025-08-26 | See G4a |
| G5 | SteamGridDB's own GitHub organization (https://github.com/SteamGridDB) | fetched 2026-12-27 | See G5a |
| G6 | SteamGridDB profile preferences page, API section (site script bundle) | current | "API Key" / "API key for use with the API." with a generate button. Shown only to a signed-in user. |

- **G1a, authentication.** "Generate an API key here." (linking
  `/profile/preferences`); "SGDB uses an Authorization bearer token as
  authentication. Set an "Authorization" header with each request:
  `Authorization: Bearer <token>`". Every read endpoint declares
  `security: - API Key: []`.
- **G1b, exact ids.** `GET /games/{platform}/{platformId}` ("Retrieve game
  via external platform ID") and `GET /grids/{platform}/{id}`,
  `/heroes/{platform}/{id}`, `/logos/{platform}/{id}`, `/icons/{platform}/{id}`
  ("Retrieve grids by platform ID"), with `Platforms` enum `steam, origin,
  egs, bnet, uplay, flashpoint, eshop`; "The game ID used by the
  platform." Title search exists separately
  (`/search/autocomplete/{term}`) and is not needed for an exact match.
- **G1c, filters.** `dimensions` (grids include `600x900`; heroes
  `1920x620`, `3840x1240`, `1600x650`), `mimes`, `types` (default
  `"static"`), `nsfw`, `humor`, `epilepsy` (each "Set to `false` to filter
  out …", default `false`), `limit` ("Values > `50` will be ignored."),
  `page`.
- **G1d, response.** Each image has `id`, `score`, `style`, `url` ("Path
  to full size grid image"), `thumb`, `tags`, and `author` (`name`,
  `steam64`, `avatar`). Errors: `401` "Authorization token is missing or
  invalid", `404` "Game Not found".
- **G1e, guidance on load.** On `platformdata`: "Use this sparingly.
  **NOTE:** Do not rely on this data to be always up to date or accurate.
  If you can, get this data from the platform directly." No rate limit,
  quota, caching rule, attribution rule or API-specific terms appear
  anywhere in the spec.
- **G1f, apps the API page lists as using the API.** "Some cool
  applications using the SteamGridDB API. Let us know if you made
  something that belongs here!", among them **steamgrid**, Steam ROM
  Manager, the Playnite SGDB Metadata Extension, UWPHook, GameHub,
  GamerOS (steam-buddy) and Steam Tinker Launch. Several fetch art for a
  whole library automatically. The page also invites client libraries:
  "If you've made one or are planning to, please let us know so we can
  add it here!"
- **G2a, scope.** "“Site” refers to the Company’s website, which can be
  accessed at https://www.steamgriddb.com/, or through our desktop
  application. “Service” refers to the Company’s services accessed via the
  Site or desktop application, in which users can search for, download,
  and upload images related to video games." The Terms never mention the
  API or API keys.
- **G2b, use restrictions.** "You agree that you will not under any
  circumstances: access the Service for any reason other than your
  personal, non-commercial use solely as permitted by the normal
  functionality of the Service, … make any automated use of the Site, the
  Service or the related systems, or take any action that we deem to
  impose or to potentially impose an unreasonable or disproportionately
  large load on our servers or network infrastructure; bypass any robot
  exclusion headers or other measures we take to restrict access to the
  Service, or use any software, technology, or device to scrape, spider,
  or crawl the Service or harvest or manipulate data".
- **G2c, licence to downloaders.** Uploaders "grant to each user of the
  Service, a worldwide, non-exclusive, royalty-free license to access your
  User Content through the Service, and to use, reproduce, distribute,
  prepare derivative works of, display and perform such Content to the
  extent permitted by the Service and under these Terms of Use".
- **G2d, uploads.** "You will not submit content that is copyrighted or
  subject to third party proprietary rights … unless you are the owner of
  such rights or have the appropriate permission".
- **G2e, contact.** Misuse reports go to `jozen@steamgriddb.com`.
- **G4a, official client.** "Get your API key: You can generate an API
  key on the preferences page." "Pass your API key into the constructor:
  `const client = new SGDB('your_api_key');`" Its source
  (`src/index.ts`) sends `Authorization: Bearer ${this.key}` to
  `https://www.steamgriddb.com/api/v2` and has no rate-limit, retry or
  cache logic and no attribution helper.
- **G5a, SteamGridDB's own automatic tools.** Repositories maintained under
  the SteamGridDB organization include `steam-rom-manager` ("The bulk game
  importer and artwork manager for Steam!", GPL-3.0), `steamgriddb-manager`
  (archived: "Automatically find games from launchers on your system and
  import them into your Steam library with a click of a button."),
  `SGDBoop`, `decky-steamgriddb`, and the `node-steamgriddb` and
  `java-steamgriddb` wrappers. Steam ROM Manager's README: "SteamGridDB
  hosts all of the artwork Steam ROM Manager uses".

#### Website scraping vs the official API

The Terms (G2b) forbid scraping, spidering and crawling the website and
"any automated use of the Site, the Service or the related systems". Read
alone, the second clause would cover any program. But SteamGridDB itself
publishes a key-authenticated JSON API with an OpenAPI spec (G1), tells
developers how to get a key and call it (G1a, G4a), maintains official
client libraries (G4, G5), lists third-party apps that call it,
including ones that fetch art for whole libraries automatically (G1f), and
builds bulk automatic artwork tools on it under its own organization
(G5a). The FAQ invites use of the assets "anywhere you can imagine from
custom front-ends" (G3). The consistent reading is that the clause
targets automated use of the website (HTML pages, unauthenticated
endpoints, crawling) and unreasonable load, and that programmatic use of
the official API with a user's own key is the intended channel. My Step 1
blanket exclusion read the clause without that context; it was too broad.

What still applies to API use: a user's "personal, non-commercial use"
(G2b), no "unreasonable or disproportionately large load" (G2b), and the
spec's "use this sparingly" spirit (G1e).

#### Topics the owner asked about

- **API terms.** No API-specific terms exist. The Terms of Use (2019)
  apply to the Service as a whole and do not mention the API (G2a).
- **User key.** Each user generates their own key on their profile
  preferences page (G1a, G4a, G6). This requires that user to have a free
  SteamGridDB account and accept its Terms. HomeDeck itself needs no
  registration, key or agreement, and the owner accepts nothing. Nothing
  published says whether a key may be shared or embedded; the official
  examples always pass "your_api_key" from the person running the code,
  which is what #97 already does (user-entered, Windows Credential
  Manager only).
- **Caching.** Nothing in the spec, Terms or FAQ addresses caching. Users
  receive a licence to "use, reproduce … display" downloaded content "to
  the extent permitted by the Service" (G2c), and the FAQ welcomes use in
  front-ends (G3). A local display cache on the user's own device fits
  that; redistribution is not needed and HomeDeck does not do it.
- **Attribution.** No attribution requirement is published for API use or
  downloads (G1, G2, G3). The API returns each asset's `author` (G1d), so
  HomeDeck can keep it with the cached file and show "SteamGridDB" as the
  source in Manage Media as a courtesy.
- **Rate limits.** None published (G1e). Behave conservatively: only on
  user opt-in with a key; only missing slots; one exact-id request per
  slot with `limit=1` plus one image download; at most two requests in
  flight; stop at a 401/403; back off on 429 / 503 (Retry-After, then
  exponential); stop at the first connection failure; never retry known
  misses in the background.
- **Exact matches.** `steam` appids are a documented exact platform id
  (G1b). HomeDeck has Steam appids for Steam games. It has no documented
  SteamGridDB id for ROMs, and no verified id format for its Epic / EA /
  Ubisoft / Battle.net / Xbox records, so those get no automatic art
  (title search would be fuzzy).
- **Artwork rights.** Assets are user-uploaded community art; uploaders
  promise they hold the rights or permission (G2d) and license other users
  (G2c). SteamGridDB does not warrant this. Some uploads incorporate
  publishers' key art; that risk is the same as for the existing #97
  manual flow.

#### Unknowns

1. No published rate limit or quota (G1e).
2. The Terms predate the API's prominence and do not carve it out
   explicitly (G2a–G2b); the reading above rests on SteamGridDB's own
   conduct and documentation, not on an explicit sentence.
3. "Personal, non-commercial use" (G2b) applies to each user. If HomeDeck
   were ever sold, whether a paid client calling the API on its users'
   behalf is "commercial use" is untested. I did not verify how HomeDeck
   is or will be distributed; this matters only if it is sold.
4. A secondhand 2019-era LaunchBox tracker comment (seen only in a search
   snippet; https://bitbucket.org/jasondavidcarr/launchbox/issues/7454
   now returns 404) said SteamGridDB asked LaunchBox not to integrate
   "their current API version". I could not verify it. It predates API v2
   2.10.0, and SteamGridDB's own list of API users (G1f) contradicts a
   general prohibition.
5. Whether SteamGridDB wants a distinguishing `User-Agent` or a listing
   request ("let us know", G1f) is a courtesy, not a published rule.

#### Decision

Official API v2 use with the user's own key is permitted for an app like
HomeDeck: opt-in, the user's own key, exact Steam appids only, missing
slots only, a local cache for the user's own display, and minimal,
backed-off requests. It needs no registration, terms acceptance, spending
or decision from the owner. Each user accepts SteamGridDB's Terms when
creating the key, as #97 already requires. Step B proceeds on that basis,
with the Steam CDN and libretro-thumbnails providers removed.

### M98 Step B: SteamGridDB API v2 as the only source (owner decision)

**Owner decision (via Chief of Staff, 2026-12-27):** SteamGridDB first;
Steam CDN and libretro-thumbnails disabled. Step A above found official API
v2 use with the user's own key permitted, so #130 was revised. This entry
supersedes the provider, transport and smoke details of "M98 Settings
"Automatic artwork"" above. Everything else there still holds: off by
default, off is unchanged behaviour, only empty slots, manual and reset art
never requested or replaced, cache layout rules, the scan gate, peers and
row containment.

- **One source, the user's key.** `GET /api/v2/{grids|heroes|logos}/steam/<appid>`
  on `https://www.steamgriddb.com` with `limit=1`, `types=static`,
  `nsfw=false`, `humor=false`, `epilepsy=false`, `mimes` per slot and
  `dimensions=600x900` (cover) / `1920x620,3840x1240` (hero), then one
  download of the returned image from `https://cdn2.steamgriddb.com`
  (`/grid/`, `/hero/`, `/logo/` only, no query). Steam appids are a
  platform id the API documents (Step A, G1b); there is no title search.
  ROMs and other stores have no documented exact id and get no automatic
  art.
- **Key handling.** The key is the one #97 already stores, only in Windows
  Credential Manager (`HortonPress/HomeDeck/SteamGridDB`, per-user, local
  machine persistence, no plaintext fallback), so no migration is needed
  and no second store exists. It is read once per pass, only when there is
  something to fetch, and only while the feature is on (`flutter test` and
  non-Windows hosts have no store). No valid key (32 hex): no client, no
  request, `last=no_key`, summary "Add your SteamGridDB API key in Manage
  Media first." The key goes only in `Authorization: Bearer` to the API
  origin; the client refuses to attach it to any other URL, CDN requests
  never carry it, and it never appears in a URL, trace, UIA Name, summary
  or cache file. 401/403 stops the pass (`key_rejected`).
- **Steam CDN and libretro removed.** Their code is gone, and
  `autoArtUrlAllowed` refuses `shared.steamstatic.com`, the other Steam CDN
  hosts, `raw.githubusercontent.com` and `thumbnails.libretro.com`. An image
  URL from the API that is not on SteamGridDB's CDN is never requested.
  Tests prove a mixed library (Steam game and ROMs) only ever reaches the
  two SteamGridDB hosts.
- **Requests.** At most two per empty slot (lookup and download), duplicate
  appids share them, two in flight, misses (404 or an empty list) recorded
  and only retried by "Download missing artwork now", 429 / 503 with
  Retry-After or 2 s / 4 s backoff and three tries, stop at the first
  connection failure or two timeouts. API responses are capped at 1 MiB and
  must be `application/json`; images keep the 12 MiB / PNG-JPEG / decode
  and re-encode rules.
- **Attribution.** None is required (Step A). Each cached slot's
  `.source` line records `provider=steamgriddb slot=… id=… author=…`, and
  Manage Media names the source "SteamGridDB (automatic)".
- **Settings text.** "Optional. Uses your SteamGridDB API key over the
  internet to fill missing Steam game art. Your own artwork is never
  replaced" (one value for both states).

Tests: `test/core/auto_art_test.dart` (31: exact-id URLs and filters, the
allowlist refusing the old hosts, success with the key on API requests
only, no key / malformed key = no client, 401/403, misses, ROMs never
requested, zero Steam CDN / libretro requests in a mixed pass, foreign image
URLs never requested, rate limits, offline, timeouts, bad types, malformed
JSON, oversize, concurrency, the scan gate and its race, manual and store
art kept, the offline cache session, off = no client and no key read, log
scrub including the key, and `IoAutoArtClient` against a local server
checking the Authorization header per path); `test/ui/autoart_settings_test.dart`
(7, adds "on without a key"). CI: `tool/windows_autoart_smoke.ps1` with
the SteamGridDB-shaped `tool/autoart_fake_server.ps1` on 127.0.0.1 and a
synthetic key written to (and removed from) the Credential Manager target;
the script refuses to run if that target already holds a credential.

### Shutdown crash at exit with music playing (patched audioplayers_windows)

The Ally run of #130 at 52007ec recorded a crash at 24 of 29 HomeDeck process
ends, on main ec33824 and #130 alike. Each was a UI process (never the trace
writer), and music-state was `playing=true` in all 29. The crash was
0xC0000409 with parameter 7 (FAST_FAIL_FATAL_APP_EXIT, abort) at
ucrtbase+0xa527e, called from VCRUNTIME140+0x55f2, on thread 0 during
teardown. The stack ran from the HomeDeck window proc through Flutter engine
shutdown into the audioplayers plugin, then mfplat and RTWorkQ, then the
plugin and Flutter again, then abort. A crashed process's trace writer exited
0: it was killed when the job closed, before the static Sink could cancel it
with 6.

**Root cause (audioplayers_windows 4.4.1).** `~AudioplayersWindowsPlugin` was
empty. Members are destroyed in reverse order, so the players were destroyed
last, after the event channels and stream handlers they point to.
`~AudioPlayer` never shut its media engine down or detached the engine's
`IMFMediaEngineNotify` helper. `~MediaEngineWrapper` released its members, and
then its `MFPlatformRef` called `MFShutdown`. While RTWorkQ shut its queues
down on the UI thread, it delivered a pending engine event to the helper. The
helper was still attached, so it called lambdas that capture the wrapper,
whose `std::function` members were already destroyed (a pure virtual call),
or went on to a destroyed EventSink or messenger. `~MFPlatformRef` also threw
from a destructor (`THROW_IF_FAILED(MFShutdown())`). Every one of these paths
ends in abort. Whether an event is still pending at that moment depends on
timing, which is why the crash was intermittent, and an event can only be
pending when the engine is really playing.

**Fix.** A vendored copy of 4.4.1 under `third_party/audioplayers_windows`,
used through `dependency_overrides`. 4.4.1 is the latest stable release. Each
change is marked `HomeDeck:` and listed in its HOMEDECK_PATCH.md:

- The plugin destructor tears every player down and clears them while the
  channels still exist.
- `AudioPlayer::Teardown` detaches the engine callbacks and then clears the
  Flutter pointers.
- `MediaEngineWrapper::Teardown` detaches the helper (it waits for an
  in-flight event), then shuts the engine down without throwing. The wrapper
  destructor calls it, so it also runs if the owner never did.
- `~MFPlatformRef` logs a failed MFShutdown instead of throwing.

Nothing in the fix depends on an audio device being present.

Tests: `tool/tests/audioplayers_teardown_contract_test.py` checks the source
contract: the override and lock, teardown order, and no throw in any plugin
destructor. On the unpatched 4.4.1 sources it fails 12 checks. CI runs
`tool/windows_shutdown_smoke.ps1`, which ends HomeDeck by WM_CLOSE,
CloseMainWindow, Alt+F4, taskkill and Stop-Process. It covers a fresh
profile, Settings open, and the seeded `tool/fixtures/shutdown-pager30` with
Home music on and off. It gates on UI exit code 0, a trace writer that did not
crash, no Application Error / WER / hang event and no WER dump. CI runs it
once without an audio device and once with a VB-CABLE virtual device. The
unpatched build passed 30 of 30 ends even with VB-CABLE, so CI does not
reproduce the timing. The Ally device gate is the end-to-end proof.

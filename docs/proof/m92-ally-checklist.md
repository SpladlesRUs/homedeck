# M92 Settings "Custom music" — Ally X device checklist

Status: pending device qualification. Mac widget tests use synthetic records,
the fake platform adapter, temp-folder music files and a silent music player.
Windows CI (`tool/windows_custom_music_smoke.ps1`) drives the same flow with
UIA peers and bare arrows on a hosted runner that may have no audio device
(playback there is record-only). Neither qualifies the Ally X speakers, its
codecs, its UIA timing or what you actually hear.

## What changed

Settings has a new **Custom music** row (right after "Home music"), matching
iiSU's "Add Custom Music" (Settings → Audio). It shows **None** or the chosen
file's name. A / Enter / a tap opens a controller file browser over Settings:

- Starting places: `HOMEDECK_MUSIC_ROOTS` folders (harness only), the user's
  Music, Downloads and home folders, then the drives.
- D-pad moves, **A** opens a folder or picks an audio file (`.mp3 .m4a .aac
  .wav .wma .flac .ogg`), **B** goes up one folder and, from the starting
  places, closes the browser. A folder opens on its first audio file.
- While a file is set, the first row is **Stop using custom music**.

Picking a file closes the browser (Settings stays open, focus on the Custom
music row), plays it at once and loops it. It is saved in `library.json`
(`"audio": {..., "customMusic": "<path>", "homeTrack": -2}`) and plays on
the next start. The Home music row cycles Shuffle → track 1 … 10 → `<file>
(custom)` → Shuffle while a file is set. A missing or unplayable file falls
back to the playlist (`failed=true`); the choice stays saved.

What does not change: nothing in the browser can launch a game; the tab and
the Library / Home focus never change. Menu music off, a paused Now playing
tile or a running game keep the music silent; the file plays when music
comes back.

## UIA handles (native peers, x slots 215-218; 219 spare)

x 212-214 belong to M91 (Swap A/B and X/Y) and are not used here.

| AutomationId | Type | Shown | Name |
| --- | --- | --- | --- |
| `settings-custom-music` | Button (Invoke = open the browser) | Settings open, browser closed | `Custom music: None` / `Custom music: <file name>` |
| `custom-music-state` | Text | always on Home / Library | `file=<none\|name> failed=<true\|false> picker=closed` or `… picker=<roots\|folder> path=<folder> focus=<name\|remove\|none> items=<n> busy=<bool>` |
| `custom-music-select` | Button (Invoke = A in the browser) | browser open | `Custom music: select` |
| `custom-music-back` | Button (Invoke = B in the browser) | browser open | `Custom music: back` |

`home-music-state` now also reads `pick=custom` and `now=custom`.

## Rules for this pass

- Keyboard + UIA only. No physical buttons, no controller, no mouse or touch
  on game tiles (a single click or tap on a Library game tile selects **and
  launches** it).
- Synthetic fixtures only: the CI Start Menu fixture (two `.lnk` shortcuts
  to a FocusCounter exe that appends a line to `launches.txt`) and a
  `Songs` fixture folder (subfolder `More`, `Fixture Theme.wav`, `Zed.wav`,
  `notes.txt`). Add one real `.mp3` you own to `Songs` for the audible gate.
- **Never send Enter / A while a game tile is focused.** This checklist needs
  no launch; the launch counter must stay at 0 throughout. Drive the browser
  with its peers and `{DOWN}` / `{UP}` only.
- Read UIA (`custom-music-state`, `settings-open`, `settings-custom-music`)
  after **every** Escape before the next step.
- Gates compare geometry against the panel / screen edges, not centre
  tolerances between elements of different heights.
- Text should never show an ellipsis unless it really overflows.

Record for each result: tested commit, `homedeck.exe` SHA256, device, client
size, DPI, system volume, and a screenshot. Client sizes: 1280×800 at 96 DPI,
1280×800 at 144 DPI (150%), and 960×600 at 144 DPI.

## Setup

1. Back up the profile folder `%APPDATA%\Horton Press\HomeDeck`, then delete
   it (a fresh profile).
2. Build the fixtures as `tool/windows_custom_music_smoke.ps1` does (or run
   it once and keep `%TEMP%\homedeck-custom-music`), set
   `HOMEDECK_STORES_FIXTURE_ONLY=1`, the `HOMEDECK_*_ROOT` variables and
   `HOMEDECK_MUSIC_ROOTS=<fixture>\Songs`.
3. Start HomeDeck. Invoke `library-open`, then `library-empty-rescan`. Wait
   until `library.json` lists 2 apps and `library-rescanning` is gone.

## Gates

- [ ] **Fresh default.** `custom-music-state` reads `file=none failed=false
      picker=closed`; `library.json` `audio` has no `customMusic` key.
- [ ] **Row present.** Invoke `settings-open`. `settings-custom-music`
      reads `Custom music: None`; the row shows "Custom music" / "None" in
      full at each client size.
- [ ] **Browser opens.** Invoke `settings-custom-music`: the browser panel is
      on screen inside the client area (screenshot), `custom-music-state`
      has `picker=roots … focus=Songs`, `settings-custom-music` is gone and
      `custom-music-select` / `custom-music-back` are present.
- [ ] **Folder.** Invoke `custom-music-select`: `picker=folder`, `focus=` the
      first audio file, `items=` the folder + audio files (no `notes.txt`).
      `{DOWN}` / `{UP}` move `focus=` by one row each.
- [ ] **Pick (audible).** Move to your `.mp3` and Invoke
      `custom-music-select`: the browser closes, Settings stays open,
      `Custom music: <name>`, `home-music-state` `pick=custom now=custom`,
      `failed=false`. You hear the song within about 2 s (short fade, no
      overlap).
- [ ] **Row in view after the pick (#124 C2 follow-up).** At 960×600 @144
      and 1280×800 @96, the Custom music row's UIA bounds, description
      included, are fully inside the Settings viewport after the browser
      closes.
- [ ] **Escape.** `{ESC}`: Settings closes; read UIA; the tab did not
      change; the song keeps playing.
- [ ] **Loop (optional).** Let the song end: it starts again (`now=custom`).
- [ ] **Restart.** Close and start HomeDeck: `pick=custom now=custom`, the
      same song is heard.
- [ ] **Missing file.** Close HomeDeck, rename the `.mp3`, start: the
      playlist plays, `custom-music-state` shows `failed=true`, no error
      dialog. Rename it back.
- [ ] **Back.** Settings → browser → Invoke `custom-music-back` from the
      starting places: the browser closes, Settings stays open.
- [ ] **Long list.** In a folder with 40+ files, `{DOWN}` 30 times: the
      selected row stays fully inside the panel (geometry vs the panel's
      top / bottom edges) at 960×600/150% (screenshot).
- [ ] **Remove.** Browser → `focus=remove` → Invoke `custom-music-select`:
      `Custom music: None`, `Home music: Shuffle`, the playlist plays,
      `library.json` has neither `customMusic` nor `homeTrack`.
- [ ] **Zero launches.** `launches.txt` does not exist or is empty, and the
      `native-trace-state` peer shows `dispatches=0` in every process.
- [ ] **Cleanup.** Restore the backed-up profile folder.

All gates above stay unrun until an authorized device pass.

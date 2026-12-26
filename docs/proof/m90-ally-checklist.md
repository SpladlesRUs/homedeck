# M90 Settings "Home music" — Ally X device checklist

Status: pending device qualification. Mac widget tests use synthetic records,
the fake platform adapter and a silent music player. Windows CI
(`tool/windows_home_music_smoke.ps1`) drives the same flow with keys and UIA
on a hosted runner that may have no audio device. Neither qualifies the Ally
X speakers, its UIA timing or what you actually hear.

## What changed

Settings has a new **Home music** row (right after "Menu music"), matching
iiSU's home music choice (Settings → Audio). It shows **Shuffle** (the
default: a random first track, then the playlist in order, as before) or one
of the ten track titles. A / Enter / a tap on the row picks the next one:
Shuffle → track 1 … track 10 → Shuffle. A picked track starts playing at
once and loops. The choice is saved in `library.json` (`"audio": {...,
"homeTrack": N}`; Shuffle writes no key) and the next start plays it instead
of a random track.

What does not change: picking never changes the tab or focus and never
launches anything. Menu music off, a paused Now playing tile, or a running
game (music ducked) keep the music silent; the pick plays when music comes
back. Settings still ignores Enter / A until a row is focused.

## UIA handles (native peers, x slots 210-211; 212-214 spare)

| AutomationId | Type | Shown | Name |
| --- | --- | --- | --- |
| `settings-home-music` | Button (Invoke) | while Settings is open | `Home music: Shuffle` / `Home music: <track title>` |
| `home-music-state` | Text | always on Home / Library (not during first-run setup) | `pick=<shuffle\|menu-01…menu-10> now=<menu-01…menu-10>` |

`pick=` is the saved choice and `now=` is the track loaded now. Invoke on
`settings-home-music` does exactly what A on the row does. `music-state`
(`playing=… volume=… ducked=…`) is unchanged.

Track titles in order: Cozy Console Menu, Cozy Console Menu (take 2), Cozy
Rainy Afternoon, Cozy Rainy Afternoon (take 2), Sunny Plaza Menu, Plaza
Morning, Browsing Menu, Cozy Menu Groove, Menu of Tomorrow, Save Game.

## Rules for this pass

- Keyboard + UIA only. No physical buttons, no controller, no mouse or touch
  on game tiles (a single click or tap on a Library game tile selects **and
  launches** it).
- Synthetic fixtures only: the CI Start Menu fixture (two `.lnk` shortcuts
  to a FocusCounter exe that appends a line to `launches.txt`). No real games
  and no real store libraries.
- **Never send Enter / A while a game tile is focused.** This checklist needs
  no launch; the launch counter must stay at 0 throughout.
- Read UIA (`home-music-state`, `settings-open`, `settings-home-music`)
  after **every** Escape before the next step.
- Text should never show an ellipsis unless it really overflows.

Record for each result: tested commit, `homedeck.exe` SHA256, device, client
size, DPI, system volume, and a screenshot. Client sizes: 1280×800 at 96 DPI,
1280×800 at 144 DPI (150%), and 960×600 at 144 DPI.

## Setup

1. Back up the profile folder `%APPDATA%\Horton Press\HomeDeck`, then delete
   it (a fresh profile).
2. Build the Start Menu fixture as `tool/windows_home_music_smoke.ps1` does
   (or run that script once and keep its `%TEMP%\homedeck-home-music`
   folder) and set `HOMEDECK_STORES_FIXTURE_ONLY=1` plus the
   `HOMEDECK_*_ROOT` variables to the fixture folders.
3. Start HomeDeck. Invoke `library-open`, then `library-empty-rescan`. Wait
   until `library.json` lists 2 apps and `library-rescanning` is gone.
   Music is audible at the default volume.

## Gates

- [ ] **Fresh default.** `home-music-state` reads `pick=shuffle now=menu-NN`
      (any NN). `library.json` `audio` has no `homeTrack` key.
- [ ] **Row present.** Invoke `settings-open`. `settings-home-music` appears
      with Name `Home music: Shuffle`. In the panel the row reads "Home
      music" with the value "Shuffle" in full at each client size.
- [ ] **Enter before focus does nothing.** With Settings just opened (no row
      focused), send `{ENTER}` once. `settings-home-music` still reads
      `Home music: Shuffle`; the launch counter is 0.
- [ ] **Pick a track.** Invoke `settings-home-music` twice (wait for each
      Name). Name `Home music: Cozy Console Menu (take 2)`,
      `home-music-state` reads `pick=menu-02 now=menu-02`, `library.json`
      has `"homeTrack": 1`, Settings stays open. You hear the music change
      within about 2 s (short fade, no gap longer than ~1 s, no overlap).
- [ ] **Keyboard route.** Send `{DOWN}` until the focus ring is on the Home
      music row (screenshot), then `{ENTER}`: the value goes to "Cozy Rainy
      Afternoon" and the music changes. No launch.
- [ ] **Longest title.** Press `{ENTER}` once more: "Cozy Rainy Afternoon
      (take 2)" shows in full (or ellipsized only if it truly overflows) at
      960×600/150% with no clipped panel edge (screenshot).
- [ ] **Escape.** Send `{ESC}`. Read UIA: `settings-home-music` is gone,
      `settings-open` is back, `home-music-state` still reads
      `pick=menu-04 now=menu-04`; the tab did not change.
- [ ] **Loop (optional, ~3 min).** Leave HomeDeck in front until the track
      ends: it starts again from the beginning (`now=` unchanged).
- [ ] **Restart plays the pick.** Close HomeDeck and start it again.
      `home-music-state` reads `pick=menu-04 now=menu-04` and the same track
      is heard.
- [ ] **Music off.** Settings → Menu music off (silence), then Invoke
      `settings-home-music`: `pick=menu-05`, still silent. Menu music on:
      "Sunny Plaza Menu" plays (`now=menu-05`).
- [ ] **Back to Shuffle.** Invoke `settings-home-music` until the Name is
      `Home music: Shuffle`. The music keeps playing (no restart);
      `library.json` has no `homeTrack` key. `{ESC}`, read UIA. Restart:
      `home-music-state` reads `pick=shuffle now=menu-NN`.
- [ ] **Zero launches.** `launches.txt` does not exist or is empty, and the
      `native-trace-state` peer shows `dispatches=0` in every process.
- [ ] **Cleanup.** Restore the backed-up profile folder.

All gates above stay unrun until an authorized device pass.

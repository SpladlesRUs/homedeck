# M98 Settings "Automatic artwork": Ally X device checklist

Status: waiting for a device pass. The Mac tests drive the downloader with a
fake client and a local `HttpServer` on 127.0.0.1, and the Settings rows
with a memory gamepad, keyboard events and the peers. Windows CI
(`tool/windows_autoart_smoke.ps1` with `tool/autoart_fake_server.ps1`)
drives the native peers against the local fake on a hosted runner. Neither
one proves the Ally X's screen, DPI, network stack or its own controller.

## What changed

Settings has an **Artwork** heading after Display and RetroAchievements:

- **Automatic artwork** (off by default): when on, and only if the user
  has saved a SteamGridDB API key in Manage Media (#97, Windows Credential
  Manager), HomeDeck asks the official SteamGridDB API v2 for the cover,
  hero and logo of Steam games by exact appid and fills *empty* slots
  only. It never replaces art the user chose (Manage Media, SteamGridDB
  picks, custom files) or a slot the user reset. No key: no request.
  Downloads are cached in `%APPDATA%\Horton Press\HomeDeck\art-auto` and
  used offline. The Steam CDN and libretro-thumbnails are not used.
- **Download missing artwork now**: asks again, including for art the
  server lacked last time. A one-line summary under it reports the last
  result.

Only "on" is saved (`autoArtwork: true` in `library.json`).

## UIA handles (native peers, x slots 260-262; 263-269 spare)

x 250-252 belong to M97 (RetroAchievements), 241-244 to M96.

| AutomationId | Type | Shown | Name |
| --- | --- | --- | --- |
| `autoart-state` | Text | always | `enabled=<yes\|no> queued=N fetched=N skipped_uncertain=N skipped_manual=N requests=N last=<idle\|running\|done\|offline\|rate_limited\|no_key\|key_rejected>` |
| `settings-autoart-toggle` | Button (Invoke) | while Settings is open | `Automatic artwork: On` / `Off` |
| `settings-autoart-run` | Button (Invoke) | while Settings is open | `Download missing artwork now: Off` / `Ready` / `Running` |

`autoart-state` never contains a URL, host, appid, title, path or key.

## Rules for this pass

- **No real provider requests and no real key.** Every "on" gate runs
  against the local fake: start `autoart_fake_server.ps1` on a free
  127.0.0.1 port and start HomeDeck with
  `HOMEDECK_AUTOART_BASE_URL=http://127.0.0.1:<port>`. HomeDeck ignores any
  other value. Write only the synthetic test key to
  `HortonPress/HomeDeck/SteamGridDB` (UTF-8 blob, as
  `windows_autoart_smoke.ps1` does), refuse to run if that target already
  holds a credential, and delete it at cleanup. Off gates need no fake.
- While the feature is off, check per process with
  `Get-NetTCPConnection -OwningProcess <pid>` that HomeDeck holds no
  connection to anything but loopback. Check the same while it is on
  against the fake.
- Navigate Settings rows by identity: Down one at a time, read the focused
  row name, stop at the target, cap 30 presses. Gate counts relative to
  the template run, not fixed counts from widget tests.
- Keyboard + UIA decide every gate. Physical controller input is not
  authorized: record-only, never decides pass or fail.
- **Never send Enter or A while a game tile is focused.** Do not click or
  tap game tiles. This pass expects 0 launches.
- Raw scan codes; read the focus before every key and UIA after every
  Escape.

Record for each result: tested commit, `homedeck.exe` SHA256, device,
client size, DPI and a screenshot. Client sizes: 1280×800 at 96 DPI and
960×600 at 144 DPI (150%).

## Notes for the Ally driver prompt (lessons from the #129 run)

- Focus guard on A (main before this PR): accept the top-level
  `FLUTTER_RUNNER_WIN32_WINDOW` only if A predates ec33824 (#129);
  otherwise the focused window must be `FLUTTERVIEW`.
- 144 DPI means a 1440×900 physical client (960×600 logical).
- Navigate Settings by identity, and gate counts relative to A, never
  fixed counts from widget tests. The Artwork rows sit after
  RetroAchievements, so A's row count is one section shorter.
- No extra guards around the M60 harness: run the four original M60 gates
  through the isolate wrapper unchanged.
- The Ally package waits for the owner's decision on the artwork sources
  (`docs/DECISIONS.md`, "M98 source terms review").

## Gates

- [ ] **Off, fresh.** `autoart-state` starts `enabled=no` with
      `requests=0`; no `autoArtwork` key; no `art-auto` folder; no
      non-loopback TCP for HomeDeck's process after a scan and 30 s idle.
- [ ] **Rows.** Settings → walk to "Automatic artwork" by identity. The
      whole row (title, description, switch) is inside the viewport.
      Enter turns it on; the row keeps its height and stays fully inside.
      Walk to "Download missing artwork now": fully inside before and after
      Enter, and after the summary line changes.
- [ ] **On against the fake.** The pass ends `last=done`; the fake log
      shows only `api …` / `cdn …` lines and never `cdn_auth`; cached files under
      `art-auto` are `.png` / `.miss` / `.source` only; a user cover placed
      beforehand (Manage Media or `art\games\<sha256(id)>\cover.png`) is
      unchanged by SHA256 and counted in `skipped_manual`.
- [ ] **Offline restart.** Stop the fake, restart: `requests=0`,
      `queued=0`, the cached art is drawn (screenshot).
- [ ] **Off again.** Toggle off: key gone, `enabled=no`, tiles back to
      their previous art; restart with the fake running: 0 fake requests,
      no non-loopback TCP.
- [ ] **record-only: controller.** Toggle with the Ally's D-pad and A.
- [ ] **Zero launches.** `native-trace-state` shows `dispatches=0` in every
      process.
- [ ] **Cleanup.** Restore the backed-up profile.

None of the gates above has been run yet. Each one waits for a device pass.

# M97 Optional RetroAchievements sign-in: Ally X device checklist

Status: waiting for a device pass. The Mac tests drive the row, the sign-in
sheet and the service through a fake client. Windows CI
(`tool/windows_retro_smoke.ps1`) drives the native peers and the runner
typing hook against a local fake server (`tool/retro_fake_server.ps1`,
127.0.0.1 only). It checks the Credential Manager entry with `cmdkey` and
that HomeDeck holds no remote TCP connection while signed out. Neither one
proves the Ally X's screen, DPI or network stack.

## Hard rules for this pass

- **No real RetroAchievements account, key or request.** Every gate uses
  the signed-out path or the local fake (`HOMEDECK_RA_BASE_URL` =
  `http://127.0.0.1:<port>`; HomeDeck accepts only a loopback origin
  there). Never type a real user name or Web API key. Never sign in to
  retroachievements.org.
- While signed out, verify that HomeDeck opens **no connection to
  retroachievements.org** (no non-loopback TCP connection owned by
  `homedeck.exe`; `retro-state` `requests=0`; the fake's log unchanged).
  Do not resolve or contact retroachievements.org yourself.
- Never log, print or screenshot a Name containing the synthetic user name
  or key outside the sheet itself; `retro-state` never carries either.

## What changed

Settings has a **RetroAchievements** section after Display: "Optional, off
by default. Shows RetroAchievements progress for ROM games. Needs a network
connection while signed in; HomeDeck works offline without it." It shows
`Not signed in` / `Signed in as <name>` and one button.

- **Sign in** opens a sheet over Settings with a user name field, a Web API
  key field (dots) and the on-screen keyboard (Shift, ⌫, Clear, field
  switch, Next / Sign in). D-pad moves, A presses, B / Esc cancels; a
  keyboard types into the active field.
- **Sign out** asks for a second press (red, "Press again to sign out"),
  then deletes the Credential Manager entry
  `HortonPress/HomeDeck/RetroAchievements` and the cache folder
  `%APPDATA%\Horton Press\HomeDeck\retroachievements`.
- Signed in: a ROM game matched by RetroAchievements hash shows a
  "RetroAchievements" line on its detail page and a row on the Trophies tab.

## UIA handles (native peers, x slots 250-252; 253-259 spare)

| AutomationId | Type | Shown | Name |
| --- | --- | --- | --- |
| `retro-state` | Text | always | `signed_in=<yes\|no> busy=<yes\|no> requests=<n> last=<none\|ok\|bad_key\|rate_limited\|offline\|timeout\|server\|store_failed\|wipe_failed\|signed_out> matched=<n> sheet=<open\|closed> armed=<yes\|no>[ field=<user\|key> user_len=<n> key_len=<n> kb=<r>,<c> shift=<on\|off>]` |
| `settings-retro-signin` | Button (Invoke) | Settings open, signed out | `Sign in to RetroAchievements`; with the sheet open `Submit RetroAchievements sign-in` (moves to the key field while it is empty, else signs in) |
| `settings-retro-signout` | Button (Invoke) | Settings open, signed in | `Sign out of RetroAchievements`; armed `Confirm sign out of RetroAchievements` |

## Setup

1. Back up `%APPDATA%\Horton Press\HomeDeck`, then delete it.
2. `cmdkey /list:HortonPress/HomeDeck/RetroAchievements` shows no entry.
3. Synthetic fixture library with one synthetic `.gb` ROM (the package's
   fixture; no real game).
4. Start the local fake from the package
   (`retro_fake_server.ps1 -Port <p> -RomHash <md5 of the fixture> -Log
   <run folder>\fake.log`) and start HomeDeck with `HOMEDECK_RA_BASE_URL`
   set to `http://127.0.0.1:<p>`.

## Gates

- [ ] **Signed out = offline.** `retro-state` `signed_in=no requests=0`.
      Open Trophies (`c`), then Settings and close it. The fake log stays
      empty, `requests=0`, and `Get-NetTCPConnection -OwningProcess`
      (HomeDeck) lists no non-loopback connection. No cache folder.
- [ ] **Row in view.** Walk to the RetroAchievements button with raw Down
      scan codes (focus read before each): the whole section (heading,
      description, status, button) is inside the Settings viewport at
      1280×800 @96 and 960×600 @144.
- [ ] **Bad key (fake).** Invoke `settings-retro-signin`; type
      `FakeUser01`; Invoke again (key field); type
      `WrongKey0WrongKey0WrongKey0Wrong`; Invoke. `last=bad_key`, still
      signed out, sheet open with the reason, `key_len=0`, no credential.
- [ ] **Sign in (fake).** Type `SynthKey0SynthKey0SynthKey0Synth`; Invoke.
      `signed_in=yes`, sheet closed, `Signed in as FakeUser01`, the
      credential exists (`cmdkey /list`), focus on the button (now Sign
      out), section inside the viewport.
- [ ] **Trophies / detail (fake).** Esc; Trophies: `matched=1`, a
      "Synthetic Quest · RetroAchievements" row, "First Synthetic Step"
      under Recent unlocks. The fake log has one hash-list, one completion
      and one recent read; leaving and reopening the tab adds none.
- [ ] **Restart.** `signed_in=yes`, `requests=0` until Trophies is opened.
- [ ] **Sign out.** Invoke `settings-retro-signout`: `armed=yes`, still
      signed in. Invoke again: `signed_in=no last=signed_out`; no
      credential; no cache folder; section inside the viewport.
- [ ] **Signed out again.** Restart: `requests=0`, no remote TCP connection
      after Trophies and Settings.
- [ ] **No secrets on disk.** No file under the profile folder or the scan
      trace contains `FakeUser01` or the synthetic key.
- [ ] **record-only: controller.** D-pad / A on the sheet keyboard. Not run
      unless the owner's physical-controller pass is authorized.
- [ ] **Zero launches.** `native-trace-state` `dispatches=0` in every
      process.
- [ ] **Cleanup.** Stop the fake; `cmdkey /delete:HortonPress/HomeDeck/RetroAchievements`
      if it still exists; restore the backed-up profile.

None of the gates above has been run yet. Each one waits for a device pass.

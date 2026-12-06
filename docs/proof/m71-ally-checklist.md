# M71 Ally X checklist: Appearance panels take effect (iiSU parity gap 6)

Tip under test: the M71 PR head. Record the full SHA and the EXE SHA256 in
the report. Before this change every Appearance panel stored a preference
and nothing changed on screen. Now theme, font, glass blur, selection
gradient, background opacity, dynamic borders and platform icons apply live,
persist in `library.json` and survive relaunch. Layout stays Standard
(Carousel / XMB read "Coming soon"). See `docs/DECISIONS.md` ("M71-core").

Everything below is automatable: UIA Invoke / Find, SendKeys through the
runner's bare-key hook (arrows, Enter, Esc, letters), screenshots and
WM_NULL probes. No physical controller presses.

## Peers

| AutomationId | Kind | Effect on Invoke |
| --- | --- | --- |
| `appearance-state` | Text | Name `accent=#RRGGBB font=<system\|cal-sans\|rounded> blur=<0\|6\|10\|16> gradient=<sweep\|gradient\|solid> bgopacity=<0\|25\|50\|75\|100> borders=<on\|off> icons=<on\|off> preset=<id> bg=#RRGGBB text=#RRGGBB ring=<#RRGGBB\|theme>` |
| `appearance-accent-next` | Button | next theme preset (homedeck → sunset → forest → sakura → mono → homedeck) |
| `appearance-blur-next` | Button | blur Off → 6 → 10 → 16 → Off (`blur=0` is off) |
| `appearance-bgopacity-next` | Button | 0 → 25 → 50 → 75 → 100 → 0 |
| `appearance-gradient-next` | Button | sweep → gradient → solid → sweep |
| `appearance-font-next` | Button | system → cal-sans → rounded → system |
| `appearance-borders-toggle` | Button | dynamic borders on / off |
| `appearance-icons-toggle` | Button | platform badges on / off |
| `appearance-reset` | Button | every appearance setting back to its default |

The peers are always present while Home is mounted (not during first-run
setup). Read `appearance-state` with a fresh `FindFirst` on every poll.
`ring=` is `theme` unless dynamic borders are on and the focused game's art
colour has been sampled.

Defaults: `accent=#7AE7FF font=system blur=10 gradient=sweep bgopacity=25
borders=off icons=on preset=homedeck bg=#0E141E text=#F4F7FB`.

**Responsiveness probe** (same as M63): a background runspace calls
`SendMessageTimeout(hwnd, WM_NULL, 0, 0, SMTO_ABORTIFHUNG, 1000, &r)` every
250ms for the whole run. A probe that returns 0 is **hung**. Report probes,
hung, max latency and the slow (≥100ms) list.

## Setup

1. Back up the real profile: stop HomeDeck and rename
   `%APPDATA%\Horton Press\HomeDeck` to `HomeDeck.m71-backup`. Restore it in
   a `finally` at the end, even on failure.
2. Launch `homedeck.exe --skip-first-run` (or `HOMEDECK_SKIP_FIRST_RUN=1`)
   on the fresh profile. Wait for `library-open` and `appearance-state`.
3. Focus HomeDeck and SendKeys `s` (Steam), wait until the `library.json`
   app count is stable for 5s, then `p` (Start Menu) and wait the same way.
   Record the app count (the real library, 55+ games expected).
4. Pin 3 Steam games with art to Home (Library folder → focus → `h`), so
   Home shows covers and a hero.

## PASS gates (all required)

For every change below: screenshot **before** and **after** (2s after the
Name changes), name them `m71_<gate>_before.png` / `_after.png`, and report
the Name before and after. A gate passes when the Name changes as listed
within **2s** of the Invoke and the screenshot visibly changes in the
listed place.

1. **Defaults.** On Home with a pinned game focused, `appearance-state`
   matches the defaults above. No "is a stub" text in any Appearance panel:
   Start → Customize Home → open each Appearance row, screenshot it, `{ESC}`.
2. **Accent.** Invoke `appearance-accent-next`. Name: `accent=#FF9E5E
   preset=sunset`. Screenshot: the focus ring, dock indicator and Library
   folder accents turn orange.
3. **Font.** Invoke `appearance-font-next` twice. Name: `font=cal-sans`
   then `font=rounded`. Screenshot: clock, tile titles and dock labels
   change typeface.
4. **Glass blur.** Invoke `appearance-blur-next`. Name `blur=16`.
   Open Settings (`settings-open`) and screenshot: the sheet's background
   is blurred more strongly than at 10. `{ESC}`. Invoke again: `blur=0`.
   Open Settings and screenshot: no blur (solid tinted fill). `{ESC}`.
   Invoke twice more: `blur=6`, `blur=10`.
5. **Selection gradient.** Invoke `appearance-gradient-next`: `gradient=
   gradient` (ring is a static two-colour gradient), then `gradient=solid`
   (a single-colour ring), then `gradient=sweep` (the rotating ring).
6. **Background opacity.** Invoke `appearance-bgopacity-next` until
   `bgopacity=100`, screenshot at each step: the hero backdrop gets darker
   each step and is near black at 100. One more Invoke: `bgopacity=0` (art
   at full strength).
7. **Dynamic borders.** Invoke `appearance-borders-toggle`: `borders=on`.
   With a game with art focused, within **2s** `ring=#RRGGBB` (not
   `theme`). `{RIGHT}` to a game with differently coloured art: `ring=`
   changes. Screenshot both: the focus ring colour follows the cover.
8. **Platform icons.** Invoke `appearance-icons-toggle`: `icons=off`;
   screenshot: the STEAM / PC badges on the tiles are gone. Invoke again:
   `icons=on`, badges back.
9. **Theme editor with keys.** Start → Customize Home → Theme editor.
   `{DOWN}` then `{ENTER}`: `preset=` changes exactly once (read again
   after 1.5s; one Enter reaches Dart up to three times and must act once).
   `{DOWN}` to Accent, `{RIGHT}`: `accent=` changes and `preset=custom`.
   `{ESC}` closes the panel, focus is back on the same tile (`game-art-state`
   names it), and `{ENTER}` on the tile still launches only after the panel
   is closed.
10. **Layout.** Start → Customize Home → Layout selection. Carousel and XMB
    read "Coming soon"; `{DOWN}` `{ENTER}` on them changes nothing
    (`library.json` `layoutSelection` stays `standard`).
11. **Persistence.** Set: accent-next ×1, font-next ×1, blur-next ×1
    (`blur=16`), gradient-next ×1, bgopacity-next ×1, borders-toggle (on),
    icons-toggle (off). Record the Name. Check `library.json` has
    `appearance.preset`, `appearance.blurStrength`, `glassBlur`,
    `fontSelection`, `backgroundOpacity`, `dynamicBorders`,
    `darkModePlatformIcons` matching. Stop HomeDeck and relaunch with
    `--skip-first-run`. PASS: within 15s the Name matches the recorded one
    (ignore `ring=`). Screenshot after relaunch matches the look before.
    Then Invoke `appearance-reset`: Name equals the defaults and
    `library.json` agrees. Screenshot.
12. **Performance with blur and dynamic borders on.** Invoke
    `appearance-blur-next` until `blur=16` and turn borders on. Open the
    largest Library folder and D-pad `{DOWN}` through every page and back
    `{UP}` (as in `tool/windows_appearance_smoke.ps1`), then `{RIGHT}` ×20.
    For each key measure ms from SendKeys until `game-art-state` Name
    changes. PASS: **hung = 0**, p50 and max latency within 20% of the same
    walk with `appearance-reset` defaults (run it too and report both), and
    no move above 500ms. Repeat on Home across all pins. Restore defaults
    with `appearance-reset` afterwards.
13. **Readable overlays.** For each preset (`appearance-accent-next` ×5
    cycles HomeDeck, Sunset, Forest, Sakura, Mono), open Settings
    (`settings-open`), screenshot, `{ESC}`; also open the tile menu, Recents,
    Search, a game detail page and one Appearance panel at the default
    preset. PASS: every label is clearly readable against its panel (no
    light-on-light or dark-on-dark text).

CI (`tool/windows_appearance_smoke.ps1`) runs gates 2, 4 (blur=16), 6
(bgopacity=50), 7, 11 and 12 on a 56-game Steam fixture with art on every
push; screenshots are in the `smoke-appearance` artifact.

## Regression gates (must still pass, all with the bypass)

### M60 four gates (run twice)

Run the M60 empty-rescan harness twice in a row with `--skip-first-run`.
For each run:

1. `INVOKED_VIA=library-empty-rescan` (AutomationId Invoke).
2. `sawBusy=True` (`library-rescanning` seen during Invoke).
3. `library.json` has apps within **90s** of Invoke with `path=rescan`.
4. No `library-rescanning` at cold empty rest or in the post-run dump.

Report the populate ms and the breadcrumb tail
(`%TEMP%\homedeck-m60-ally-breadcrumb.txt`, from the run's last
`kick_session_begin`).

### M61 gates 1–3 and 6

Per `docs/proof/m61-ally-checklist.md`:

1. Cold `a`: a window titled exactly `Open` appears within 8s, and Esc
   closes it.
2. `a` after Esc: Open appears within 8s.
3. `a` after the scans and the pin (`spotcheck_a`): Open appears within 8s.
6. The UI thread is not spinning between gates (WM_NULL answers,
   < 1000ms CPU per 2s sample).

### M62 autostart on and off (leave off)

Invoke `settings-open`, Toggle `settings-autostart` on: the Run value
`HomeDeck` equals `"<exe>" --autostart`. Toggle it off: the Run value is
gone. **Leave it off.**

### M63 no hung probes

Probe during bare `p` and during the empty-rescan Rescan all. PASS:
**hung = 0** for both. Report `scan_end` lines from
`%TEMP%\homedeck-m63-scan-trace.txt`.

### M64 paging

Per `docs/proof/m64-ally-checklist.md` gates 1, 2, 4 (SendKeys / Invoke
only), 5 and 6.

### M65 art

Per `docs/proof/m65-ally-checklist.md` gates 1, 1b, 3 and 7.

### M68 detail open / back

**Steam preflight first:** run `start steam://rungameid/<appid>` directly
(outside HomeDeck) for the game used below and confirm it starts, then
close it. If Steam refuses, restart the Steam client and retry before
testing HomeDeck.

Per `docs/proof/m68-ally-checklist.md` gates 1, 3 and 4: `game-detail-open`
→ state reads the game, `game-detail-back` restores `library-folder-page`;
`-` opens, `{ENTER}` on Pin flips `pinned=` exactly once, `{ESC}` closes.
Then gate 5 with Enter (Play): the page closes and only that game launches.
Repeat once with dynamic borders on and `blur=16`.

### M69 short

Per `docs/proof/m69-ally-checklist.md` gate 1 and gate 5's no re-show:
fresh profile with no bypass → `setup-state` `step=welcome`, and
`appearance-state` is absent while setup is up. Invoke `setup-skip` →
`library-open` and `appearance-state` appear with the defaults. Relaunch:
no setup after 5s.

## Report

For each gate, report PASS or FAIL and include every `appearance-state`
Name read with timings, the before/after screenshots, the `library.json`
appearance keys before and after relaunch, focus-move latency (p50 / max,
defaults vs blur + borders), probe stats for the whole run (hung must be 0),
the M60 populate ms / sawBusy / path / breadcrumb tails, M61 Open timings,
M62 Run-value reads, M63 probe stats and scan trace, M64 page Names, M65
`game-art-state` Names, the M68 preflight result and detail Names, the M69
reads, and confirmation that the real profile and Run value were restored.

Do not merge.

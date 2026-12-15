# M81-core Ally X checklist: first-run look & layout and ROM folder steps

Tip under test: the M81-core PR head. Record the full SHA and the EXE
SHA256 in the report. Before this change first-run setup was welcome →
stores → scan → pins → start at sign-in. Now it is welcome → **look**
(theme preset and Home layout, live preview) → stores → **ROM folder**
(optional, controller folder browser, ROM count) → scan (ROM folder
included) → pins → start at sign-in → Home. See `docs/DECISIONS.md`
("M81-core") and, for the steps that did not change,
`docs/proof/m69-ally-checklist.md`.

Everything below is automatable: UIA Invoke / Find, SendKeys through the
runner's bare-key hook (Enter, arrows, Esc), screenshots and WM_NULL
probes. Physical controller presses (D-pad, A / B / Start) are optional
extras; widget tests cover them.

## Bypass (read first)

Every harness that starts from a deleted AppData, **including the M60
empty-rescan harness and the regression runs below**, must launch HomeDeck
with `--skip-first-run` or `HOMEDECK_SKIP_FIRST_RUN=1`. Only the setup gates
(1–7) run without it. The bypass is unchanged by M81.

## Peers

| AutomationId | Kind | x slot | Shown |
| --- | --- | --- | --- |
| `setup-state` | Text | 20 | while setup is up. Name `step=<welcome\|look\|stores\|rom\|scan\|pins\|autostart> stores=<n> pins=<n> theme=<id> layout=<id> roms=<n\|?> rom=<path\|none>` (`rom` is last; paths may contain spaces; `roms=?` while counting) |
| `setup-back` / `-skip` / `-next` | Button | 21–23 | as M69 (Back not on welcome; none during scan) |
| `setup-theme-next` | Button | 150 | `look` step: next theme preset (HomeDeck → Sunset → Forest → Sakura → Mono) |
| `setup-layout-next` | Button | 151 | `look` step: next layout (Standard → Carousel → XMB) |
| `setup-rom-yes` | Button | 152 | `rom` step (browser closed): open the folder browser |
| `setup-rom-no` | Button | 153 | `rom` step (browser closed): skip ROMs |
| `setup-rom-browse` | Text | 154 | browser open. Name `busy=<0\|1> items=<n> path=<roots\|path> focus=<use\|up\|none\|path>` |
| `setup-rom-down` | Button | 155 | browser open: focus the next row |
| `setup-rom-open` | Button | 156 | browser open: open the focused folder |
| `setup-rom-up` | Button | 157 | browser open: parent folder (from a drive / starting place: the list; from the list: close) |
| `setup-rom-use` | Button | 158 | browser open: use the folder on screen |

Keys: on `look`, `{UP}` from Next reaches the rows, `{LEFT}` / `{RIGHT}`
change the focused row, `{ENTER}` steps it forward. On `rom`, `{UP}` reaches
No / Yes (and "Windows folder dialog…"); `{ENTER}` on Yes opens the browser,
where `{UP}`/`{DOWN}` move, `{ENTER}` opens a folder (or uses / goes up on
those rows) and `{ESC}` goes up. **Every step opens with Next focused**
(since the 3c33064 re-smoke: Stores, Pins and Autostart too), so `{ENTER}`
repeatedly keeps the defaults; `{UP}` reaches a step's rows.

`HOMEDECK_ROM_BROWSE_ROOTS` (`;`-separated) puts extra folders first in the
browser's starting list; use it to reach a fixture ROM folder quickly.
`HOMEDECK_ROM_ROOT` must be **unset** for gates 4–6 (it overrides the saved
folder for scans).

**Responsiveness probe** (as M63): a background runspace calls
`SendMessageTimeout(hwnd, WM_NULL, 0, 0, SMTO_ABORTIFHUNG, 1000, &r)` every
250ms for the whole run. Report probes, hung, max latency and the slow
(≥100ms) list. **hung must be 0.**

## Profile safety

As M69: stop HomeDeck, rename `%APPDATA%\Horton Press\HomeDeck` to
`HomeDeck.m81-backup`, record the Run value, and in a `finally` stop
HomeDeck, delete the test profile, rename the backup back and restore the
Run value exactly. Leave autostart off.

Make a fixture ROM folder, e.g. `%TEMP%\m81-roms\Roms` with `GBA\A.gba`,
`GBA\B.gba`, `PS2\C.iso` and a `readme.txt` (3 ROMs), and set
`HOMEDECK_ROM_BROWSE_ROOTS=%TEMP%\m81-roms` for the setup launches.

## PASS gates (all required, setup gates without the bypass, real stores)

1. **Fresh profile → welcome.** `setup-state` within 30s:
   `step=welcome stores=<n> pins=0 theme=homedeck layout=standard roms=0
   rom=none`. No Home / Settings / empty-rescan peers. Screenshot
   `m81_welcome.png`.
2. **Look defaults.** Invoke `setup-next` → `step=look … theme=homedeck
   layout=standard`. `setup-theme-next` / `setup-layout-next` present,
   `setup-rom-*` absent. Screenshot `m81_look.png`.
3. **Look change and preview.** `{UP}` then `{RIGHT}` → `theme=sunset`; the
   whole setup screen turns Sunset (screenshot `m81_look_sunset.png`;
   backdrop and focus ring colours change within one frame). `{DOWN}`
   `{RIGHT}` → `layout=carousel`, the sketch shows one row with a big
   centre tile. Also Invoke `setup-theme-next` x5 (a full cycle back to
   Sunset: record each Name). `library.json` still has the
   old `appearance.preset` / `layoutSelection` (not saved yet). `{ESC}` →
   welcome; `setup-next` → `look` with the same picks. Invoke `setup-next`
   → `step=stores`, and `library.json` now has `appearance.preset` =
   `sunset`, the Sunset `accent` / `background` / `text` and
   `layoutSelection` = `carousel`. Record ms from Invoke to `step=stores`.
4. **Stores, then ROM folder default.** On `stores` record `stores=<n>`
   (as M69 gate 2; `{ESC}` now goes back to `look`). Invoke `setup-next` →
   `step=rom … roms=0 rom=none`; the Next button reads "Scan" if any store
   is ticked. Screenshot `m81_rom.png`.
5. **ROM browser.** Invoke `setup-rom-yes`: `setup-rom-browse` reads
   `busy=0 items=<k> path=roots focus=<…\m81-roms>`; the list shows the
   fixture root, every drive and home / Documents / Downloads. Screenshot.
   Invoke `setup-rom-open` → `path=…\m81-roms`; `setup-rom-down` until
   `focus=…\Roms`; `setup-rom-open` → `path=…\Roms items=2`. Invoke
   `setup-rom-up` → back to `…\m81-roms`, `setup-rom-up` again → `roots`,
   then open the way back. Also once with keys only: `{UP}`/`{DOWN}`,
   `{ENTER}`, `{ESC}`. Invoke `setup-rom-use`: the browser peers go away,
   `setup-state` ends `roms=3 rom=…\Roms` and `stores=<n+1>`; the screen
   says "3 ROM files found in …". Record the ms from `-use` to `roms=3`
   (count is off-thread; must be < 2s for this fixture). Also open `C:\`
   and a big folder (e.g. `C:\Windows`): the list fills without a hung
   probe.
6. **Scan includes ROMs, Home, persistence.** Invoke `setup-next` →
   `step=scan` → `step=pins` with no input, hung = 0. `library.json`:
   `romRoot` = the fixture `Roms`, 3 apps with `"kind":"emulated"`. Pin 2
   games (`{ENTER}`, `{RIGHT}`, `{ENTER}`), `setup-next` (autostart left
   off), `setup-next` (Finish). Home opens in **Carousel**
   (`home-layout-state` `^layout=carousel `) in Sunset colours; screenshot
   `m81_home.png`. Open Start → Customize → Theme editor: Sunset is ticked;
   Layout selection: Carousel ticked; Settings shows the ROM folder path.
   Relaunch: no setup, still Carousel / Sunset / same `romRoot`.
7. **Run setup again and Skip.** Settings → `settings-run-setup` →
   welcome; `setup-next` → `step=look … theme=sunset layout=carousel …
   rom=…\Roms` (the saved values). `setup-back` → welcome. `setup-skip` →
   Home with pins, theme, layout and ROM folder unchanged. Then a second
   re-run: on `look` step the theme to Forest (`setup-theme-next`) and
   Invoke `setup-skip` from `look`: Home is still **Sunset** (Skip before
   Next does not save). Relaunch: no setup.
8. **No-ROM path.** Fresh profile again (no bypass): `setup-next` through
   welcome, look, stores; on `rom` Invoke `setup-rom-no` and `setup-next`:
   `library.json` has no `romRoot`, no emulated apps. Also press
   `{ENTER}` repeatedly from welcome to Finish once: every default kept
   (HomeDeck theme, Standard, no ROM folder, no pins, autostart off).

## Regression gates (must still pass, all with the bypass)

### M60 four gates (empty-rescan populate), run twice

Run the M60 empty-rescan harness unchanged (preserve-sawBusy, fresh empty
profile, **`--skip-first-run`**), twice:

1. `INVOKED_VIA=library-empty-rescan` (AutomationId Invoke, not Name
   fallback).
2. `library_rescan_busy_chrome`: `sawBusy=True` during Invoke
   (`library-rescanning` / Name `Rescanning libraries...`).
3. Populate within 90s of Invoke without the Epic fallback (`path=rescan`).
4. No `library-rescanning` / `HomeDeckLibraryRescanningUiaPeer` at cold
   Empty, at empty rest, or in the post-smoke dump. Also no `setup-*` peer
   at any point, and `setup.json` absent afterwards.

Record Invoke entry / return and the first busy observation on one clock
with a concurrent observer; do not weaken or substitute these gates.

### M72 launch off the UI thread

Per `docs/proof/m72-ally-checklist.md` gates 1 (tile Enter), 2 (Enter
twice: one dispatch) and 4 (Recents drawer), each with 0 probe timeouts.

### M75 layouts

Per `docs/proof/m75-ally-checklist.md` gates 1–10 (switch with the
`appearance-layout-*` peers, D-pad, launch, relaunch keeps the layout),
starting from the Carousel layout setup saved in gate 6 above, then once
more from a `--skip-first-run` profile (Standard default).

### M69 skip / relaunch

Per `docs/proof/m69-ally-checklist.md` gates 1 and 5 with the new step
order: a fresh profile shows setup; `setup-skip` from welcome lands on Home
with nothing written but `setup.json` (`completed:true`); relaunch shows no
setup; `--skip-first-run` on a fresh profile goes straight to the empty
Home with no `setup.json`.

## Re-smoke after 3c33064 (the three fixes)

- **Gate 8 again.** From a fresh profile press only `{ENTER}` (and once
  only A on the controller): Stores keeps the detected ticks (Epic not
  ticked), Pins ends with `pins=0`, Autostart stays Off, Finish lands on
  Home. Then on Stores `{UP}` `{ENTER}` does toggle Epic, on Pins `{UP}`
  `{ENTER}` pins the first game, on Autostart `{UP}` `{ENTER}` turns it On.
- **Folder dialog.** On the ROM step `{UP}{DOWN}{DOWN}{ENTER}` (or A on
  "Choose with the Windows folder dialog…"): the Select Folder dialog shows
  its contents within 2s (record ms; it must not stay blank), the arrows
  and Tab move inside it, `{ESC}` closes it and setup is still on
  `step=rom` (no Back to Stores). Open it again and pick the fixture Roms
  folder with Enter: `roms=<n>` shows. Controller presses while it is open
  do nothing in setup. Repeat once from Settings → Choose ROM folder. hung
  = 0 for the HomeDeck window throughout.
- **Extensions.** A folder with `.nes`, `.sfc`, `.gba` and a `.cue` with two
  `.bin` tracks counts 4 and the scan adds 4 games.

## What to watch

- **Enter triple-delivery on the new rows.** One `{ENTER}` on a look row or
  ROM row must change it exactly once (theme steps one preset; a folder
  opens once, not twice). Report any press that skips a preset / folder.
- **Live preview cost.** Holding `{RIGHT}` on the theme row repaints the
  whole setup screen; report any hung probe or a slow frame (≥100ms).
- **Browser IO.** Drive listing and opening big folders run off the UI
  isolate; a disconnected network drive or an empty card-reader letter may
  be slow to list — report how long `busy=1` lasts and that probes stay
  unhung. The ROM count of a huge folder is capped at 20000.
- **Windows folder dialog row.** Opening it with the controller then
  cancelling must return to setup with focus on the row and the gamepad
  still working (the dialog is modal and keyboard/mouse only). After it
  closes, bare keys (arrows, Esc, `s`, `a`) must work again in HomeDeck
  (the runner's modal gate is cleared).
- **Carousel after setup.** Home opens in Carousel with the first pin
  reachable; the empty Home (no pins) still shows its call to action.

## Report

For each gate: PASS / FAIL, the `setup-state` / `setup-rom-browse` Names
read (before / after each action, with timings), `library.json`
(`appearance`, `layoutSelection`, `romRoot`, emulated app count, `home`)
before / after, probe stats and screenshots. Add the M60 gate lines for
both runs, the regression results and the harness JSON / log paths.

Do not merge.

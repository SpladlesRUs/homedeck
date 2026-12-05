# M61-core Ally X checklist: bare A opens Open again

Tip under test: the M61-core PR head (record the full SHA and EXE SHA256 in
the report). This slice adds no new controls and no new AutomationIds. It
fixes the runner so bare **A** (and the rest of the WH_KEYBOARD_LL bare-key
path) works again after M60. See `docs/DECISIONS.md`, section "Ally M61-core
Bare A opens Open again".

Drive keys with `WScript.Shell.SendKeys` while HomeDeck is the foreground
window (same as the existing harness `Send-KeysSafe`). "Open window" means a
visible top-level window whose title is exactly `Open` (`EnumWindows` +
`GetWindowText`, class `#32770` not required), which is what
`Find-OpenDialog` already checks.

Unless a gate says otherwise, start from a fresh profile: delete
`%AppData%\Horton Press\HomeDeck\` and `%TEMP%\homedeck-m60-ally-breadcrumb.txt`,
then launch `homedeck.exe` and wait for the window titled `HomeDeck`.

## PASS gates (all required)

1. **Cold A.** About 10s after launch, with zero Home pins and zero Library
   records, SendKeys `a`. An Open window must appear within **8s**.
   SendKeys `{ESC}` to it; it must close within 5s. `library.json` `apps`
   stays empty after the cancel.
2. **A after Esc.** SendKeys `{ESC}`, wait 300ms, then SendKeys `a`. Open
   appears within **8s**. Cancel with `{ESC}`.
3. **A after scans and pin (exact `spotcheck_a` path).** Run the existing
   spot-check sequence: `s p r e g u o n w` (each after `{ESC}`, 4s apart),
   then Library → By app → open a folder → `{RIGHT}` → `h` (pin). Then
   `{ESC}`, wait 300ms, SendKeys `a`. Open appears within **8s**
   (`spotcheck_a` = PASS, "Open dialog appeared").
4. **A after the M60 empty-rescan flow.** Fresh profile, Library tab, Empty
   Library. Invoke AutomationId `library-empty-rescan` (InvokePattern), then
   wait for the populate to finish (Library non-empty, `library-rescanning`
   gone). Then wait **130s** so the post-Invoke drain window (120s) has
   expired, SendKeys `{ESC}` and `a`. Open appears within **8s**. Also
   record a second try made **during** the window (within 60s of the
   Invoke). That one must also show Open within 8s; report it separately.
5. **Add lands a tile.** In any Open from gates 1–4 (or a fresh one), type
   `C:\Windows\System32\notepad.exe` in the File name box and press Enter.
   Within **5s** `library.json` `apps` gains a record whose target is that
   path, and `home.slots` contains its id (Manual Add pins to Home).
6. **UI thread not spinning.** Between gates, the HomeDeck window thread
   (`GetWindowThreadProcessId(hwnd)`) must answer
   `SendMessageTimeout(WM_NULL, SMTO_ABORTIFHUNG, 2000ms)`, and that thread
   must use less than 1000ms CPU over a 2s sample (settle up to 30s).
   (`main` @ `723aa66` was hung right after `a`.) Total process CPU may stay
   high for a while after an Open dialog closes because the shell's
   file-dialog worker threads keep running. That is not a FAIL.

## M60 gates must still pass (no regression)

Run the M60 empty-rescan harness unchanged (preserve-sawBusy):

- `INVOKED_VIA=library-empty-rescan` (AutomationId Invoke, not Name
  fallback).
- `library_rescan_busy_chrome`: `sawBusy=True` during Invoke
  (`library-rescanning` / Name `Rescanning libraries...`).
- Populate within 90s of Invoke without the Epic fallback (`path=rescan`).
- No `library-rescanning` / `HomeDeckLibraryRescanningUiaPeer` at cold
  Empty, at empty rest, or in the post-smoke dump.

## Spot checks (earlier features)

- **Empty-rescan populate:** covered by the M60 gates above. Also note the
  time from Invoke to non-empty `apps` (FIX11 PASS was about 5s,
  `path=rescan`).
- **Library:** dock Library (`tab-allApps` / Name `Library`) shows
  `library-folders`. A opens a folder, B returns to the folder grid. Empty
  Library shows `library-empty`, `library-empty-cta` (Add game sheet) and
  `library-empty-rescan`.
- **Home pinning:** with Library records and zero Home pins,
  `library-pin-home-cta` (or bare `h` on a focused game) pins it and lands
  on Home with the new tile focused (`home_after_pin_land`). Empty Home
  shows `home-empty` / `home-empty-cta`, and Open Library goes to the
  Library tab. Bare Delete on a focused Home pin unpins it (slots go down
  by 1).
- **Bare keys that share the hook:** `p` adds apps (`spotcheck_p`), `c`
  goes to Achievements, `d` opens Recents, `y` opens Global Search,
  `OEM_PLUS` opens the menu, `OEM_MINUS` opens Details, Esc dismisses, and
  F11 changes window chrome (`spotcheck_f11`).
- Elevated AsHotplugCtrl foreground steals count as owner-side BLOCKED,
  not a product FAIL.

## Report

PASS or FAIL per gate with timings (ms to Open), the CPU/hung samples, the
M60 gate lines, and the harness JSON/log paths. Do not merge.

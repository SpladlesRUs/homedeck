# M62-core Ally X checklist: start HomeDeck at sign-in

Tip under test: the M62-core PR head (record the full SHA and EXE SHA256 in
the report). This slice adds Settings → **Start HomeDeck at sign-in** and two
native UIA AutomationIds: `settings-open` and `settings-autostart`. See
`docs/DECISIONS.md`, section "M62-core Start HomeDeck at sign-in".

Run key: `HKCU\Software\Microsoft\Windows\CurrentVersion\Run`, value name
`HomeDeck`. Expected value with the toggle on: the full path of the
`homedeck.exe` under test in double quotes, then ` --autostart`, e.g.
`"C:\HomeDeck\homedeck.exe" --autostart`. Read it with
`Get-ItemProperty HKCU:\Software\Microsoft\Windows\CurrentVersion\Run -Name HomeDeck`.

Unless a gate says otherwise, start from a fresh profile: delete
`%AppData%\Horton Press\HomeDeck\` and `%TEMP%\homedeck-m60-ally-breadcrumb.txt`,
remove any existing `HomeDeck` Run value, then launch `homedeck.exe` (no
arguments) and wait for the window titled `HomeDeck`.

## PASS gates (all required)

1. **Find the toggle via UIA.** Find AutomationId `settings-open`
   (Descendants of the HomeDeck window, InvokePattern) and Invoke it.
   Within **15s** AutomationId `settings-autostart` is findable (Name
   `Start HomeDeck at sign-in`, ControlType CheckBox, TogglePattern) and its
   ToggleState is `Off`. No `HomeDeck` Run value exists yet.
2. **Toggle on.** `TogglePattern.Toggle()` on `settings-autostart`. Within
   **10s** the Run value exists and equals the quoted exe path plus
   `--autostart`; ToggleState reads `On`; `library.json`
   `window.startAtSignIn` is `true`.
3. **Toggle off.** Toggle again. Within **10s** the Run value is gone;
   ToggleState reads `Off`; `window.startAtSignIn` is `false`.
4. **Path re-sync (redeploy).** Toggle on again, close HomeDeck, set the Run
   value to `"C:\old-homedeck\homedeck.exe" --autostart`, relaunch (no
   arguments). Within **30s** the Run value is back to the current exe path
   plus `--autostart`.
5. **Flagged launch lands on Home, foreground.** Close HomeDeck. From the
   desktop (no other app focused), run `homedeck.exe --autostart` without any
   harness focus calls. Within **15s** HomeDeck's window is the foreground
   window and covers the monitor (fullscreen), Settings is closed
   (`settings-open` findable, `settings-autostart` not), and the Home tab is
   showing. 4s later it is still foreground. If another app was focused
   before the launch, HomeDeck must not steal focus from it (note only).
6. **Clean up.** Toggle off (or delete the Run value) so the Ally does not
   keep autostarting unless the owner wants it.

The CI step `tool/windows_autostart_smoke.ps1` runs gates 1–5 on every push.

## Optional (owner-side)

An actual sign-out / sign-in with the toggle on: HomeDeck opens fullscreen on
Home and takes focus once the desktop appears. This is optional. The Run key
value plus the flagged launch above are the automated proof.

## Regression gates (must still pass)

### M60 four gates (empty-rescan populate)

Run the M60 empty-rescan harness unchanged (preserve-sawBusy):

- `INVOKED_VIA=library-empty-rescan` (AutomationId Invoke, not Name
  fallback).
- `library_rescan_busy_chrome`: `sawBusy=True` during Invoke
  (`library-rescanning` / Name `Rescanning libraries...`).
- Populate within 90s of Invoke without the Epic fallback (`path=rescan`).
- No `library-rescanning` / `HomeDeckLibraryRescanningUiaPeer` at cold
  Empty, at empty rest, or in the post-smoke dump.

### M61 A / Open gates

Per `docs/proof/m61-ally-checklist.md`: cold `a` → window titled exactly
`Open` within 8s; `a` after Esc; `a` after the scans + pin (`spotcheck_a`);
`a` after the M60 populate (and again 130s later); Add lands a tile; the UI
thread is not spinning between gates.

## Report

PASS or FAIL per gate with timings, the Run value read at gates 2–4, the
foreground window at gate 5, the M60 gate lines, the M61 Open timings, and
the harness JSON/log paths. Do not merge.

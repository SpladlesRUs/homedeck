# M77 Ally checklist — per-game Manage Media

Coordinator runs this on the frozen PR tip; do not merge first. Back up and
restore the real profile in a finally block. Keep focus on HomeDeck and test
games. Never sleep the Ally or turn its display off; power tests use only
HOMEDECK_POWER_TEST. Leave autostart off and verify the Run key is unchanged.
Only owner-authorized HomeDeckTest fixture files may be cleaned up; restore
the original AppData files byte-identically.

## Media gates

1. Import an Epic title with no artwork, a Steam game with cached artwork,
   and a local/ROM title. Pin the Epic title. From its tile press View / `-`,
   D-pad to Manage Media, A. Screenshot the four slots and source labels;
   `media-state` names the correct game id, slot and `ui=panel`.
2. Choose cover: A opens the thumbnail browser. D-pad walks all four
   columns and scrolls beyond the first page; A opens subfolders. LB/RB
   switches Pictures / Downloads / recent folders without changing tabs.
   B cancels to the panel and preserves the previous artwork.
3. Select a valid cover, hero, transparent logo and icon. Each confirmation
   reports `<slot> updated.` and `source=override`; no `launch_dispatch`
   occurs. Detail displays the logo and hero; the Home/Library tile shows
   the cover. Check Jump back in, Recents and Search after launching once;
   all show the new art. If Carousel/XMB has merged, check those layouts too.
4. Replace the cover using the same filename and extension with visibly
   different pixels. Every surface refreshes immediately without restart.
   `game-art-state` retains `art=custom hero=yes source=override game=...`.
   Capture settled actual A/B pixels and previews on the media panel, Home,
   Library, detail, Search, Recents and Jump back in. Verify the replacement
   is visibly correct on each surface; UIA Names and file hashes alone do
   not pass this gate.
5. Choose an 8192-pixel PNG while a WM_NULL probe runs at 100 ms intervals
   (2 s timeout). Navigate before/after import; 0 hung probes. Check a
   corrupt PNG, empty/unreadable folder and B cancellation: clear feedback,
   no lost prior override, no stuck busy state, no launch.
6. Reset only hero on Steam: cached Steam hero returns, custom cover stays.
   Reset all four: defaults/source labels return. For Epic the generated
   tile/icon fallback returns. Restart with an override still present and
   confirm persistence; enter the browser and confirm recent folders persist.
7. Open Manage Media from the Library `+` menu on a game. B returns to that
   same tile/page. At Library root the help explains how to select a game.
   Invoke all eight choose/reset peers and confirm the same behavior as A.

## Required regressions

- Run M60 empty-rescan twice with fresh empty profiles and preserve-sawBusy:
  `INVOKED_VIA=library-empty-rescan` by AutomationId; `sawBusy=True` during
  Invoke; population <=90 s with `path=rescan` and no Epic fallback; no
  `library-rescanning` / `HomeDeckLibraryRescanningUiaPeer` at cold Empty,
  empty rest or post-smoke dump. Do not weaken or substitute these gates.
  Record Invoke entry/return and first busy observation on the same clock
  using a concurrent observer. Post-return observations do not establish
  the required in-flight gate; preserve failed timing evidence honestly.
- M72: tile Enter, rapid double Enter and Recents launch each dispatch once
  per confirm, with 0 hung probes; scans remain responsive.
- M68: View / `-` opens the correct game; B restores the same tile/page;
  Play, Pin and Remove still work without duplicate launches.
  On an owned local fixture, open Remove by pointer, capture the settled
  correct confirmation, then send exactly one guarded Enter. Verify the
  record is durably absent and zero games launched. Also check cancel,
  controller-opened confirmation, and rejection of the opening Enter echo.
  Separately remove a page-2 game using Delete: its next neighbor must be
  focused on the same page; removing the last game selects the prior game.
  If the last page disappears, focus the prior surviving game on its page.
  Check persistence through relaunch before any scan can reimport the game.
- M73: Library tile menu `+`, D-pad to Add to collection, Enter opens the
  picker; choose a collection and verify membership, rename/remove paths.
- M76: Jump back in order, A launch, B return to same tile and View detail.
  Settings and Clear Recents still update it live.

## Report

Record frozen full SHA, PASS/FAIL per gate, UIA Names before/after each edit,
WM_NULL probe totals/timeouts, new launch trace lines, screenshots and log
paths. Include both M60 runs. Do not merge.

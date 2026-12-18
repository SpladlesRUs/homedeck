# M87 Ally X checklist: collections as Search results, store / platform filters

Tip under test: the M87 PR head. Record the full SHA and the EXE SHA256 in
the report. New: Global Search (Y) lists collections as results (box art,
name, "Collection · N games"). A opens the collection's Library folder,
and B returns to Search with the same query, filter and focused row.
A filter row narrows Search to one store (Steam, Epic, GOG, Xbox, …) or ROM
console. Use LB / RB with the keyboard hidden, or D-pad Up from the first
row to reach the chips. B clears the filter in one press. The filter lasts
for this run of HomeDeck, not across restarts. See `docs/DECISIONS.md`
("M87").

Coordinator runs this on the frozen PR tip. Do not merge first.

## Rules

- **Fresh profile, bypass.** Stop HomeDeck, rename
  `%APPDATA%\Horton Press\HomeDeck` to `HomeDeck.m87-backup`, and in a
  `finally` stop HomeDeck, delete the test profile and rename the backup
  back. Every launch of the fresh profile uses `--skip-first-run` (or
  `HOMEDECK_SKIP_FIRST_RUN=1`). Leave autostart off and check that the Run
  key is unchanged.
- Rescan all (or bare `s`) imports the real library: Steam, Epic, Xbox and
  GOG as installed, plus ROMs if a ROM folder is set.
- Keep focus on HomeDeck and test games, never on Windows admin tools.
  Never sleep the Ally or turn its display off.
- Everything is automatable: UIA Invoke / Find, SendKeys through the
  runner's bare-key hook (letters, arrows, Enter, Esc, Backspace, `y`),
  screenshots and WM_NULL probes. Physical controller presses (A / B / X /
  Y, LB / RB, D-pad) are optional extras. Widget tests cover them.
- **Responsiveness probe**, the whole run: `SendMessageTimeout(hwnd,
  WM_NULL, 0, 0, SMTO_ABORTIFHUNG, 1000, &r)` every 250 ms. Report probes,
  hung, max latency and the slow (≥100 ms) list. **hung must be 0.**
- Count launches with `launch_dispatch ` lines in
  `%TEMP%\homedeck-m63-scan-trace.txt`. M87 trace lines:
  `search_filter_set kind=<store|platform> label=<l> results=<n>`,
  `search_filter_clear`, `search_collection_open id=<id> games=<n>` and
  `search_collection_back query=<q>`.

## Peers

`search-state` (Text, x 51) keeps its M70 / M80 Name. M87 appends
` filter=<label>` only while a filter is set, and ` chip=<label|All>` only
while the chip row has the D-pad:

```
query=<q> results=<n> focused=<title> keyboard=<on|off>[ key=<k>] recent=<n> mode=<recent|results>[ filter=<label>][ chip=<label>]
```

| AutomationId | Kind | x slot | Shown | Effect |
| --- | --- | --- | --- | --- |
| `search-filter-next` | Button | 144 | Search open, the library has filters | Next filter (wraps through All) |
| `search-filter-previous` | Button | 145 | same | Previous filter |
| `search-filter-clear` | Button | 146 | a filter is set | Clears it |

147-149 are spare. M70 (50-56) and M80 (140-143) peers are unchanged.

## PASS gates

1. **Collections are results.** Make two collections with the M73 peers
   (`collection-add` / `collection-new` on a focused Library game). One
   should have a distinctive name, such as "Couch Co-op" with two games,
   and one should share a word with a game title. Bare `y`, type part of
   each name, a typo (`cuoch`) and the initials (`cc`). The collection
   appears with "Collection · N games" and the first game's box art, and
   is ranked like any title: an exact or prefix match for a game stays
   above a fuzzy collection hit. Screenshot one.
2. **A opens, B returns.** Open Search from a Home tile, type a query that
   lists a collection and a few games, and move `focused=` onto the
   collection with `{DOWN}`. `{ENTER}` (or `search-result-activate`):
   `search-state` disappears, `library-folder-page` reads `<collection>:
   page 1 of …`, one `search_collection_open`, **0 `launch_dispatch`**.
   `{ESC}`: query, filter, focused collection/result, keyboard visibility
   and key/chip focus return exactly, with one `search_collection_back`.
   Check history independently: M80 intentionally records the query on
   collection open, so `recent=0` becoming `recent=1` is expected when the
   added history entry is that query. Do not require the whole Name to
   remain byte-identical across that intentional recent-count change.
   Second `{ESC}` closes Search: the same Home tile is focused. Repeat
   from inside a Library folder: Search returns over that folder, then
   closing Search lands on the same tile. `{ENTER}` on a game inside the
   collection launches it once, and B after the return is still back to
   Search.
3. **Leaving the collection drops Search.** Open a collection from Search,
   then switch tabs (bare PageDown twice, or the dock). Go back to the
   Library and open the same collection by hand. `{ESC}` there goes to the
   Library root, not to Search.
4. **Store filter with the peers.** In Search with an empty query,
   `search-filter-next` repeatedly: the labels go in store order (Steam,
   GOG, Epic, …, Other / Standalone) then ROM consoles. Only stores and
   consoles with games appear. After the last one comes All (no
   `filter=`). For Steam, `results=` equals the Steam folder's game count
   (`library-folder-page` in store mode) and `mode=results`, not the
   recent list. Type a query: only that store's games match. Screenshot
   the header pill.
5. **Chip row with keys.** Keyboard hidden (`{ESC}` once after `y`):
   `{UP}` from the first row gives `chip=All` (Search's own focus ring on
   the chip; screenshot). `{RIGHT}` / `{LEFT}` move along the chips, and
   the row scrolls to keep the focused chip visible on a big library.
   `{ENTER}` picks one (`filter=<it> chip=<it>`, no launch). `{DOWN}` goes
   back to the first result.
6. **One press clears.** With a filter set and the D-pad on the results,
   one `{ESC}` clears it (`search_filter_clear`, Search stays open, the
   recent list comes back if the query is empty). The next `{ESC}` closes.
   `search-filter-clear` and the pill tap also clear in one press.
7. **Session, not restart.** Set Steam, `{ENTER}` a Steam game (launches
   once). After the return, bare `y`: `filter=Steam` is still set. Kill
   and relaunch HomeDeck (`--skip-first-run`): `y` shows no filter.
8. **Typing unchanged.** With a filter set: bare letters through the hook,
   the on-screen keyboard (D-pad + Enter), Backspace and a dead key
   (`´` + `e` → `é`) all type. The recent list (last 8) shows when the
   query is empty and no filter is set.
9. **No image burst.** On the full library, cycle the filter quickly with
   `search-filter-next` ×20 and scroll the results with `{DOWN}` ×40.
   No crash, no `amdxx64.dll` Application Error 1000 in the event log,
   0 hung probes. Result rows decode covers through the same bounded
   `artImage()` path as Library tiles (M84).

### Collection regression cases

- **Nonfirst Home origin and delayed focus.** Pin at least two synthetic games,
  focus app-2, then Y → type `arcade` → B → A opens Arcade Picks/app-1.
  Start → Rename collection → append `z` → Start saves. First B restores
  `arcade`, Arcade Picksz, keyboard off and the expected history insertion;
  second B must restore app-2 model selection, actual focus and native launch
  mirror after settling. A deliberately dispatches only app-2's fake target.
  Repeat cancelled naming and Manage Media/Back, retain/deliver old Home and
  Library focus callbacks, and verify fresh current Home focus still works.
  A missing/unpinned origin must choose neutral non-launching focus and clear
  the native mirror. `test/ui/search_home_origin_focus_test.dart` covers these
  paths with zero navigation dispatches. Ordinary Mac widget timing is a
  passing baseline control; retained Home callbacks reproduce the device-like
  wrong-selection counterexample. Native UIA timing/device clearance remains
  separate and must not be inferred from callback injection.
- **Fresh visit versus a held Search (synthetic handler seam).** After a
  Search-opened collection, invoke the current folder-open handler for another
  collection and then create/rename an unrelated collection, both before and
  after redraw. The new folder/game focus must stay coherent and B must not
  restore the old Search. `test/ui/search_collection_visit_context_test.dart`
  also covers the ordinary B/B/tab/root controller route with zero launches.
  The root grid is absent in an interior; no ordinary direct-interior folder
  switch or native/device reproduction is claimed by the injected handler case.
- **Store-event rename seam (synthetic control).** While Search is held by
  its visited collection, rename that collection through the real store event
  path without the naming sheet. Its open label must follow the stable ID and
  B must restore Search from Home/root/interior origins, including renamed-away
  matches and old-title reuse. `test/ui/search_collection_store_event_test.dart`
  covers this controlled seam, deletion/replacement and zero navigation launches;
  it is not a claim of an additional ordinary UI or native device reproduction.
- **Rename plus local cover edit after the #97 refresh (pending device
  validation).** From Home, a root collection tile and an unrelated
  collection interior, open a collection through Search, rename it, then
  use Start → Manage Media to choose a generated local cover. B must close
  media onto the same selected game, then restore Search with the current
  collection label and cover, and finally return to the original focused
  tile/interior. Repeat with cancelled name/browser edits and a rename that
  leaves the query; A with no match launches nothing. Use only synthetic
  fixture records and local images, with zero credential or HTTP access.
  The external Mac combination fixture exercises these nine routes; it
  does not replace physical controller/native timing validation.
- **Library-root collection origin (pending device validation).** Focus a
  collection tile at Library root, open Search with Y, find and open that
  collection, then save a rename through Start and the name keyboard. B
  returns the same Search; the next B closes onto the current renamed tile
  at root, with its focus ring visible. A deliberately opens that renamed
  folder and dispatches no game. Repeat no-edit and cancelled-name controls,
  and with Search visiting a different collection from the focused origin.
  Rename or delete the origin while away, including reuse of its old title
  by a different collection ID: return must follow the surviving ID or focus
  a safe current root tile, never select the replacement by its old title.
  Check the page containing the current tile if ordering changed while away.
  `test/ui/search_root_collection_return_test.dart` covers controller Search,
  naming, Back and deliberate A routes with zero fake launches. Its injected
  alphabetically sorted store forces rename moves across pages in both
  directions; normal production collection order remains unchanged. These
  Mac widget checks do not qualify native controller/device timing.
- **Rename while Search is held (pending device validation).** With only
  disposable fixture records, open Search from Home and again from inside a
  different Library collection. Search for `arcade`, open Arcade Picks,
  rename it to Arcade Picks Z using Start and the name keyboard, then B.
  The same Search query, All filter, keyboard/key/chip focus and selected
  collection return, displaying its new label. Closing Search restores the
  original Home tile or Library folder and game. Repeat without editing and
  with a cancelled name edit. All routes dispatch zero launches.
- Rename the visited collection to Z instead: B restores Search with the
  original query and no stale collection result. With another matching
  result, selection safely falls back to its first row; with none, A does
  nothing. Delete the visited collection through its menu: the held Search
  returns immediately with the deleted result removed. Also remove it while
  held and then press B. Recreating its old name must not restore selection
  onto the replacement ID. Retain query, result identity/label, origin and
  zero-launch evidence. Permanent Mac widget controls are in
  `test/ui/offline_collection_rename_test.dart` and
  `test/core/search_collection_reindex_test.dart`; they inject gamepad events
  into production handlers with fake targets and do not qualify native
  controller timing. This follow-up has not been run on a device.
- From a focused Home game, search for an **empty** collection and open
  it. After waiting at least 600 ms, press A again: no game launches and
  `launch_dispatch` stays unchanged. B restores the same query and focused
  collection; the next B closes Search onto the original Home tile.
- Search for a collection containing two games with distinct covers,
  open it and remove its first game from the collection (not the Library).
  B restores the same query and focused collection, now showing
  `Collection · 1 game` and the remaining game's cover. No game launches.
  Apply a store filter to the restored query and clear it: results still
  use the updated membership and cover. Collections appear only under
  All; selecting a store or platform excludes collection results.
- **Shared-game focus lifetime (Search origin).** With disposable fixture
  games First Pilot and Shared Pilot, create Alpha and Beta with both
  games in the same order. Open Alpha on First Pilot and retain/queue the
  Shared Pilot accessibility-focus notification. Search for Beta, open
  it, then B back to held Search and B back to Alpha. Deliver the old
  notification after this round trip: selection must remain First Pilot,
  with no launch until a deliberate A, which dispatches First Pilot once.
  Run the same route without a delayed notification (First Pilot once),
  then with a fresh Shared Pilot focus notification (Shared Pilot once).
  Use harmless fixture counters for any authorized device execution, not
  real games or credentials. Widget proof uses FakePlatformAdapter and
  nonexistent executable paths in
  `test/ui/search_collection_focus_lifetime_test.dart`; it does not prove
  native UIA delivery timing. Retain before/after focus, query and folder
  state, dispatch counts and fixture target evidence. See also
  `docs/proof/library-focus-checklist.md` for Library Back/page checks.
- **Same-frame close/reopen and page round trips.** With harmless fixture
  targets, retain a game accessibility-focus callback, then close and
  reopen the same folder before a redraw. Deliver the old callback before
  or after the redraw: the reopened first selection must survive and a
  deliberate A dispatches it once. The no-callback control does the same;
  a fresh callback may intentionally select and launch the other fixture.
  Repeat the old-callback check across a page-away/page-back pair before
  redraw. The committed widget cases in `test/ui/library_paging_test.dart`
  simulate this ordering with fake adapters; native delivery timing needs
  a separately authorized device timing fixture. Preserve the existing
  probe, crash and evidence requirements for any such device run.

## Regression gates (must still pass, all with the bypass)

Include the no-poll native navigation controls in the Library focus
checklist: UIA Back immediately followed by Enter must reopen Native with
zero launches; Next/Enter from 01 launches only 10, Down/Enter only 04,
repeated Down/Down/Enter only 07 and boundary Up/Enter only 01. Record
`focus_navigation`, pending-confirm and mirror/peer traces with all 14
counter deltas. Keep the existing delayed and UIA Back/Open cases too.
The Mac actual-method contract deterministically checks pre-activation,
pre-acknowledgement and pending Escape ordering without any real launch.

### M60 four gates (empty-rescan populate), run twice

Run the M60 empty-rescan harness unchanged (preserve-sawBusy, fresh empty
profile, `--skip-first-run`), twice:

1. `INVOKED_VIA=library-empty-rescan` (AutomationId Invoke).
2. `library_rescan_busy_chrome`: the original harness reports `sawBusy=True`.
3. Populate within 90 s of Invoke without the Epic fallback
   (`path=rescan`).
4. No `library-rescanning` / `HomeDeckLibraryRescanningUiaPeer` at cold
   Empty, at empty rest, or in the post-smoke dump. Also no `search-filter-*`
   peer at cold Empty or at empty rest (Search is closed).

Do not weaken or substitute these gates. M87 adds nothing to the scan
path. Do not add a concurrent-observation or first-busy-before-Invoke-return
requirement; use the original unchanged M60 harness and its four outputs.

### M80 Search

Run `tool/windows_search_smoke.ps1 -Layouts` unchanged. Every check
passes, and in particular the `search-state` Names it expects (with no
filter, the M80 Name is byte-for-byte the same). LB / RB with the keyboard
up still move the results.

### M78 gates 15 and 16 (return refresh)

Per `docs/proof/m78-ally-checklist.md` (and as updated by M85): each
launch gets one `achievements_await_return`, `achievements_game_front`
naming the game's exe (never steam.exe / steamwebhelper.exe), then exactly
one `achievements_return` and `achievements_refresh why=resume`. Include a
launch from a filtered Search (gate 7 above).

### M83 notifications

Per `docs/proof/m83-ally-checklist.md`, gates 1 (quiet on empty, then
games-added after the M60 rescan), 2 (opening reads all, A opens the
folder), 7 (D-pad / X / Clear all), 8 (persistence across a relaunch) and
9 (never during a game).

### Settings over Library

After a synthetic fixture session ends, restore HomeDeck and open Settings from
the focused Library game. Receive Down while resumed, then a desktop
inactive/resumed transition before raw Enter (also numpad/runner controls) and
before the first Settings frame. Exactly one selected action must run, with no
extra launch; clearing Recents must persist to disk and an independent restart.
Repeat ordinary keyboard, cancel/reopen, rapid queued close/reopen and mixed
runner/raw echoes, including native Down/Enter delivered in one batch with rows
already built. No selection, held-key repeats or background/unproven input may
clear or replay later. Flutter can be inactive between HomeDeck-owned windows;
that route requires a fresh foreground ownership check for each queued action,
without treating hidden/paused/detached or failed/unknown checks as foreground.
Late replies cannot act after closing/reopening or a lifecycle change.
Include inactive → resumed → inactive and inactive → hidden → inactive while a
proof is pending, plus stale queued actions before the first drain. Returning to
the same enum value must not revive input; fresh actions in the new interval
must work without waiting for the old reply. Retain an accepted active Down
across transient inactive/resumed focus followed by a fresh Enter, but discard
old activations and directions interrupted by hidden/paused/detached states.
Text entry, nested dialogs and modified Enter shortcuts retain their own input.
Keep the app-2 Home/Search
return and all prior collection controls. `settings_resume_input_test.dart`
qualifies these synthetic lifecycle/input contracts only; this scoped fix does
not establish the cause of the Windows Borderless/retained-Recents screenshot.
Native/device timing and the unchanged Recents smoke remain separate checks.

Run `tool/windows_settings_transition_stress.ps1` unchanged (Settings
opened from a focused Library folder game and from Home, open / close
×20 each). Settings opens and closes every time, and
`settings-clear-recents` is findable whenever Settings is open. The folder
and the focused game survive each close, with 0 UIA COM errors and 0 hung
probes.

## Report

For each gate: PASS / FAIL, the `search-state` Names before and after each
step (with timings), the `search_filter_*` / `search_collection_*` /
`launch_dispatch` trace lines, probe stats, screenshots and log paths. Add
the M60 gate lines for both runs and the regression results.

Do not merge.

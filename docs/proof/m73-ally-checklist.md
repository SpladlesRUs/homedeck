# M73-core Ally X checklist: Collections (iiSU parity gap 8)

## December 2026 text scaling follow-up (pending Ally validation)

The picker already reveals selection on navigation and window resize. This
follow-up also reveals it when system text scaling changes while open, without
a selection or window-size change. The new widget regression on main `6dd8b9e`
failed: row 12 ended at y=930 outside the viewport ending at y=704 after a
100% → 150% text scale change. Device checks below are unrun.

- [ ] Record PR head SHA, EXE SHA256, Windows display and text scale settings.
  Seed at least 13 named collections and one harmless game in an isolated profile.
- [ ] At 1280×800, open the game's Details with the bare minus key or UIA,
  invoke `collection-add`, and use bare Down keys to reach the last collection.
  Record the selected row's UIA BoundingRectangle and the picker scroll viewport;
  require the entire row rectangle inside it. Do not compare painted focus pixels.
- [ ] Keep the picker open and increase Windows Accessibility text size from
  100% to 150%, apply, then return focus to HomeDeck. If Windows delivers text
  scaling live, require the selected row's full geometry to remain in the viewport
  without a navigation key. Record whether the text scaler actually changed;
  an unchanged scaler does not qualify this gate. Restore the original text size.
- [ ] Reverse Up/Down, resize to 960×600 logical at 150% display scaling, and
  repeat the geometry check. A toggles membership only in the named selected
  collection; B cancels and restores the game tile. A on that tile still launches
  in one tap. Use a harmless launch target and record the launch count.
- [ ] Physical controller checks remain owner-skipped; these keyboard/UIA gates
  do not qualify physical buttons. No PageDown dock route or SendKeys Ctrl+comma
  is required for this slice.

Automated coverage: `test/ui/collection_picker_viewport_test.dart` (text scaling,
navigation, reversals, resize, membership, cancel, New collection), plus Collections,
Home collections, layout collections and offline rename suites.

Tip under test: the M73-core PR head. Record the full SHA and the EXE SHA256
in the report. Before this change there were no named collections: the Home
menu's "New Collection" only added an empty Home page. Now a game's detail
page has "Add to collection", which opens a picker (New collection, then
every collection). New collections are named on the M70 on-screen keyboard
(or keep the default "Collection 1" with one A). Each collection is its own
Library folder after the store / console folders, with its games' box art
on the tile. The Start / `+` tile menu now walks its rows on the D-pad
(no row selected on open, so A does nothing until Up / Down picks one), so
"Add to collection" works from any tile with the controller alone. Inside
a collection, A launches through the same path, `-` opens the detail page,
B returns to the same tile and Delete asks "Remove from collection?" (A
removes, B keeps). `-` on a collection folder at the Library root renames or
deletes it. Collections persist in `collections.json`. The Home row is now
"New Home page". Pinning a collection to Home is not in this change. See
`docs/parity-gap.md` (gap 8) and `docs/DECISIONS.md` ("M73-core").

Everything below is automatable: UIA Invoke / Find, SendKeys through the
runner's bare-key hook, screenshots, and WM_NULL probes. Physical
controller presses are out of scope.

## Peers

Native runner peers (x slots 70–78). Find them with `TreeScope.Descendants`
under the HomeDeck window, with a fresh `FindFirst` on each poll.

| AutomationId | Type | Visible when | Name / Invoke |
| --- | --- | --- | --- |
| `collections-state` | Text | The library is non-empty, no scan is running and `collections.json` has been read | `count=<n> names="<a>"\|"<b>" focused="<name>" items=<k> ui=<mode>[ <detail>]` |
| `collection-add` | Button | A game is focused (Home or a folder) and nothing is open, or a detail page is open | Opens Add to collection for that game |
| `collection-new` | Button | Nothing is open, or the picker is open | From the picker: New collection for the picked game. Otherwise a new empty collection. Both open the name keyboard |
| `collection-confirm` | Button | A collection sheet is open | Picker: the selected row. Options: the selected row. Name: save. Delete: confirm |
| `collection-cancel` | Button | A collection sheet is open | Same as B |
| `collection-rename` / `collection-delete` | Button | A collection folder is focused at the Library root, or a collection is open, and nothing is open on top | Opens the name keyboard / the delete confirm |
| `collection-remove` | Button | A game is focused inside a collection | Opens the remove confirm (same as Delete) |
| `tile-menu-state` | Text | The tile menu is open | `row=<menu-id\|none> index=<i> rows=<n>` (the id is the row's AutomationId) |

**All `collection-*` peers and `collections-state` are hidden while
Settings, the tile menu, Search or any other overlay is open**, except the
game detail page and the collection sheets themselves (Add to collection
works from there). They come back when the overlay closes.

**Names are always double-quoted.** A collection name can never contain
`"` or `|` (the store drops both), so parse names with `"([^"]*)"`:
`names=` lists them in creation order joined with `|` (empty with no
collections), `focused="<name>"` (`focused=""` when none). `ui` is `none`,
`picker row=<new|"name">`, `options row=<rename|delete>`,
`name key=<k> text="<t>"`, `delete name="<n>"` or
`remove from="<collection>" game="<game>"` (the game name is last and may
contain a quote: take everything up to the final `"`). `focused` / `items`
are the collection focused at the Library root or open (`""` / 0
otherwise). Example: `count=2 names="Racing"|"Collection 1"
focused="Racing" items=2 ui=none`.

Keys while a collection sheet is open (runner hook): `{ENTER}` is one
confirm per press (consumed). `{UP}` / `{DOWN}` move the picker / options
row, arrows move the keyboard cursor. `{ESC}` is B. While the name
keyboard is open, bare letters, digits, space and `{BACKSPACE}` type into
the name (they do **not** scan, add or remove). The keyboard cursor starts
on Done (`key=done`), so `{ENTER}` at once saves the shown name. `=` / `+`
(Start) also saves.

Picker rows: row 0 is New collection, then the collections in creation
order. A check mark means the game is already in it, and A opens the
remove confirm.

### Controller picker viewport

Use a synthetic game and at least twelve distinctly named collections with
long labels. Record the tested SHA, Windows display scaling and screenshots.
Repeat at **1280×800 physical pixels, 150% scaling**, then at 100%:

1. From the focused Library game, View / `-` opens Details; Right twice,
   A / Enter opens Add to collection. New collection must be fully visible.
2. Down through every row, including rows 9, 10 and the last collection.
   The selected row must stay inside **all four edges** of the scrolling
   list, above its footer. Extra Down at the last row must not change target.
3. Rapidly reverse Up / Down, then return to the first row. There must be
   one visible selection and no delayed jump to an earlier selection.
   With a later row selected, resize to 1600×900 and back to 1280×800;
   the same selected collection must remain fully visible.
4. B cancels without changing membership; B from Details returns focus to
   the original game. Reopen the picker: New collection is selected and
   visible. A opens naming; save once and verify exactly the new collection
   contains the game. Separately pick the last existing collection and verify
   that exact membership after reopening (other collections stay unchanged).
5. Require **zero new launch dispatches / fixture launches** throughout.

The widget regressions use synthetic targets and simulated device pixel
ratios; they do not replace this Windows / physical-controller acceptance.

Tile menu keys: `=` opens it (`tile-menu-state` `row=none index=-1`).
`{DOWN}` from none selects the first row and `{UP}` from none the last;
they stop at the ends. `{ENTER}` runs the selected row once and does
nothing with `row=none`. `{ESC}` closes it.

**Responsiveness probe** (same as M63): a background runspace calls
`SendMessageTimeout(hwnd, WM_NULL, 0, 0, SMTO_ABORTIFHUNG, 1000, &r)` every
250ms for the whole run. Report probes, hung, max latency and the slow
(≥100ms) list.

## Setup

1. Steam installed with at least three installed games (G1, G2, G3). Record
   the Steam path and the appids.
2. Back up the real profile: stop HomeDeck and rename
   `%APPDATA%\Horton Press\HomeDeck` to `HomeDeck.m73-backup`. Restore it
   in a `finally` at the end (and before the M69 "real profile" gate).
3. Launch `homedeck.exe --skip-first-run` (or set
   `HOMEDECK_SKIP_FIRST_RUN=1`). PASS precondition on the empty Home: no
   `collections-state` and no `collections.json`.
4. Focus HomeDeck and SendKeys `s` (Steam), wait until the `library.json`
   apps count is stable for 5s. Record the app count N. PASS:
   `collections-state` reads `count=0 names= focused="" items=0 ui=none`
   within 5s, and `collections.json` still does not exist.

## PASS gates (all required)

**Steam preflight (before gate 4).** Start `steam://rungameid/<G1 appid>`
directly (`Start-Process`), confirm the game process starts, close it, and
bring HomeDeck back. If Steam does not launch it outside HomeDeck, restart
the Steam client and repeat. A failed preflight blocks gate 4 (owner-side),
it is not a HomeDeck FAIL.

1. **New collection from the picker, typed name.** Invoke `library-open`,
   open the Steam folder (`library-folder-open`), read `library-folder-page`
   (focused G1). Invoke `collection-add`. PASS within **1s**:
   `ui=picker row=new`, `collection-confirm` visible. Invoke
   `collection-new`: `ui=name key=done text=""`. Screenshot
   `m73_keyboard.png` (keyboard drawn, Save on the Done key, "Collection 1"
   greyed as the placeholder). SendKeys `r a c i n g` (300ms gaps). PASS:
   Name ends `text="Racing"`; the app count is still N, no scan ran, no
   `Open` dialog. `{ENTER}`. PASS within **1s**: `count=1 names="Racing"`,
   `ui=none`, `collection-confirm` hidden, `library-folder-page` unchanged
   (still focused G1), and nothing launched.
2. **Default name from the detail page.** `{RIGHT}` to G2, bare `-`
   (`game-detail-state` starts `game=<G2>`), `{RIGHT}` `{RIGHT}` `{ENTER}`.
   PASS: `ui=picker row=new`. Screenshot `m73_picker.png` (the picker over
   the detail page). `{ENTER}` (A on New collection): `ui=name key=done
   text=""`. Wait 700ms, `{ENTER}`. PASS: `count=2 names="Racing"|"Collection 1"`,
   the detail page is still open on G2. `{ESC}` closes the page back on G2.
3. **Add to an existing collection; take it out again.** `{RIGHT}` to G3,
   Invoke `collection-add`, `{DOWN}` (`row="Racing"`), wait 700ms,
   `{ENTER}`. PASS: `collections.json` has Racing with 2 games (G1, G3) and
   Collection 1 with 1 (G2). Invoke `collection-add` on G3 again: the
   Racing row shows a check mark (screenshot `m73_checked.png`); `{DOWN}`,
   700ms, `{ENTER}`: `ui=remove from="Racing" game="<G3>"` and Racing still
   has 2 games. Wait 700ms, `{ENTER}` once: Racing = 1 game. Repeat the add
   so Racing holds G1 and G3 for the next gates.
3b. **Tile menu on the D-pad.** On G2 in the Steam folder, `=`. PASS
   within **1s**: `tile-menu-state` reads `row=none index=-1 rows=<n>`.
   Screenshot `m73_menu.png`. `{ENTER}` at once: still `row=none`, the menu
   is still open, nothing launched. `{DOWN}` (300ms gaps) until
   `row=menu-add-to-collection`; screenshot `m73_menu_row.png` (that row
   ringed and scrolled into view). `{ENTER}` **once**. PASS:
   `tile-menu-state` gone, `collections-state` ends `ui=picker row=new`
   and stays there for 1s (no name keyboard from a late copy), and nothing
   launched. `{ESC}` closes the picker. `=` again, `{UP}`: `row=settings-exit`
   (Up from none is the last row); `{ESC}` closes the menu with focus on G2.
4. **Open, launch once, back.** Invoke `library-folder-back`, then
   `{RIGHT}` until `collections-state` contains `focused="Racing" items=2`
   (Racing is after every store / console folder). Screenshot
   `m73_root.png` (Racing and Collection 1 tiles with cover art and the
   bookmark badge). `{ENTER}`. PASS: `library-folder-page` starts
   `Racing: page 1 of 1, games 1-2 of 2, focused <G1>`. `{ENTER}`. PASS: G1
   starts exactly once (process or `steam://rungameid/<appid>` in the
   launch log), no other game starts (check again after 5s). Close G1,
   bring HomeDeck back. `-`: the detail page opens on G1; `{ESC}`: back on
   G1 in Racing. `{ESC}`: Library root with `focused="Racing" items=2`.
   Invoke `settings-open`: PASS: `collections-state`, `collection-add` and
   `collection-new` are absent while Settings is open; `{ESC}` brings
   `collections-state` back with `focused="Racing" items=2`.
5. **Remove from a collection (confirm).** `{ENTER}` into Racing,
   `{RIGHT}` to G3, bare `{DELETE}`. PASS: `collections-state` ends
   `ui=remove from="Racing" game="<G3>"`, the Library remove confirm does
   **not** appear, and Racing still has 2 games. `{ESC}`: nothing changed,
   focus still on G3. `{DELETE}` again, wait 700ms, `{ENTER}` **once**.
   PASS: `library-folder-page` reads `games 1-1 of 1, focused <G1>`,
   `collections.json` has Racing = G1 only, no second sheet opened, the
   app count is still N and `home.slots` is unchanged. `{ESC}` back to the
   root.
6. **Rename and delete, one action per Enter.** With Racing focused at the
   root: Invoke `collection-rename`: `ui=name key=done text="Racing"`.
   `{BACKSPACE}` × 6, SendKeys `k a r t`, `{ENTER}`. PASS:
   `names="Kart"|"Collection 1" focused="Kart"`. Then `-`: `ui=options row=rename`; `{DOWN}`
   (`row=delete`), wait 700ms, `{ENTER}`: `ui=delete name="Kart"`. Wait
   700ms and `{ENTER}` **once**. PASS: `count=1 names="Collection 1"`, no
   folder opens (`library-folder-page` absent for 3s), nothing launches,
   and focus is on the Collection 1 folder. Repeat the delete once with
   Invoke `collection-delete` + Invoke `collection-confirm` instead of keys
   on a fresh collection. The games stay in the Library (count N).
7. **Persistence and drop-out.** Kill and relaunch HomeDeck. PASS within
   30s: `collections-state` starts `count=1 names="Collection 1"`. Open it
   (G2 inside). Remove G2 from the Library (Steam folder → G2 →
   `{DELETE}` → `{ENTER}` on the remove confirm). PASS: Collection 1 now
   reads `items=0` when focused and shows the empty hint; `collections.json`
   has it with no games. Run Rescan all; PASS: `collections-state` is
   hidden while the scan runs (busy) and comes back unchanged after.
8. **0 hung probes.** Run the probe through gates 1–7 (and 3b). PASS:
   **hung = 0**.

CI (`tool/windows_collections_smoke.ps1`) runs gates 1, 2, 3 (add only),
3b (the menu from `=` to the picker), 4 (launch once and B), 6 (rename and
the keyed delete), 7 (relaunch only) and 8 on every push, on a Start Menu fixture of `.cmd` shortcuts with
`HOMEDECK_STORES_FIXTURE_ONLY=1`. Its screenshots are in the
`smoke-collections` artifact. Widget tests cover the rest (the remove
confirm with B and with Enter delivered three times, the checked picker
row, the tile menu rules, drop-out).

### Watch on the Ally

- The Racing tile's cover art (one cover full-bleed, a 2×2 mosaic from
  four games): screenshot it with four or more games.
- The name keyboard with the Ally's controller: A / X / Y / Start / B as
  described above, and that `=` (Start) saves rather than opening the menu.
- The tile menu on the Ally's D-pad and A / B (not only SendKeys), and
  that an A pressed right after Start (before a row is picked) neither
  closes the menu nor launches the game behind it.
- An immediate `{ENTER}` right after Invoking `collection-add` /
  `collection-new` / `collection-rename` / `collection-delete` must go to
  the sheet (it must never launch the focused game).

## Regression gates (must still pass, all with the bypass)

### M60 four gates (empty-rescan populate), run twice

Run the M60 empty-rescan harness unchanged (preserve-sawBusy, fresh empty
profile, `--skip-first-run`), twice:

- `INVOKED_VIA=library-empty-rescan` (AutomationId Invoke, not Name
  fallback).
- `library_rescan_busy_chrome`: `sawBusy=True` during Invoke
  (`library-rescanning` / Name `Rescanning libraries...`).
- Populate within 90s of Invoke without the Epic fallback (`path=rescan`).
- No `library-rescanning` / `HomeDeckLibraryRescanningUiaPeer` at cold
  Empty, at empty rest, or in the post-smoke dump.
- Also: no `collections-state` and no `collections.json` at cold empty
  rest or during the populate.

### M61 gates 1–3 and 6

Per `docs/proof/m61-ally-checklist.md`: cold `a` opens `Open` within 8s,
`a` after Esc, `a` after the scans and the pin, and the UI thread answers
`WM_NULL` with under 1000ms CPU per 2s sample. (No collection sheet is open
for any of these, so bare `a` must still open `Open`.)

### M63 no hung probes

Per `docs/proof/m63-ally-checklist.md` gates 1–2: **hung = 0** during bare
`p` and during the empty-rescan Rescan all.

### M64 automated paging

Per `docs/proof/m64-ally-checklist.md` gates 1, 2, 4 (SendKeys / Invoke
only), 5 and 6. With a collection present, the Library root page count
includes the collection folders.

### M67 Recents

Per `docs/proof/m67-ally-checklist.md` gate 3: launching G1 from inside
the Racing collection (gate 4 above) records it, so `recents-state` reads
`count=<n> first=<G1>` right after, and the drawer relaunch works.

### M68 detail open / back

Per `docs/proof/m68-ally-checklist.md` gates 1, 3 and 4: `game-detail-open`
on a Steam game in a folder, Back restores P exactly, and the `-` /
`{RIGHT}` `{ENTER}` / `{ESC}` key path flips `pinned=` exactly once (Pin
is still the first `{RIGHT}`; "Add to collection" is the second).

### M70 Search short

Per `docs/proof/m70-ally-checklist.md` gates 1 and 6: type on the keyboard
and launch the second result once; bare letters in Search still type.

## Report

For each gate, report PASS or FAIL and include every `collections-state`, `tile-menu-state`,
`library-folder-page` and `game-detail-state` Name read with its timing,
the `collections.json` contents after gates 1, 3, 5, 6 and 7, the
preflight result, the launch evidence per launch (process or URI log line,
with counts), the screenshots from gates 1–4 and 3b, the probe stats, the M60
gate lines for both runs, the M61 Open timings, the M63 probe stats, the
M64 page Names, the M67 Recents Name, the M68 detail Names and the M70
search Names, plus the harness JSON/log paths.

Do not merge.

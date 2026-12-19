# Library pager small viewport device checklist

Status: pending device qualification. Mac widget tests use synthetic records,
in-memory collections and the fake platform adapter. They do not qualify
native Windows input, UIA peers, device rendering, real launches or
responsiveness.

This change follows the collection picker (#101), Details (#102) and Manage
Media (#103) viewport fixes. It addresses the Codex device survey result: with
30 games, the Library pager overflowed by 57 px in a 960×600 client window
at 150% scaling (144 DPI).

## Cause

The folder interior's `GridPageIndicator` was a fixed `Row`. At logical
640×400 the folder pane is 265 px wide, and "Page 1 of 4 · 1–9 of 30 games"
plus both chevrons did not fit, which produced the 57 px right overflow
stripe. The breadcrumb `Row` overflowed the same pane with long collection
names (132 px for a 32-character name). Separately, grid rows were `Expanded`
with no floor, so a short Library body squeezed tiles instead of overflowing.
At 640×400, folder game tiles were 6 px tall and root folder art was smaller
than its fixed caption. No stripe appeared for that case, but the tiles were
not usable.

## Change

- The page indicator label is `Flexible`: it wraps onto a second centered line
  in a narrow pane and is unchanged when it fits. The breadcrumb title
  ellipsizes.
- The Library root and folder interior use `LibraryGridScroll`. The header
  (chips, hints, breadcrumb) and the grid sit in a clamped scroll view with no
  overscroll stretch. While the grid gets at least its usable floor, it fills
  the rest exactly as before: nothing scrolls and nothing is clipped. Below the
  floor, the grid keeps the floor and the page scrolls. The page indicator is
  pinned below and stays on screen. Root rows have a 100×scale floor, so folder
  art is taller than its caption and a click on the tile center lands on the
  art. Folder game rows have a 60×scale floor.
- The selected tile, Add tile or group chips scroll into view after selection,
  paging and window resize. Only a clipped selection moves the page, so pointer
  scrolling and fitting layouts stay put. A taller window settles the old
  offset immediately instead of springing back.
- Paging, page size (5×3 root, 3×3 folder), focus ownership and launch dispatch
  are unchanged.

## Device gates

Record the tested commit, executable SHA256, device, client size, DPI,
screenshots and input method for each result. Use an approved test profile
with 30 synthetic games in one folder (and, for the root gates, enough
collections to page the root). Do not change the M60 harness or any existing
pass thresholds.

1. **Client 1280×800 at 96 DPI (100%) and 144 DPI (150%).** Open the Library
   root and the 30-game folder. Confirm the layout matches the previous
   release: same tile sizes, page indicator position and label on one line, no
   scroll movement on wheel or drag, and no clipped focus glow.
2. **Client 960×600 at 144 DPI (150%).** Open the root and the 30-game folder.
   Confirm there is no overflow stripe anywhere, the page indicator is fully on
   screen (label may wrap to two lines), and tiles are a usable size.
3. **Keyboard route.** At each size, walk every row of every folder page with
   Down (4 pages), then back up with Up. Repeat on the paged root including the
   Add tile and the group chips. After each step the selected tile must be
   fully visible on all four edges and the indicator must show the right page.
   Wheel or drag the page, then press an arrow: the selection must scroll back
   into view. Wheel or drag past both ends: no stretch or glow.
4. **Controller route.** Repeat step 3 with the D-pad. Open folders with A and
   return with B.
5. **UIA route.** With Inspect or Accessibility Insights, Invoke the indicator's
   "Next page" and "Previous page" buttons in the folder and on the paged root.
   Confirm the page changes, the native `library-folder-page` peer's Name
   (inside a folder) updates to the new page, and the newly selected tile is
   fully visible.
6. **Resize.** With a bottom-row tile selected on folder page 2, resize the
   client between 1280×800 and 960×600 at 144 DPI several times, then to
   1280×800 at 96 DPI. The same tile stays selected and fully visible after
   every resize, and the larger size returns to the unscrolled layout without
   a spring animation.
7. **Pointer.** At 960×600 / 144 DPI, click the center of a root folder tile
   and confirm it opens. Click only folder tiles. A single mouse click or
   touch tap on a game (app) tile both selects and launches it (existing main
   behavior, kept by owner decision: `app_tile.dart` `onTap` runs
   `requestFocus`, `onFocus` and `onActivate`). Controller A / Enter still
   launches the focused tile. Never click or tap a game tile unless a fixture
   launch is separately authorized for this pass; check game selection inside
   the folder with the keyboard or D-pad instead (gates 3 and 4).
8. **Long collection name.** Open a collection with a 32-character name at
   960×600 / 144 DPI. Confirm the breadcrumb ellipsizes inside the pane with no
   stripe.
9. **Zero unintended launches.** Across gates 1–8, no game may launch. Check
   the launch log and process list after each gate. Test launches only under
   separately authorized device launch qualification.

## Permanent synthetic coverage

`test/ui/library_pager_viewport_test.dart` runs logical 640×400 (960×600 at
1.5) and 1280×800 at 1.5 and 1.0. It covers: no framework exceptions; the
indicator on screen; zero scroll extent where content already fits; clamping
physics and no overscroll indicator; keyboard and D-pad paging through every
row of all four folder pages and both root pages; four-edge visibility and a
minimum tile height for each selection; UIA Previous page Invoke; reveal of the
group chips; clamped drags at both ends; resize across all three sizes with a
bottom-row tile selected; a center click opening a root folder; long
collection breadcrumbs; and zero fake launches.
On main, 8 of the 11 tests fail, including the reported "RenderFlex
overflowed by 57 pixels on the right". The three center-click guards pass on
main; they protect against a dead spot a lower floor would create. An offline geometry comparison of 68 tile, chip,
indicator and breadcrumb rects at 1280×800 (1.5 and 1.0) matched main exactly.
All device gates above remain unrun until an authorized device pass.

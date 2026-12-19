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
9. **Dock reveal keeps the selection visible.** Ally X device smoke for PR
   #108 (e7e1651, Library code equal to main c7991bf): at 960×600 / 144 DPI
   with Pager Game 07 selected in the Native folder (Down twice) and the dock
   idle-hidden for 3.2 s, a `dock-reveal-hit` Invoke left only 25 of ~52
   physical px of the focus ring visible (y373, cut at y398) at 431 ms and
   1119 ms. Repeat that route at 960×600 / 144 DPI, 1280×800 / 144 DPI and
   1280×800 / 96 DPI, revealing the dock with each of: the `dock-reveal-hit`
   UIA Invoke, a click on the bottom strip, and PageDown / LB. Do it for a top,
   middle and bottom row tile on folder page 1 and a bottom row tile on page 2,
   and on the paged root for a top, middle and bottom row folder, the Add tile
   and the group chips. At about 431 ms and 1119 ms after the reveal, the
   selected tile's whole focus ring is visible above the dock (measure it in a
   screenshot), focus and the page indicator label are unchanged, the
   indicator and both chevrons are fully on screen above the dock, and there
   is no overflow stripe. At 1280×800 nothing scrolls. On the root, let the
   dock idle-hide again: the page returns to the exact dock-hidden layout
   (same offset and tile position) without moving focus or page. Inside a
   folder the dock stays up until the folder closes, as before.
10. **Zero unintended launches.** Across gates 1–9, no game may launch. Check
   the launch log and process list after each gate. Test launches only under
   separately authorized device launch qualification.

## Dock reveal (follow-up)

Cause: the dock sits in the Home column under the Library body, so showing it
shrinks the Library's scroll viewport by the dock's height without changing
the window size. `RevealWhenSelected` re-checked the selection only after a
selection change, paging or a `MediaQuery` size change, so the viewport
shrank under a bottom-row tile and clipped it. At 1280×800 nothing scrolls, so
only the 960×600 / 144 DPI client showed it.

Change: `LibraryGridScroll` reports every change of its viewport's height
(the dock showing or hiding, a window resize) to the selected
`RevealWhenSelected`, which scrolls a clipped selection fully into view at
once (the same ensure-visible as header scroll-away in #105). When the
viewport shrinks it remembers the dock-hidden offset; when it grows back with
the same selection and no user scroll in between, it restores that offset, so
the dock-hidden layout returns exactly. Focus, paging, page size, tap
behavior (one tap selects and launches, by owner decision), the
`dock-reveal-hit` peer and the M60 empty-rescan code are unchanged.

`test/ui/library_dock_reveal_viewport_test.dart` covers all three sizes: with
the dock hidden, then revealed through the `dock-reveal-hit` peer (plus the
strip tap and PageDown for the device's Game 07 case), the selected tile is
inside the scroll viewport, on screen and above the dock at 431 ms and
1119 ms for the top, middle and bottom folder rows and a page 2 bottom row,
and for the root's top, middle and bottom rows and Add tile; the indicator
and chevrons stay above the dock, the page label and focus do not change, the
group chips stay visible, and on the root the idle re-hide restores the
dock-hidden offset and tile rect exactly. On main the five 960×600 / 144 DPI
reveal cases that scroll fail (the device's Game 07 rect is cut at the
viewport bottom); the others pass on both.

The Windows CI step "Library dock reveal smoke"
(`tool/windows_library_dock_reveal_smoke.ps1`) resizes the release build's
client to logical 640×400 (960×600 at 144 DPI) and, where the runner screen
allows, 1280×800, imports a 30-game Epic fixture, opens the folder, walks to
Pager Game 07, waits 3.2 s with the dock hidden, Invokes `dock-reveal-hit`,
and at about 431 ms and 1119 ms checks that the tile's Flutter UIA bounds keep
their dock-hidden height, lie inside the client and end above the dock's tab
buttons, with `library-folder-page` unchanged. It does not qualify the Ally's
144 DPI rendering; gate 9 remains a device gate.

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

# Search small viewport device checklist

Status: pending device qualification. The Mac widget tests use synthetic
records, temporary collection files, recorded search history and the fake
platform adapter. They do not qualify native Windows input, UIA, device fonts,
rendering, real launches or responsiveness.

This follows the small-viewport fixes in #101, #102 and #103. It addresses the
Codex device survey finding that Search results shift by 15.76 px at a 960×600
client window with 150% display scaling (144 DPI, logical 640×400).

## Root cause

The rows above the results list changed height with the Search mode, so the
list's top edge moved:

- The "Recent searches" heading (13 px × scale text plus 4 px × scale padding)
  only existed in recent mode. Typing the first letter removed it and the
  results jumped up. With the test font this is 15.88 logical px at
  1280×800/150%, which matches the 15.76 px in the device report.
- The controller hint line wrapped to a second line in some modes (for example
  "B clear filter" when a store filter is on). At 640×400 that moved the list
  12 px each time a filter was set or cleared.
- At 100% the filter pill was taller than the query text and made the query
  box 3 px taller while a filter was on.
- With the keyboard showing, the sheet used a smaller maximum height without
  it (640 instead of 760), so at 1280×800/100% hiding or showing the keyboard
  re-centered the whole sheet by 60 px.
- At 640×400 the keyboard did not fit: the sheet's column overflowed by 16 px
  and the list collapsed to zero height, so the selected result was hidden.

## Change

- The hint line and the list heading are fixed one-line slots. Long text scales
  down to fit the width instead of wrapping. In results mode the heading reads
  "Results" (or "<filter> results"), so the slot is always present.
- The query box row has a fixed height, and the filter pill scales down to fit.
- The sheet has the same maximum height (760) with or without the keyboard.
- The list and keyboard share the space left over. The list always keeps at
  least one full row. A keyboard that does not fit above that row scales down
  instead of overflowing.
- The selected row is revealed again after a window resize and whenever the
  list's height changes, for example when the keyboard is shown or hidden.

Search input, session state, the UIA `search-state` Name, #99 rename return
and M87 collections/filters behavior are unchanged.

## Device gates

For each result, record the tested commit, executable SHA256, device, client
size, DPI/display scaling, screenshots and input method. Use an approved test
profile. Do not change the M60 harness or any existing pass thresholds.

Client sizes:

| Client size | DPI | Scaling | Logical |
| --- | --- | --- | --- |
| 960×600 | 144 | 150% | 640×400 |
| 1280×800 | 144 | 150% | 853×533 |
| 1280×800 | 96 | 100% | 1280×800 |

At each size:

1. Record two recent searches. Open Search with Y (keyboard showing, recent
   list). Note the top edge of the first list row in a screenshot.
2. Type a query one letter at a time on the physical keyboard, then with the
   on-screen keyboard (A). The first list row must not move when the recent
   list becomes results, while the result count changes, or when the filter
   settles. No overflow stripe at any point.
3. Hide the keyboard with B. The first row may gain space below but must not
   move. Use LB/RB to cycle every store filter and back to All. The pill and
   hint text change, but the first row stays put. D-pad Up to the chip row,
   Left/Right, Down back. The first row stays put.
4. Move down to the last result and back up. The selected row is fully visible
   on all four edges at every step. Show the keyboard with Y while a late
   result is selected: at least one full row stays visible and it is the
   selected one.
5. With a late result selected, resize the window between 960×600 and
   1280×800, with the keyboard hidden and then showing. The selected row stays
   fully visible after each resize, and there is no overflow stripe.
6. Repeat steps 2–4 through the UIA route: read `search-state`, invoke
   `filter-next`, `filter-previous` and `filter-clear` through the Search peer,
   and confirm the list stays put and `search-state` matches the visible
   selection.
7. Regression: rename a collection from Search and return (#99). Search must
   come back on the same query and row. Open a collection from Search and
   return with B (M87). Cycle filters with LB/RB and the chips.
8. Zero unintended launches: no game launches during steps 1–7. Only press A on
   a game result under separately authorized device launch qualification.

## Synthetic coverage

`test/ui/search_viewport_test.dart` covers 960×600/150%, 1280×800/150% and
1280×800/100%. It checks that the sheet rect and the list's top edge do not
change through these steps: open with the keyboard on the recent list, typing
letter by letter (recent to pending to settled results), hiding the keyboard,
RB filter, chip row focus and return, B clearing the filter, the UIA
`filter-next`/`filter-clear` peer, walking to the last result and back,
showing the keyboard over a late result, and backspacing to the recent list.
At every step it checks the selected row (or chip row) is fully visible on all
four edges, that there are no framework exceptions, and that there are zero
fake launches. A second test resizes between 1280×800 and 960×600 at 150% with
a late result selected, keyboard hidden and showing.

All of these tests fail on main 4e6fb10. Existing Search, #99 return and M87
collections/filters tests are still the regression controls.

Scope limit: at logical 640×400 the Home "Now playing" tile behind Search
overflows by 15–20 px on its own, before Search opens. That tile is not
changed here. The tests clear errors raised before Search opens, and during
resize they only allow errors that don't come from `search_sheet.dart`.

## Retained 225% keyboard labels (#115)

Device evidence reference: Ally X `run-b06cc07` (head `b06cc07`):
200% query/chips passed; retained 225% keyboard-path labels clipped = **FAIL**.
225% is the achieved WinRT text-scale cap on that device and remains a
DEVICE-SPEC gate. The unrelated Library `amdxx64.dll+0x12477b` crash in that
run is adjudicated a random AMD driver fault (M78); it does not waive this gate.

At every client size/DPI in the table above, retain the achieved 225% text
scale and record it with the executable hash and screenshots. Open Search
using the physical keyboard, type a query, move focus through all on-screen
keyboard rows including Space, Clear and Done, then hide/show the keyboard.
Check the entire query and caret vertically (and the trailing caret
horizontally), filter chips including their focus borders, active filter pill,
hints, headings, keyboard labels and both selected result lines. No label may
clip vertically. Exercise chip focus and activation with the keyboard and
repeat via pointer taps. The selected result is preserved through resize.
Changing or clearing a filter resets the selection to the first result (M87),
so one Up reaches the chips. Recheck 200% before signing off; the earlier pass
remains a regression gate. Synthetic tests supplement, but do not replace, this
device qualification.

`search_text_clip_test.dart` adds three retained-225% cases, one for each
client/DPI pair. They check glyph boxes against paragraph height and every
ancestor paint clip for keyboard labels, query, chips, hints, heading and the
selected result. They cover keyboard focus movement and pointer typing. All
three fail on `b06cc07` because even the `1` key glyph exceeds its paragraph
height (31.43 vs 27.78 logical px at 144 DPI; 43.26 vs 40 at 96 DPI).
The shared keyboard fits each complete single-line label inside its key before
the existing whole-keyboard fit, covering character, accent and action keys.
The query, chip and result text retain platform text scaling.

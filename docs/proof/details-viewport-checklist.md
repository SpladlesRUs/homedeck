# Details small viewport device checklist

Status: pending device qualification. Mac widget tests use synthetic records,
temporary art and collection files, and the fake platform adapter. They do not
qualify native Windows input, device rendering, real launches or responsiveness.

Queue this change behind #101. It addresses the independent Details-only
bottom overflow at physical 960×600 with Windows display scaling at 150%.
The picker implementation and its separate visibility fix remain in #101.

Record the tested commit, executable SHA256, device, physical resolution,
display scaling, screenshots and input method for each result. Use an approved
test profile; do not change the M60 harness or any existing pass thresholds.

1. At physical 1280×800, repeat at 100% and 150% display scaling. Open Details
   on short and two-line/ellipsized long game titles. Confirm the cover, title,
   source/platform badges, facts and action layout retain their normal sizing.
2. At physical 960×600 / 150%, open Details without first opening the picker.
   Confirm no bottom overflow stripe or clipped action after layout. Scroll
   to inspect the title/facts and bottom hint using pointer/touch input.
3. Walk every action using D-pad/Left/Right in both directions. Confirm the
   selected action is fully visible on all four edges and the selection stops
   at Play and Back. Repeat rapid direction changes and resize between the
   two physical resolutions with a late action selected.
4. Activate Pin once with A and confirm exactly one membership change. Open
   Add to collection, cancel with B, and confirm Details remains selected on
   that action. Repeat after scrolling. With #101 included, separately repeat
   its complete picker visibility and membership checklist.
5. Open Manage Media with A, return with B, and confirm Details still selects
   Media. Confirm no action behind the panel fires. Check existing Steam
   achievements navigation and return on a fixture with achievements data.
6. Activate the visible Back action with A, reopen Details, then close with B.
   Both paths must restore the same game tile and Library page. No game should
   launch during these checks. Test Play only under separately authorized
   device launch qualification.

Permanent synthetic coverage: `test/ui/game_detail_viewport_test.dart` exercises
both display ratios and title lengths, Details-only resize, four-edge action
visibility, clamps, reversal, Pin activation, picker cancellation, Media return,
pointer scrolling, Back activation/B return, tile focus and zero fake launches.
Existing Details, collection, Media and achievements tests remain regression
controls. All device gates above remain unrun until an authorized device pass.

Scope limit: the Media return control uses a short title at 1280×800. Exploratory
tests found independent Media-panel layout errors at 960×600 / 150% (horizontal
overflow) and with an extreme repeated long title (vertical overflow). Its source
is unchanged here; this change does not qualify those Media stress layouts.

# Search result accessibility text scaling

Base: main d2f5c37999d8c8f79fb18fc52d09fcbc7f3fad3c. Queue order: after #113 (82f0fe9) and #114 (56ca47a); this branch is based directly on main.

## Reproduction and fix

On Mac with Flutter 3.50.1, replayed the unchanged reviewer_search_visibility_test.dart from /tmp/hd-review114-56ca-independent/head/test/ui. Ordinary Y, physical typing of tile, and six Down presses select app-15. At 1280x800/DPR1 the result is initially visible; changing platform text scaling to 200% produces repeated 26px bottom overflows in search_sheet.dart on main. The resize control passes.

Result extent now accommodates the title and subtitle at their platform-scaled font sizes, using explicit 1.5 line heights with each rounded upward, plus margins and borders. The same extent reserves keyboard space and calculates selection reveal offsets. Changing extent schedules a post-layout reveal using the current selection; callbacks check mounted and never activate results. Default 64px extent remains the minimum.

## Automated evidence

External logs: /tmp/hd-search-evidence. The unchanged fixture passes both cases after the fix (after.log); its source is retained there byte-for-byte. The permanent search_text_scale_test.dart independently fails against the original main Search source (permanent-before.log) and passes after. It uses ordinary keyboard controls, verifies selected identity and complete row visibility, repeated 100/150/200% text scaling, 960x600/DPR1.5 resize, navigation during scaling, closing, no framework exceptions and zero fake launches.

Focused Search suite: 101 tests pass, including the temporary unchanged fixture. Existing tests cover filters, collection opening and return, game actions, keyboard and resize behavior. Full suite: 1043 passed, five skipped (full.log). Full flutter analyze reports seven pre-existing informational findings in unrelated files; focused dart analyze of search_sheet.dart and search_text_scale_test.dart reports no issues. Formatting and git diff --check pass.

## Device checklist (not executed)

- On the target Windows handheld, open Search with Y, type a query producing enough results to scroll, and select a middle and final result.
- Change accessibility text size between 100%, 150% and 200%; verify readable title/subtitle, visible selection ring, same selected identity and no activation.
- Resize between 1280x800 and 960x600 at 150% display scaling, with keyboard shown and hidden; repeat text-size changes and rapid Up/Down input.
- Exercise filter chips, filter clearing, collections and return, game details and a deliberate launch using approved test data; ensure resize alone never launches.
- Close/reopen Search and repeat with long titles and subtitles; inspect focus and pointer behavior.

Limits: offline widget geometry and framework error assertions with the existing fake harness, not native device pixels or UIA evidence. No device, staging, real application launch, real credentials, CI retry, harness/gate change, packaging or merge performed. Queue integration with #113/#114 must be rechecked after those land.


## Follow-up: first-frame selection visibility

Independent review of 2c6d9ec found that settled tests missed a frame where the selected virtualized row was absent after text scaling or resize. Replayed unchanged reviewer_search_frames_test.dart and reviewer_search_visibility_test.dart: both frame cases fail, both settled cases pass. New permanent search_frames_test.dart fails before in both modes, sampling 35 frames with the assertion callback registered before production reveal callbacks.

Search now uses a dedicated scroll position to correct offsets during content-dimension negotiation, returning false when correction requires another viewport layout before paint. It covers the first layout of a newly attached position as well as changes in row extent or viewport height. The callback reads the current selected index and extent. With unchanged geometry it delegates to standard scrolling, so pointer scrolling is not repeatedly pulled back to keyboard selection. Existing post-frame reveal remains for ordinary navigation.

The permanent regression samples repeated 100/150/200% scale transitions without settling waits, preserves identity and zero fake launches, and verifies an ordinary drag scrolls away from the selection over 40 further frames. Updated device checklist: inspect the very first presented frame during resize/scale and rapid alternating changes, then drag the results away from keyboard selection and verify scrolling remains under user control.

Follow-up evidence: /tmp/hd-search-frames-evidence. The independent scaled Steam tap investigation is separate and unchanged here. Automated frame assertions observe widget layout/virtualization before repair callbacks; this remains no device-raster or native UIA claim.

Follow-up validation: all 105 focused Search tests pass (including four temporary unchanged reviewer cases); final full suite passes 1045 tests with five skips. Full analysis reports the same seven existing unrelated informational findings; focused analysis is clean. Formatting and diff checks pass.


## Follow-up: selection-only first frame

At exact 52a6164, unchanged reviewer_search_selection_frames_test.dart passes the large-client text scenario and fails the settled 960x600/DPR1.5 scenario: Down selects app-16 but the row is absent in the next completed layout. The permanent search_selection_frames_test.dart reproduces the same failing-before small-client case with ordinary keyboard selection and no injected selection or scroll offset.

Search now reveals session focus synchronously against the existing layout before requesting its rebuild; selection alone need not invalidate viewport layout. Existing layout-time correction remains responsible for simultaneous scale/resize, and post-frame reveal remains a fallback for content replacement. Unrelated widget rebuilds do not call this session listener and therefore do not force the pointer-scrolled list back to selection.

The permanent regression samples Down and Up before repair callbacks, checks each ordinary selection index change, rapidly alternates text factors 100/150/200%, checks identity and zero fake launches, then drags away and forces an unrelated Search rebuild while sampling 40 frames without snapback. Evidence: /tmp/hd-search-nav-evidence, including the unchanged reviewer fixture and before/after logs.

Device checklist addition (not executed): at settled 960x600 with DPR1.5, walk both directions across viewport edges and alternate rapid Down/Up with text-size changes; inspect the first presented frame and identity. Drag away, trigger an unrelated redraw and verify the list remains under pointer control; then deliberate keyboard navigation must reveal its newly selected row without activation. Offline layout evidence only, not native raster or UIA qualification; no device, real launch, credentials, staging, CI retry, harness/gate change or merge.

Selection follow-up validation: 105 focused Search cases pass, including both unchanged reviewer cases; final full suite passes 1047 tests with five skips. Focused analysis is clean, full analysis has seven existing unrelated infos, and formatting/diff checks pass.


## Ally regression at23d4d48: query and filter painted clips

Item270 evente8134 reports exact device FAIL at23d4d484acd071942397bff0c16e29c32cf31951:960x600 physical,144DPI (640x400 logical), achieved accessibility text200%. Query text and filter chips remained visibly clipped; result content stayed visible. Merge remains held pending fresh native qualification. This is the device regression addressed here; earlier result-row checks did not qualify these header glyphs.

On exact prior source the permanent search_text_clip_test.dart fails both query and chip checks (permanent-before.log under /tmp/hd-search-clipping). Query tile/caret painted line reaches31.427px inside a24px paragraph slot. Tests use RenderParagraph selection boxes transformed into logical global coordinates and actual ancestor paint clips, rather than relying on a containing row being visible.

Search now reserves scaled query/pill and chip line heights including padding/borders. Query overflow scrolls horizontally to its displayed caret for nonempty input, with2px trailing paint room; empty prompt remains left aligned. The filter-clear pill keeps its actual text size instead of a FittedBox scale-down. No text-scaler clamp or disabled accessibility scaling is introduced.

Permanent controls retain100/150/200/225% text while resizing960x600↔1280x800 at DPR1.5, keyboard shown and hidden. They check query/caret glyphs against ancestor clips, rendered height without transform shrinkage, chip lines, late selected result identity/visibility, pointer Steam filtering and clear pill, keyboard scrolling to the full Other/Standalone chip, keyboard filter activation, pointer on-screen typing, long query/caret visibility and Backspace, with zero fake launches. Separate chip-only check fails before at200%. Existing first-frame/selection and collection/game action tests remain in the focused suite.

At225%, unchanged Home behind Search has the known20px menu_chrome.dart:399 header overflow, separately owned by #116. Only that exact pre-existing background error is isolated in this Search test; every Search geometry assertion, Search error and other framework error remains fatal. This does not qualify the Home header or weaken Search clipping tolerances.

Device checklist addition (not executed here): rerun exact failed960x600/144DPI achieved200% case; inspect stable painted query, caret and each chip, not only UIA row bounds. Retain100/150/200/225% through resize, keyboard show/hide, pointer and controller filter navigation, clear-filter, long text and editing; verify no title/subtitle/query/chip clipping, full usable label when scrolled into view, selected identity/visibility and no accidental launch. Recheck1280x800 and existing first-frame/collection/game actions. Home coordinates Ally re-smoke and merge; Mac geometry is not a native raster qualification.

Clipping follow-up verification: final permanent file fails both cases against exact23d4d48 (final-before.log); fixed-source focused Search105 pass, full suite1062 pass/five skips, focused analysis clean and CI-equivalent full analysis succeeds with seven existing infos. Format and diff checks pass. No native device qualification claimed.

# Top bar on narrow clients

Synthetic Flutter evidence only; no device run. Base: main
2c7296aeeb8a875dd20e8dc475855bbffc848204 (#118 merged).

## Finding

At 100% text, `TopBarBands` never moved the status cluster: the second band
was reserved for enlarged text. On a narrow client the right-aligned status
cluster (bell, time, date, battery, fullscreen, RT hint, HomeDeck mark)
reached the centered title pill. `test/ui/top_bar_narrow_overlap_test.dart`
(560–800 logical px wide, heights 400 and 600, DPR 1.0 and 1.5, text
100/150/200/225/250%, Home and Library, bundled Nunito and the square test
font) failed 110 of 560 cases on main:

- 100%, Nunito: the status touches the pill from 560 to 680 px on Library
  and from 560 to 720 px (760 px at height 600) on Home (edit button +
  status);
- 100%, square test glyphs: every width up to 800 px;
- 225–250%, 560–640 px reflow: the profile cluster overlapped the pill.

## Fix

`TopBarBands` now takes the status tail (RT hint and mark, `StatusTail`) as
its own fourth child and, outside the enlarged small-client reflow:

1. keeps status and tail in the single design band beside the centered pill
   when they clear it by the band gap (every wide client at 100%: unchanged
   geometry);
2. otherwise drops the decorative tail (not painted, hit or in semantics);
3. if the status alone still reaches the pill, moves status and tail to a
   right-aligned second band, at any text scale.

In both modes the pill slides right of a profile cluster that reaches it, and
takes its own row under the profile when one row cannot hold both.

With real fonts the Ally windows keep one band at 100%: 960×600 and
1280×800 at 150% only drop the tail (Nunito locally, Segoe UI on Windows CI
through the same test). Only the square test font takes the second band
there; the app-level now-playing viewport test then accepts the shorter
tile's constrained rows (label, controls, and the title with the dock
hidden) and checks the title is still in the tile semantics. A Nunito
app-level test keeps today's six rows and one band at both window sizes.

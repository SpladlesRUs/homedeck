# Library header at retained text scale

Synthetic Flutter evidence only; no device run. Base: main
3863cdf6f144dd1432ea9c3ddd7013fbe63dfe5a (#117 merged).

## Finding

The Ally smoke of #117 saw the centered Library header clipped at a
1280×800 client at 96 DPI with text at 200% and 225%, with nothing to scroll.
That header is the `HomeTopBar` title pill, not part of the Library scroll view.

On a wide client (logical width ≥ 900, not Home) the bar did not reflow. It
was a fixed `SizedBox(height: 48 * scale)` around a clipping `Stack`:

- the pill (16 × scale text, 8 × scale vertical padding) was squeezed to the
  48 px band, so its line was laid out shorter than its glyphs and the Stack
  cut off the bottom of the title (test font: 30 px for a 46–57 px line);
- the right status cluster (time, date, battery, fullscreen) grows with the
  text and, centred right, ran into the centred pill and painted over it
  (bundled Nunito at 1280×800: status starts 59/119/180 px left of the pill's
  right edge at 200/225/250%).

The reflowed small-client bar (960×600 and 1280×800 at 1.5) placed the
status cluster at the bottom of a fixed 150 × scale block, so a wrapped status
taller than the remaining space could also reach the pill.

## Fix

`HomeTopBar` lays out its three groups with `TopBarBands`, a small render
object that measures each at its natural size:

- the pill stays centred at the top and is never constrained in height;
- wide: the band is max(48 × scale, tallest child) with the side clusters
  centred in it, so at normal text the geometry is unchanged. With enlarged
  text, a status cluster that would meet the pill moves to a right-aligned
  second band beneath it;
- reflow: status sits at the bottom right of the 150 × scale block as before,
  pushed down only when the top row or a wrapped status would overlap.

The bar grows instead of clipping; the Library page below already scrolls
(`LibraryGridScroll`) and reveals its selection. Text is not scaled down.

## Tests

`test/ui/library_header_text_scale_test.dart`, at 1280×800/1, 960×600/1.5
and 1280×800/1.5, text 100/200/225/250%:

- `HomeTopBar` with title Library and a proportional font (Segoe UI from
  `%WINDIR%\Fonts` on Windows CI, bundled Nunito elsewhere): title scaled,
  one unelided line laid out at full height, unclipped by any ancestor,
  clear of both side clusters when text is enlarged; bar at exactly its
  design height at 100% and never below it.
- Full app, retained route: enter Library from the Home CTA at 100%, raise
  the text scale with Library open, same title checks, both group chips
  still reachable and selectable, zero launches, no framework errors.

On main, 8 of the 24 cases fail: all six 1280×800/1 enlarged cases (title
squeezed to 30 px) and the two full-app reflow cases at 225/250% (status over
the pill). All 24 pass with the fix.

`library_retained_text_scale_test.dart` now finds the folder tile with
`skipOffstage: false` before `ensureVisible`: with the taller bar the grid can
start just past the 137 px scroll viewport (small client, 225%), built but
offstage until revealed. The route and assertions are unchanged.

Full suite: 1,187 passed, five skipped. Analysis: the same seven existing
infos. pager30, `HomeTopBar` chrome and glyph/scale tests are unchanged.

## Outside scope

At 100% text on a 640 px logical client the status cluster can already reach
the pill with proportional fonts (Nunito: 21 px). The 100% geometry is kept
unchanged here; the test font's square glyphs would otherwise reflow every
existing 100% test.

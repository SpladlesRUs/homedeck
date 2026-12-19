# Manage Media viewport qualification

This change is queued behind picker #101 and Details #102. It fixes Media
viewport behavior; it does not replace either preceding fix. The shared
keyboard exposes an optional selected-key builder that only Media enables.

## Offline automated evidence

`test/ui/media_stress_viewport_test.dart` enters Manage Media from the Library
tile menu so neither Details nor the collection picker participates. It uses
temporary records/art roots, an empty temporary image folder, fake platform
launch dispatch, and fake online credentials/client. Opening the online panel
and cancelling must perform zero credential reads and zero client requests.

The matrix uses physical 960×600 and 1280×800 at DPR 1.0 and 1.5 (100% and
150%), with both a short title and twelve repetitions of a synthetic long title.
It checks complete selected row bounds on all four edges, selected semantics
and styling, clamped controller movement in both directions, batched reversals,
resize with the final row selected, pointer scrolling followed by controller
navigation, Choose/Reset column movement, browser cancellation to the same
slot, online cancellation, Close/A and B return, actual tile focus, zero launches,
and no framework exceptions. Existing Media tests cover offline image writes,
resets, browser scrolling, online mocked flows, and Details return.

The unchanged main panel independently produces the reported 37px right
overflow at 960×600/150% and 33px bottom overflow for the extreme title at
960×600/100%. The title can consume the fixed header height, and the artwork
row has more fixed horizontal content than the narrow pane can contain.

The title now has a three-line ellipsis limit. Below 720 logical content pixels,
a smaller preview/source row sits above equally sized Choose/Reset buttons.
The slot scroll pane disables overscroll stretch because it can paint a revealed
row outside its viewport after pointer movement. Selection, action dispatch,
focus ownership and persistence stay with the existing controller/session.

`test/ui/media_key_portable_regression_test.dart` preserves the independent
reviewer's portable case. On the earlier #103 head, Down, Down, Right, Right
selects API-key Save below the viewport at 960×600/150% (bottom 395.6 versus
viewport bottom 333.0). The long-title case has the same clipping problem.
Media now applies its existing guarded reveal to the selected key, tracking
`keyFocus` so superseded callbacks cannot reveal an old selection.

`test/ui/media_key_viewport_test.dart` checks all four selected-key bounds,
selected semantics and unchanged actual focus across the same resolution,
scale and title matrix. It includes focused resizing, rapid navigation and
reversal, cancellation/reopening, and cancellation before a queued reveal.
A HomeScreen gamepad-route test opens the keyboard twice and returns to the
actually focused Library tile. Credential reads/writes/removes and provider
request attempts are counted and required to remain zero; no key is saved.

## Pending device checklist

No device qualification is claimed. A later authorized Windows qualification
should record the exact build commit, device, resolution and Windows scale.

- [ ] Run each resolution/scale pair above with short and extreme titles.
- [ ] Open from Library menu and, with #102 applied, from Details.
- [ ] Verify header and Back remain visible and long titles end with ellipsis.
- [ ] Walk every slot and both action columns; verify complete selected rows.
- [ ] Move to Close and online entry, reverse rapidly, and resize the window.
- [ ] Open Add / replace API key without entering a credential; select Save
      with Down, Down, Right, Right. Verify every selected key remains visible
      during rapid reversal and resize, then cancel and reopen without saving.
- [ ] Scroll with a pointer, then resume D-pad navigation without clipping.
- [ ] Open a local synthetic image folder; cancel to the same slot.
- [ ] Close through A and B; verify the original tile retains focus.
- [ ] Verify local synthetic art writes/resets and persistence under existing gates.
- [ ] Record screenshots and native/controller input results; do not infer these
      from widget tests or Mac analysis.

No harness, device automation, smoke gate, release or staging changes are part
of this fix. Live services, real credentials and real game launches are not
required for its offline qualification.

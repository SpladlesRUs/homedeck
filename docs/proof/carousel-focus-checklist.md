# Carousel focus lifetime follow-up

Status: **Mac injected-callback coverage only; Windows and physical device
checks pending authorization.** Widget tests replay saved production
accessibility callbacks using temporary profiles and `FakePlatformAdapter`.
They do not establish native UIA delivery, controller timing, driver behavior
or a real launch on the Ally X.

## Reproduced in the synthetic test before the fix

On main `c7991bf`, pin three synthetic games and select Carousel. Retain the
accessibility-focus callback from Tile 3, switch to Library, render the root,
then deliver the retained callback and press A. The root remains visible,
but its selection changes from the folder to `app-3` and the fake adapter
records one launch of Tile 3 instead of opening the folder. Without the
callback there are zero launches. Standard and XMB reject the same replay.
Returning Home before delivering the old callback also replaces the
restored Tile 1 selection with Tile 3.

`test/ui/carousel_focus_lifetime_test.dart` permanently covers departure,
return visits, overlays, layout changes, pin replacement and repinning.
Fresh callbacks still select intentionally, and assertions name the exact
fake launch target. One pointer tap and controller navigation remain
covered, along with return from Pencil to the remembered game. Existing
Home edit and layout tests cover Pencil editing, Standard and XMB.

Independent review also reproduced callback revival after Pencil → edit →
B or Done without changing any pin or the library state object. A monotonic
edit epoch now retires callbacks on entry and exit, even when every visible
surface value returns to its original value. Permanent B/Done controls
separate no injection, pre-edit replay, in-edit replay and fresh post-edit
focus, and check the exact fake launch target. Entry selection, B cancel
and a synthetic controller pin replacement during edit also have
fresh-focus controls. The unchanged independent reviewer pair failed before
this correction and passes afterward; it remains injected timing evidence, not native input.

Only the delayed callback **after rendering** reproduced the unseen-game
launch in the exploratory timing tests. A replay before the first redraw
did not reproduce a launch in that test. Neither result is a native timing
qualification.

## Later Windows / device checks (not run)

Use a temporary synthetic profile, three synthetic fixture entries and no
real game, account or service. If a later pass authorizes launch verification,
use only a harmless synthetic fixture with launch logging, never an imported
game or application.

- [ ] Set Carousel and verify D-pad movement, deliberate UIA focus and
  touch selection agree on the visible pin and native mirrored target.
- [ ] Switch Home → Library root and Home → Library → Home with keys,
  native peers and physical shoulder buttons. Confirm the root keeps its
  folder selection and the return visit keeps its intended pin. Record any
  observed native delayed-focus delivery separately from injected tests.
- [ ] Open and close Notifications; change Carousel → Standard / XMB →
  Carousel; remove and replace a pin. Confirm old surfaces never take the
  selection and fresh UIA focus still works after each transition.
- [ ] Verify one touch on a visible synthetic fixture selects and launches
  it exactly once; verify A launches only the current visible fixture.
- [ ] Enter and leave edit mode through Pencil. Remove a pin using the edit
  bar, then focus a surviving pin deliberately. No edit action launches.
- [ ] Exercise both B and Done exits without changing any pins; the
  remembered pin stays selected, and deliberate fresh accessibility focus
  still selects another pin. Record native observations independently of
  the tests that explicitly replay pre-edit callbacks.
- [ ] Check Standard and XMB navigation and both supported small viewport
  scales without changing the existing harness or qualification gates.

Record build, input route, fixture launch target/count and screenshots for
each authorized check. Leave every checkbox pending until actually run.
